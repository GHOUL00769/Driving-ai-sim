class_name WorldBuilder
extends Node3D
## Streams terrain chunks around `focus`, and draws one coarse mesh of the whole
## map for the horizon. Chunk data is generated on worker threads.

const NEAR := 2              # chunks loaded each way (5 x 5)
const KEEP := 3              # chunks further than this are freed
const FAR_CELL := 100.0
const SCENERY_RANGE := 420.0

const TERRAIN_SHADER := """
shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
uniform float snow = 0.0;
uniform float dim = 1.0;
uniform vec2 hole_min = vec2(0.0);
uniform vec2 hole_max = vec2(0.0);
varying vec3 world_pos;
void vertex() { world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	if (world_pos.x > hole_min.x && world_pos.x < hole_max.x && world_pos.z > hole_min.y && world_pos.z < hole_max.y) discard;
	vec3 c = mix(COLOR.rgb, vec3(0.9, 0.92, 0.96), snow * 0.9) * dim;
	ALBEDO = pow(c, vec3(2.2));
	ROUGHNESS = 0.95;
}
"""

var data: WorldData
var focus: Node3D
var ground_material: ShaderMaterial
var road_material: StandardMaterial3D
var chunks := {}              # Vector2i -> Node3D

var _far_material: ShaderMaterial
var _line_material: StandardMaterial3D
var _scenery: Scenery
var _tasks := {}              # Vector2i -> task id
var _results := {}            # Vector2i -> data, guarded by _mutex
var _mutex := Mutex.new()
var _centre := Vector2i(99999, 99999)
var _queue: Array[Vector2i] = []


func build() -> void:
	data = WorldData.new()
	_scenery = Scenery.new()
	var shader := Shader.new()
	shader.code = TERRAIN_SHADER
	ground_material = ShaderMaterial.new()
	ground_material.shader = shader
	_far_material = ShaderMaterial.new()
	_far_material.shader = shader
	road_material = StandardMaterial3D.new()
	road_material.albedo_color = Color(0.14, 0.14, 0.155)
	road_material.roughness = 0.85
	road_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_line_material = StandardMaterial3D.new()
	_line_material.albedo_color = Color(0.93, 0.92, 0.82)
	_line_material.roughness = 0.6
	_line_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_build_far()
	_build_water()


func height_at(x: float, z: float) -> float:
	return data.height_at(x, z)


static func chunk_of(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / ChunkBuilder.SIZE), floori(p.z / ChunkBuilder.SIZE))


## Weather effects on the ground, for both near and distant terrain.
func set_ground(snow: float, dim: float) -> void:
	for m in [ground_material, _far_material]:
		m.set_shader_parameter("snow", snow)
		m.set_shader_parameter("dim", dim)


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
		for key in chunks.keys():
			if maxi(absi(key.x - c.x), absi(key.y - c.y)) > KEEP:
				chunks[key].queue_free()
				chunks.erase(key)

	# The 3 x 3 block under the vehicle must exist now, whatever the cost.
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var key := c + Vector2i(dx, dz)
			if not chunks.has(key):
				if _tasks.has(key):
					_finish(key)
				else:
					_add_chunk(ChunkBuilder.generate(data, key))

	# Outer ring: generate in the background, add at most one chunk per frame.
	for key in _tasks.keys():
		if WorkerThreadPool.is_task_completed(_tasks[key]):
			_finish(key)
			break
	for key in _queue:
		if _tasks.size() >= 2:
			break
		if not chunks.has(key) and not _tasks.has(key):
			_tasks[key] = WorkerThreadPool.add_task(_generate_task.bind(key))
	_update_hole(c)


func _generate_task(key: Vector2i) -> void:
	var result := ChunkBuilder.generate(data, key)
	_mutex.lock()
	_results[key] = result
	_mutex.unlock()


func _finish(key: Vector2i) -> void:
	WorkerThreadPool.wait_for_task_completion(_tasks[key])
	_tasks.erase(key)
	_mutex.lock()
	var result: Dictionary = _results[key]
	_results.erase(key)
	_mutex.unlock()
	if maxi(absi(key.x - _centre.x), absi(key.y - _centre.y)) <= KEEP:
		_add_chunk(result)


func _exit_tree() -> void:
	for key in _tasks.keys():
		WorkerThreadPool.wait_for_task_completion(_tasks[key])
	_tasks.clear()


## Hides the coarse mesh wherever detailed chunks are complete.
func _update_hole(c: Vector2i) -> void:
	var radius := 1
	var full := true
	for key in _queue:
		if not chunks.has(key):
			full = false
			break
	if full:
		radius = NEAR
	var lo := Vector2(c - Vector2i(radius, radius)) * ChunkBuilder.SIZE + Vector2(3, 3)
	var hi := Vector2(c + Vector2i(radius + 1, radius + 1)) * ChunkBuilder.SIZE - Vector2(3, 3)
	_far_material.set_shader_parameter("hole_min", lo)
	_far_material.set_shader_parameter("hole_max", hi)


func _add_chunk(d: Dictionary) -> void:
	var node := Node3D.new()
	var t: Array = d.terrain
	_add_mesh(node, _array_mesh(t[0], t[1], t[2], t[3]), ground_material)
	if not d.road.is_empty():
		_add_mesh(node, _flat_mesh(d.road), road_material)
		_add_mesh(node, _flat_mesh(d.lines), _line_material)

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

	for kind in d.instances:
		var list: Array = d.instances[kind]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _scenery.meshes[kind]
		mm.instance_count = list.size()
		# Instances are stored relative to the chunk centre for distance fading.
		var origin := Vector3((d.coord.x + 0.5) * ChunkBuilder.SIZE, 0.0, (d.coord.y + 0.5) * ChunkBuilder.SIZE)
		origin.y = list[0].origin.y
		for i in list.size():
			var xf: Transform3D = list[i]
			xf.origin -= origin
			mm.set_instance_transform(i, xf)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.position = origin
		if not kind.begins_with("tower") and kind != "house":
			mmi.visibility_range_end = SCENERY_RANGE
		node.add_child(mmi)

	add_child(node)
	chunks[d.coord] = node


func _add_mesh(parent: Node3D, mesh: Mesh, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	parent.add_child(mi)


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


func _flat_mesh(verts: PackedVector3Array) -> ArrayMesh:
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	normals.fill(Vector3.UP)
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = verts
	a[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return mesh


func _build_far() -> void:
	var n := int(WorldData.HALF * 2.0 / FAR_CELL) + 1
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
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
	for j in n - 1:
		for i in n - 1:
			var a := j * n + i
			for k in [a, a + 1, a + n + 1, a, a + n + 1, a + n]:
				indices.append(k)
	var mi := MeshInstance3D.new()
	mi.mesh = _array_mesh(verts, normals, colors, indices)
	mi.material_override = _far_material
	add_child(mi)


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
