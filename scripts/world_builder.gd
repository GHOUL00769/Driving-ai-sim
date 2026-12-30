class_name WorldBuilder
extends Node3D
## Streams terrain chunks around `focus`, and draws one coarse mesh of the whole
## map for the horizon. Chunk data is generated on worker threads.

const NEAR := 2              # chunks loaded each way (5 x 5)
const KEEP := 3              # chunks further than this are freed

const FAR_CELL := 100.0

const TERRAIN_SHADER := """
shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
uniform float snow = 0.0;
uniform float dim = 1.0;
uniform float night = 0.0;
uniform sampler2D detail : repeat_enable, filter_linear_mipmap;
varying vec3 world_pos;
void vertex() { world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec3 c = mix(COLOR.rgb, vec3(0.9, 0.92, 0.96), snow * 0.9) * dim;
	c *= 0.62 + 0.5 * texture(detail, world_pos.xz / 23.0).r + 0.26 * texture(detail, world_pos.xz / 3.7).r;
	ALBEDO = pow(c, vec3(2.2));
	ROUGHNESS = 0.95;
	EMISSION = (ALBEDO * 0.16 + vec3(0.001, 0.0015, 0.004)) * night;
}
"""

var data: WorldData
var focus: Node3D
var ground_material: ShaderMaterial
var road_material: ShaderMaterial
var glow_material: ShaderMaterial
var streak_material: ShaderMaterial
var chunks := {}              # Vector2i -> Node3D
var stations: Array[Station] = []

var _far_material: ShaderMaterial
var _far_mesh: ArrayMesh
var _far_arrays: Array
var _far_rows: Array[PackedInt32Array] = []
var _parts: Array = []          # [chunk node, data, group] still to be uploaded
var _hole := Rect2i()           # in chunk coordinates
var _lite := false
var _full_shaders := {}
var detail_range := 140.0
var _scenery: Scenery
var _tasks := {}              # Vector2i -> task id
var _results := {}            # Vector2i -> data, guarded by _mutex
var _mutex := Mutex.new()
var _centre := Vector2i(99999, 99999)
var _queue: Array[Vector2i] = []
var _night := 0.0
var _wet := 0.0
var _surface := Vector2(-1, -1)


func build() -> void:
	data = WorldData.new()
	_scenery = Scenery.new()
	var shader := Shader.new()
	shader.code = TERRAIN_SHADER
	ground_material = ShaderMaterial.new()
	ground_material.shader = shader
	_far_material = ShaderMaterial.new()
	_far_material.shader = shader
	var grain := Textures.noise(128, 0.15, 0.85, 0.06, 3)
	ground_material.set_shader_parameter("detail", grain)
	_far_material.set_shader_parameter("detail", grain)
	road_material = ShaderMaterial.new()
	road_material.shader = preload("res://scripts/road.gdshader")
	road_material.set_shader_parameter("grain", Textures.noise(128, 0.62, 1.0, 0.19, 21))
	glow_material = ShaderMaterial.new()
	glow_material.shader = preload("res://scripts/glow.gdshader")
	streak_material = glow_material.duplicate()
	_build_far()
	_build_water()
	_build_signs()
	for i in data.station_pos.size():
		var station := Station.new()
		add_child(station)
		station.build(data, i, _scenery.materials.solid, glow_material)
		stations.append(station)


func height_at(x: float, z: float) -> float:
	return data.height_at(x, z)


static func chunk_of(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / ChunkBuilder.SIZE), floori(p.z / ChunkBuilder.SIZE))


## LOW swaps in per-vertex lighting; the parameters keep their names.
func set_lite(lite: bool) -> void:
	_lite = lite
	var lite_shaders := {
		ground_material: preload("res://scripts/terrain_lite.gdshader"),
		_far_material: preload("res://scripts/terrain_lite.gdshader"),
		road_material: preload("res://scripts/road_lite.gdshader"),
		_scenery.materials.solid: preload("res://scripts/solid_lite.gdshader"),
		_scenery.materials.window: preload("res://scripts/window_lite.gdshader"),
	}
	for m in lite_shaders:
		if not _full_shaders.has(m):
			_full_shaders[m] = m.shader
		m.shader = lite_shaders[m] if lite else _full_shaders[m]
	_update_glow()


## Sun and ambient light in linear colour, for the per-vertex shaders.
func set_sun(direction: Vector3, sun: Color, ambient: Color) -> void:
	for m in [ground_material, _far_material, road_material, _scenery.materials.solid, _scenery.materials.window]:
		m.set_shader_parameter("sun_dir", direction)
		m.set_shader_parameter("sun_color", Vector3(sun.r, sun.g, sun.b))
		m.set_shader_parameter("ambient", Vector3(ambient.r, ambient.g, ambient.b))


func set_detail_range(value: float) -> void:
	detail_range = value
	for node in chunks.values():
		var detail: MeshInstance3D = node.get_node_or_null("detail")
		if detail != null:
			detail.visibility_range_end = value


## Weather effects on the ground, for both near and distant terrain.
func set_ground(snow: float, dim: float) -> void:
	if Vector2(snow, dim).distance_to(_surface) < 0.004:
		return
	_surface = Vector2(snow, dim)
	for m in [ground_material, _far_material]:
		m.set_shader_parameter("snow", snow)
		m.set_shader_parameter("dim", dim)
	for kind in ["solid", "window"]:
		_scenery.materials[kind].set_shader_parameter("snow", snow)
	road_material.set_shader_parameter("snow", snow)


func set_wet(wet: float) -> void:
	_wet = wet
	road_material.set_shader_parameter("wet", wet)
	_update_glow()


## Called by the day/night cycle: lit windows, lamp pools and wet sky colour.
func set_lighting(sky_light: Color, night: float) -> void:
	_night = night
	for m in [road_material, ground_material, _far_material]:
		m.set_shader_parameter("night", night)
	road_material.set_shader_parameter("sky_light", Vector3(sky_light.r, sky_light.g, sky_light.b))
	for kind in ["solid", "window"]:
		_scenery.materials[kind].set_shader_parameter("night", night)
	_update_glow()


func _update_glow() -> void:
	glow_material.set_shader_parameter("strength", 1.0 * _night)
	streak_material.set_shader_parameter("strength", 0.9 * _night * _wet)
	for node in chunks.values():
		_show_glow(node)
	for station in stations:
		station.set_night(_night > 0.02)


func _show_glow(node: Node3D) -> void:
	var glow: MeshInstance3D = node.get_node_or_null("glow")
	if glow != null:
		glow.visible = _night > 0.02
	var streak: MeshInstance3D = node.get_node_or_null("streak")
	if streak != null:
		streak.visible = _night > 0.02 and _wet > 0.05 and not _lite


func _process(_delta: float) -> void:
	if focus != null:
		update(focus.global_position)


## Makes sure the ground around `pos` exists and streams in the rest.
func update(pos: Vector3) -> void:
	var c := chunk_of(pos)
	if c != _centre:
		_centre = c
		_queue.clear()
		for dz in range(-NEAR, NEAR + 1):
			for dx in range(-NEAR, NEAR + 1):
				_queue.append(c + Vector2i(dx, dz))
		_queue.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			return (a - c).length_squared() < (b - c).length_squared())

	# The 3 x 3 block under the vehicle must exist now, whatever the cost.
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var key := c + Vector2i(dx, dz)
			if not chunks.has(key):
				if _tasks.has(key):
					_finish(key)
				else:
					_add_chunk(ChunkBuilder.generate(data, key, _scenery.shapes))

	# At most one piece of streaming work per frame: add a finished chunk,
	# upload one scenery mesh, or free one distant chunk.
	var worked := false
	for key in _tasks.keys():
		if WorkerThreadPool.is_task_completed(_tasks[key]):
			_finish(key, true)
			worked = true
			break
	while not worked and not _parts.is_empty():
		var part: Array = _parts.pop_front()
		if is_instance_valid(part[0]):
			_add_group(part[0], part[1], part[2])
			worked = true
	if not worked:
		for key in chunks.keys():
			if maxi(absi(key.x - c.x), absi(key.y - c.y)) > KEEP:
				chunks[key].queue_free()
				chunks.erase(key)
				break
	for key in _queue:
		if _tasks.size() >= 2:
			break
		if not chunks.has(key) and not _tasks.has(key):
			_tasks[key] = WorkerThreadPool.add_task(_generate_task.bind(key))
	_update_hole(c)


func _generate_task(key: Vector2i) -> void:
	var result := ChunkBuilder.generate(data, key, _scenery.shapes)
	_mutex.lock()
	_results[key] = result
	_mutex.unlock()


func _finish(key: Vector2i, spread := false) -> void:
	WorkerThreadPool.wait_for_task_completion(_tasks[key])
	_tasks.erase(key)
	_mutex.lock()
	var result: Dictionary = _results[key]
	_results.erase(key)
	_mutex.unlock()
	if maxi(absi(key.x - _centre.x), absi(key.y - _centre.y)) <= KEEP:
		_add_chunk(result, spread)


func _exit_tree() -> void:
	for key in _tasks.keys():
		WorkerThreadPool.wait_for_task_completion(_tasks[key])
	_tasks.clear()


## Cuts the coarse mesh away wherever detailed chunks are complete.
func _update_hole(c: Vector2i) -> void:
	var radius := 1
	var full := true
	for key in _queue:
		if not chunks.has(key):
			full = false
			break
	if full:
		radius = NEAR
	var hole := Rect2i(c - Vector2i(radius, radius), Vector2i(radius, radius) * 2 + Vector2i.ONE)
	if hole == _hole:
		return
	_hole = hole
	_index_far()


## Whole rows are copied natively; a GDScript loop over every cell was slow
## enough on a phone to be felt each time a new area loaded.
func _index_far() -> void:
	var n := int(WorldData.HALF * 2.0 / FAR_CELL) + 1
	if _far_rows.is_empty():
		for j in n - 1:
			var row := PackedInt32Array()
			for i in n - 1:
				var a := j * n + i
				row.append_array([a, a + 1, a + n + 1, a, a + n + 1, a + n])
			_far_rows.append(row)
	var per_chunk := int(ChunkBuilder.SIZE / FAR_CELL)
	var offset := Vector2i.ONE * int(WorldData.HALF / FAR_CELL)
	var limit := Vector2i.ONE * (n - 1)
	var lo := (_hole.position * per_chunk + offset).clamp(Vector2i.ZERO, limit)
	var hi := (_hole.end * per_chunk + offset).clamp(Vector2i.ZERO, limit)
	var indices := PackedInt32Array()
	for j in n - 1:
		var row: PackedInt32Array = _far_rows[j]
		if j >= lo.y and j < hi.y:
			indices.append_array(row.slice(0, lo.x * 6))
			indices.append_array(row.slice(hi.x * 6))
		else:
			indices.append_array(row)
	_far_arrays[Mesh.ARRAY_INDEX] = indices
	_far_mesh.clear_surfaces()
	_far_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _far_arrays)


## Ground, road and collision appear at once. With `spread`, scenery follows
## one mesh per frame so no single frame pays for the whole chunk.
func _add_chunk(d: Dictionary, spread := false) -> void:
	var node := Node3D.new()
	var t: Array = d.terrain
	_add_mesh(node, _array_mesh(t[0], t[1], t[2], t[3]), ground_material)
	if not d.road.is_empty():
		_add_mesh(node, _flat_mesh(d.road, d.road_colors, d.road_uvs), road_material)

	for kind in ["glow", "streak"]:
		if not d.has(kind):
			continue
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = d[kind][0]
		a[Mesh.ARRAY_TEX_UV] = d[kind][1]
		var quads := ArrayMesh.new()
		quads.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		var mi := _add_mesh(node, quads, glow_material if kind == "glow" else streak_material)
		mi.name = kind

	var body := StaticBody3D.new()
	var ground := ConcavePolygonShape3D.new()
	ground.backface_collision = true
	ground.set_faces(d.faces)
	var cs := CollisionShape3D.new()
	cs.shape = ground
	body.add_child(cs)
	for b in d.boxes:
		var box := BoxShape3D.new()
		box.size = b[0]
		var shape := CollisionShape3D.new()
		shape.shape = box
		shape.transform = b[1]
		body.add_child(shape)
	node.add_child(body)

	add_child(node)
	chunks[d.coord] = node
	_show_glow(node)
	for group in ["props", "buildings", "detail"]:
		if not d.has(group):
			continue
		if spread:
			_parts.append([node, d, group])
		else:
			_add_group(node, d, group)


func _add_group(node: Node3D, d: Dictionary, group: String) -> void:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, d[group])
	var mi := _add_mesh(node, mesh, _scenery.materials["window" if group == "buildings" else "solid"])
	mi.name = group
	mi.position = d.origin
	if group == "detail":
		mi.visibility_range_end = detail_range


func _add_mesh(parent: Node3D, mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func _array_mesh(verts: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, indices: PackedInt32Array) -> ArrayMesh:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = verts
	a[Mesh.ARRAY_NORMAL] = normals
	a[Mesh.ARRAY_COLOR] = colors
	a[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return mesh


func _flat_mesh(verts: PackedVector3Array, colors: PackedColorArray, uvs: PackedVector2Array) -> ArrayMesh:
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	normals.fill(Vector3.UP)
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = verts
	a[Mesh.ARRAY_NORMAL] = normals
	a[Mesh.ARRAY_COLOR] = colors
	a[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return mesh


func _build_far() -> void:
	var n := int(WorldData.HALF * 2.0 / FAR_CELL) + 1
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	for j in n:
		for i in n:
			var x := -WorldData.HALF + i * FAR_CELL
			var z := -WorldData.HALF + j * FAR_CELL
			var y := data.natural_height(x, z)
			var dx := data.natural_height(x - 50.0, z) - data.natural_height(x + 50.0, z)
			var dz := data.natural_height(x, z - 50.0) - data.natural_height(x, z + 50.0)
			var normal := Vector3(dx, 100.0, dz).normalized()
			verts.append(Vector3(x, y - 3.0, z))
			normals.append(normal)
			colors.append(data.ground_color(x, z, y, 1.0 - normal.y))
	_far_arrays.resize(Mesh.ARRAY_MAX)
	_far_arrays[Mesh.ARRAY_VERTEX] = verts
	_far_arrays[Mesh.ARRAY_NORMAL] = normals
	_far_arrays[Mesh.ARRAY_COLOR] = colors
	_far_mesh = ArrayMesh.new()
	_index_far()
	var mi := MeshInstance3D.new()
	mi.mesh = _far_mesh
	mi.material_override = _far_material
	add_child(mi)


## Name boards where roads enter the villages.
func _build_signs() -> void:
	for v in data.village_pos.size():
		var centre: Vector2 = data.village_pos[v]
		var placed := 0
		for r in data.points.size():
			var pts: PackedVector3Array = data.points[r]
			for i in pts.size() - 1:
				var d0 := centre.distance_to(Vector2(pts[i].x, pts[i].z))
				var d1 := centre.distance_to(Vector2(pts[i + 1].x, pts[i + 1].z))
				if d0 >= 250.0 and d1 < 250.0 or d1 >= 250.0 and d0 < 250.0:
					var inward := (pts[i + 1] - pts[i]) * (1.0 if d1 < d0 else -1.0)
					_add_sign(data.village_names[v], pts[i], Vector3(inward.x, 0, inward.z).normalized())
					placed += 1
		assert(placed > 0)


func _add_sign(text: String, at: Vector3, forward: Vector3) -> void:
	var node := Node3D.new()
	var side := Vector3(-forward.z, 0, forward.x)     # right of the driver
	node.position = at + side * 6.5
	node.rotation.y = atan2(-forward.x, -forward.z)  # board faces the driver
	var k := MeshKit.new()
	for s in [-1.0, 1.0]:
		k.box(Vector3(s * 1.1, 1.0, 0), Vector3(0.12, 2.0, 0.12), Color(0.4, 0.4, 0.42))
	k.box(Vector3(0, 2.3, 0), Vector3(3.0, 0.9, 0.08), Color(0.05, 0.35, 0.18))
	var board := k.add_to(node, _scenery.materials.solid)
	board.visibility_range_end = 300.0
	var label := Label3D.new()
	label.text = text.to_upper()
	label.font_size = 96
	label.pixel_size = 0.0048
	label.position = Vector3(0, 2.3, 0.06)
	label.visibility_range_end = 200.0
	node.add_child(label)
	add_child(node)


func _build_water() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * WorldData.LAKE_RADIUS * 2.8
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.12, 0.32, 0.45)
	mat.roughness = 0.08
	mat.metallic = 0.3
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.material_override = mat
	mi.position = Vector3(WorldData.LAKE_CENTER.x, WorldData.WATER_Y, WorldData.LAKE_CENTER.y)
	add_child(mi)
