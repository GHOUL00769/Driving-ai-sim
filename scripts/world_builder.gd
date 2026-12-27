class_name WorldBuilder
extends Node3D
## Builds the terrain, the ring road, roadside trees and a few buildings.
## Terrain is flat near the road and gently hilly far away (hidden by fog).

const RX := 130.0            # ring road half-size along X (m)
const RZ := 85.0            # ring road half-size along Z (m)
const ROAD_HALF_WIDTH := 4.0
const ROAD_Y := 0.04
const LINE_Y := 0.07
const RING_POINTS := 192
const GRID := 97             # heightmap samples per side (low-end friendly)
const CELL := 8.0            # metres between heightmap samples (~770 m square)

var ground_material: StandardMaterial3D
var road_material: StandardMaterial3D
var tree_material: StandardMaterial3D

var _noise := FastNoiseLite.new()
var _line_material: StandardMaterial3D


func build() -> void:
	_noise.seed = 1337
	_noise.frequency = 0.004
	_noise.fractal_octaves = 3

	ground_material = _material(Color(0.3, 0.48, 0.22), 0.0, 0.95)
	ground_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	road_material = _material(Color(0.13, 0.13, 0.14), 0.0, 0.85)
	road_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_line_material = _material(Color(0.92, 0.92, 0.88), 0.0, 0.6)
	_line_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	tree_material = _material(Color(0.12, 0.35, 0.14), 0.0, 0.9)

	_build_ground()
	_build_road()
	_build_props()


## Height of the terrain at a world position.
func height_at(x: float, z: float) -> float:
	var hill := smoothstep(170.0, 380.0, Vector2(x, z).length())
	return _noise.get_noise_2d(x, z) * 28.0 * hill


func _build_ground() -> void:
	var half := (GRID - 1) * CELL * 0.5
	var heights := PackedFloat32Array()
	heights.resize(GRID * GRID)
	for z in GRID:
		for x in GRID:
			heights[z * GRID + x] = height_at(x * CELL - half, z * CELL - half)

	# Visible mesh (normals are set explicitly to up; culling is disabled).
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(ground_material)
	for z in GRID - 1:
		for x in GRID - 1:
			var p00 := _grid_vertex(heights, x, z, half)
			var p10 := _grid_vertex(heights, x + 1, z, half)
			var p01 := _grid_vertex(heights, x, z + 1, half)
			var p11 := _grid_vertex(heights, x + 1, z + 1, half)
			_tri(st, p00, p10, p11)
			_tri(st, p00, p11, p01)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	add_child(mi)

	# Collision: heightmap scaled to CELL metres per sample.
	var shape := HeightMapShape3D.new()
	shape.map_width = GRID
	shape.map_depth = GRID
	shape.map_data = heights
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.scale = Vector3(CELL, 1.0, CELL)
	var body := StaticBody3D.new()
	body.add_child(cs)
	add_child(body)


func _grid_vertex(heights: PackedFloat32Array, x: int, z: int, half: float) -> Vector3:
	return Vector3(x * CELL - half, heights[z * GRID + x], z * CELL - half)


func _build_road() -> void:
	var pts := _ring_points(ROAD_Y)
	var line_pts := _ring_points(LINE_Y)
	_strip(pts, ROAD_HALF_WIDTH, 0.0, 0, road_material)
	_strip(line_pts, 0.12, 0.0, 2, _line_material)                       # dashed centre
	_strip(line_pts, 0.14, ROAD_HALF_WIDTH - 0.35, 0, _line_material)    # edge lines
	_strip(line_pts, 0.14, -(ROAD_HALF_WIDTH - 0.35), 0, _line_material)


func _ring_points(y: float) -> PackedVector3Array:
	var pts := PackedVector3Array()
	for i in RING_POINTS:
		var t := TAU * float(i) / RING_POINTS
		pts.append(Vector3(RX * cos(t), y, RZ * sin(t)))
	return pts


## Builds a ribbon of quads along a closed polyline.
## offset moves the ribbon sideways; dash > 0 skips every other block of `dash` segments.
func _strip(pts: PackedVector3Array, half_w: float, offset: float, dash: int, mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	var n := pts.size()
	for i in n:
		if dash > 0 and (i / dash) % 2 == 1:
			continue
		var j := (i + 1) % n
		var sa := _side(pts, i)
		var sb := _side(pts, j)
		var a := pts[i] + sa * offset
		var b := pts[j] + sb * offset
		var a0 := a - sa * half_w
		var a1 := a + sa * half_w
		var b0 := b - sb * half_w
		var b1 := b + sb * half_w
		_tri(st, a0, a1, b1)
		_tri(st, a0, b1, b0)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	add_child(mi)


func _side(pts: PackedVector3Array, i: int) -> Vector3:
	var n := pts.size()
	var t := pts[(i + 1) % n] - pts[(i - 1 + n) % n]
	t.y = 0.0
	t = t.normalized()
	return Vector3(-t.z, 0.0, t.x)


func _build_props() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42

	# Trees: one MultiMesh draw call for the whole forest.
	var tree_spots: Array[Vector3] = []
	tree_spots.append_array(_scatter(rng, 120, 0.0, 0.7, 260.0))
	tree_spots.append_array(_scatter(rng, 320, 1.25, 4.0, 380.0))
	_build_trees(tree_spots, rng)

	# A few buildings with collision, placed well outside the road.
	var building_spots := _scatter(rng, 26, 1.35, 3.5, 420.0)
	for i in building_spots.size():
		var p := building_spots[i]
		var sz := Vector3(rng.randf_range(8.0, 18.0), rng.randf_range(8.0, 32.0), rng.randf_range(8.0, 16.0))
		var body := StaticBody3D.new()
		body.position = Vector3(p.x, height_at(p.x, p.z) + sz.y * 0.5, p.z)
		body.rotation.y = rng.randf_range(0.0, TAU)
		var box := BoxMesh.new()
		box.size = sz
		var mi := MeshInstance3D.new()
		mi.mesh = box
		mi.material_override = _material(
			Color.from_hsv(0.08, rng.randf_range(0.0, 0.25), rng.randf_range(0.5, 0.85)), 0.0, 0.8)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = sz
		cs.shape = bs
		body.add_child(mi)
		body.add_child(cs)
		add_child(body)


func _scatter(rng: RandomNumberGenerator, count: int, min_norm: float, max_norm: float, extent: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var guard := 0
	while out.size() < count and guard < count * 30:
		guard += 1
		var p := Vector3(rng.randf_range(-extent, extent), 0.0, rng.randf_range(-extent, extent))
		var d := Vector2(p.x / RX, p.z / RZ).length()
		if d >= min_norm and d <= max_norm:
			out.append(p)
	return out


func _build_trees(spots: Array[Vector3], rng: RandomNumberGenerator) -> void:
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 1.6
	cone.height = 6.0
	cone.radial_segments = 6
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = cone
	mm.instance_count = spots.size()
	for i in spots.size():
		var p := spots[i]
		var s := rng.randf_range(0.7, 1.3)
		var xf := Transform3D(Basis.from_scale(Vector3(s, s, s)),
			Vector3(p.x, height_at(p.x, p.z) + 3.0 * s, p.z))
		mm.set_instance_transform(i, xf)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = tree_material
	add_child(mmi)


func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	for p in [a, b, c]:
		st.set_normal(Vector3.UP)
		st.add_vertex(p)


func _material(color: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metallic
	m.roughness = roughness
	return m
