class_name Scenery
extends RefCounted
## Shared low-poly meshes and materials. Built once, instanced everywhere.

var materials := {}
var meshes := {}
var shapes := {}       # kind -> Shape, raw arrays merged into chunk meshes


class Shape:
	extends RefCounted
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()


func _init() -> void:
	var solid := ShaderMaterial.new()
	solid.shader = preload("res://scripts/solid.gdshader")
	materials.solid = solid
	var window := ShaderMaterial.new()
	window.shader = preload("res://scripts/window.gdshader")
	window.set_shader_parameter("tex", _window_texture())
	materials.window = window

	var trunk := Color(0.32, 0.23, 0.15)
	meshes.pine = _combine([
		[_cyl(0.22, 0.28, 2.0, 5), Vector3(0, 1.0, 0), trunk],
		[_cyl(0.0, 2.1, 3.6, 6), Vector3(0, 3.4, 0), Color(0.10, 0.30, 0.16)],
		[_cyl(0.0, 1.5, 3.0, 6), Vector3(0, 5.3, 0), Color(0.13, 0.36, 0.19)]])
	meshes.oak = _combine([
		[_cyl(0.25, 0.34, 2.6, 5), Vector3(0, 1.3, 0), trunk],
		[_ball(2.3, 3.4), Vector3(0, 4.0, 0), Color(0.22, 0.43, 0.14)],
		[_ball(1.5, 2.4), Vector3(1.1, 5.0, 0.4), Color(0.29, 0.50, 0.17)]])
	meshes.birch = _combine([
		[_cyl(0.14, 0.2, 3.6, 5), Vector3(0, 1.8, 0), Color(0.86, 0.85, 0.80)],
		[_ball(1.5, 3.6), Vector3(0, 4.6, 0), Color(0.55, 0.60, 0.16)],
		[_ball(1.0, 2.0), Vector3(-0.7, 3.8, 0.3), Color(0.44, 0.54, 0.14)]])
	meshes.rail = _combine([
		[_box(Vector3(0.10, 0.28, 10.1)), Vector3(0, 0.65, 0), Color(0.72, 0.74, 0.77)],
		[_box(Vector3(0.12, 0.8, 0.12)), Vector3(0, 0.4, -3.3), Color(0.4, 0.41, 0.43)],
		[_box(Vector3(0.12, 0.8, 0.12)), Vector3(0, 0.4, 3.3), Color(0.4, 0.41, 0.43)]])
	meshes.post = _combine([
		[_box(Vector3(0.12, 0.8, 0.12)), Vector3(0, 0.4, 0), Color(0.93, 0.93, 0.90)],
		[_box(Vector3(0.13, 0.16, 0.13)), Vector3(0, 0.82, 0), Color(0.85, 0.12, 0.08)]])
	meshes.cottage = _combine([
		[_box(Vector3(7.0, 3.4, 6.0)), Vector3(0, 1.7, 0), Color(0.74, 0.55, 0.40)],
		[_roof(Vector3(8.0, 3.0, 6.8)), Vector3(0, 4.9, 0), Color(0.24, 0.26, 0.31)],
		[_box(Vector3(0.7, 2.0, 0.7)), Vector3(2.0, 5.2, 0), Color(0.45, 0.22, 0.17)],
		[_box(Vector3(1.1, 2.0, 0.1)), Vector3(-1.6, 1.0, 3.02), trunk],
		[_box(Vector3(2.0, 1.2, 0.1)), Vector3(1.4, 1.9, 3.02), Color(0.93, 0.93, 0.9)],
		[_box(Vector3(1.8, 1.0, 0.12)), Vector3(1.4, 1.9, 3.02), Color(0.25, 0.36, 0.47, 0.5)]])
	meshes.bush = _combine([[_ball(0.9, 1.2), Vector3(0, 0.45, 0), Color(0.24, 0.40, 0.15)]])
	meshes.rock = _combine([[_ball(1.3, 1.7), Vector3(0, 0.35, 0), Color(0.45, 0.43, 0.40)]])
	meshes.hay = _combine([[_cyl(0.8, 0.8, 1.3, 8), Vector3(0, 0.8, 0), Color(0.80, 0.68, 0.32),
		Vector3(0, 0, PI * 0.5)]])
	meshes.fence = _combine([
		[_box(Vector3(0.14, 1.1, 0.14)), Vector3(0, 0.55, -4.0), trunk],
		[_box(Vector3(0.14, 1.1, 0.14)), Vector3(0, 0.55, 0), trunk],
		[_box(Vector3(0.14, 1.1, 0.14)), Vector3(0, 0.55, 4.0), trunk],
		[_box(Vector3(0.08, 0.12, 10.0)), Vector3(0, 0.9, 0), trunk]])
	meshes.lamp = _combine([
		[_cyl(0.09, 0.13, 6.0, 5), Vector3(0, 3.0, 0), Color(0.3, 0.32, 0.35)],
		[_box(Vector3(1.4, 0.1, 0.1)), Vector3(0.7, 6.0, 0), Color(0.3, 0.32, 0.35)],
		[_box(Vector3(0.45, 0.16, 0.28)), Vector3(1.3, 5.9, 0), Color(1.0, 0.93, 0.7, 0.5)]])
	meshes.house = _combine([
		[_box(Vector3(8.0, 4.0, 7.0)), Vector3(0, 2.0, 0), Color(0.93, 0.88, 0.78)],
		[_roof(Vector3(9.0, 2.8, 7.8)), Vector3(0, 5.4, 0), Color(0.60, 0.24, 0.17)],
		[_box(Vector3(0.8, 2.2, 0.8)), Vector3(-2.6, 5.6, 0), Color(0.45, 0.22, 0.17)],
		[_box(Vector3(1.2, 2.2, 0.1)), Vector3(0, 1.1, 3.52), trunk],
		[_box(Vector3(1.4, 1.1, 0.1)), Vector3(-2.4, 2.2, 3.52), Color(0.25, 0.35, 0.45, 0.5)],
		[_box(Vector3(1.4, 1.1, 0.1)), Vector3(2.4, 2.2, 3.52), Color(0.25, 0.35, 0.45, 0.5)]])
	# City blocks of three sizes, so window spacing stays correct.
	var sizes := [Vector3(16, 14, 14), Vector3(18, 26, 16), Vector3(14, 44, 14)]
	var tints := [Color(0.86, 0.72, 0.60), Color(0.72, 0.76, 0.80), Color(0.60, 0.70, 0.82)]
	for i in 3:
		meshes["tower%d" % i] = _building(sizes[i], tints[i])
	for kind in meshes:
		shapes[kind] = _shape(meshes[kind])


func _shape(mesh: ArrayMesh) -> Shape:
	var a := mesh.surface_get_arrays(0)
	var s := Shape.new()
	s.verts = a[Mesh.ARRAY_VERTEX]
	s.normals = a[Mesh.ARRAY_NORMAL]
	s.colors = a[Mesh.ARRAY_COLOR]
	if a[Mesh.ARRAY_TEX_UV] != null:
		s.uvs = a[Mesh.ARRAY_TEX_UV]
	if a[Mesh.ARRAY_INDEX] != null:
		s.indices = a[Mesh.ARRAY_INDEX]
	if s.indices.is_empty():
		for i in s.verts.size():
			s.indices.append(i)
	return s


func _window_texture() -> ImageTexture:
	var img := Image.create(32, 32, false, Image.FORMAT_RGB8)
	img.fill(Color(1, 1, 1))
	img.fill_rect(Rect2i(6, 7, 20, 19), Color(0.28, 0.36, 0.48))
	img.fill_rect(Rect2i(15, 7, 2, 19), Color(0.8, 0.8, 0.8))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _cyl(top: float, bottom: float, height: float, sides: int) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = height
	m.radial_segments = sides
	m.rings = 0
	return m


func _ball(radius: float, height: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = height
	m.radial_segments = 6
	m.rings = 2
	return m


func _box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


func _roof(size: Vector3) -> PrismMesh:
	var m := PrismMesh.new()
	m.size = size
	return m


## Merges primitives into one vertex-coloured mesh (one draw call per type).
func _combine(parts: Array) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for part in parts:
		var arrays: Array = (part[0] as PrimitiveMesh).get_mesh_arrays()
		var rot: Vector3 = part[3] if part.size() > 3 else Vector3.ZERO
		var xf := Transform3D(Basis.from_euler(rot), part[1])
		var base := verts.size()
		for v in arrays[Mesh.ARRAY_VERTEX]:
			verts.append(xf * v)
			colors.append(part[2])
		for n in arrays[Mesh.ARRAY_NORMAL]:
			normals.append(xf.basis * n)
		for i in arrays[Mesh.ARRAY_INDEX]:
			indices.append(base + i)
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = verts
	out[Mesh.ARRAY_NORMAL] = normals
	out[Mesh.ARRAY_COLOR] = colors
	out[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	mesh.surface_set_material(0, materials.solid)
	return mesh


## Box with one window tile per 3.2 m x 3.2 m on the walls.
func _building(size: Vector3, tint: Color) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := size * 0.5
	var faces := [
		[Vector3(0, 0, 1), Vector3(1, 0, 0), h.z, h.x, size.x],
		[Vector3(1, 0, 0), Vector3(0, 0, -1), h.x, h.z, size.z],
		[Vector3(0, 0, -1), Vector3(-1, 0, 0), h.z, h.x, size.x],
		[Vector3(-1, 0, 0), Vector3(0, 0, 1), h.x, h.z, size.z]]
	for f in faces:
		var n: Vector3 = f[0]
		var right: Vector3 = f[1]
		var c: Vector3 = n * f[2]
		var w: float = f[3]
		var u := maxf(1.0, roundf(f[4] / 3.2))
		var v := roundf(size.y / 3.2)
		var tl := c - right * w + Vector3(0, size.y, 0)
		var tr := c + right * w + Vector3(0, size.y, 0)
		var br := c + right * w
		var bl := c - right * w
		for q in [[tl, 0.0, 0.0], [tr, u, 0.0], [br, u, v], [tl, 0.0, 0.0], [br, u, v], [bl, 0.0, v]]:
			st.set_normal(n)
			st.set_color(tint)
			st.set_uv(Vector2(q[1], q[2]))
			st.add_vertex(q[0])
	for p in [Vector3(-h.x, size.y, -h.z), Vector3(h.x, size.y, -h.z), Vector3(h.x, size.y, h.z),
			Vector3(-h.x, size.y, -h.z), Vector3(h.x, size.y, h.z), Vector3(-h.x, size.y, h.z)]:
		st.set_normal(Vector3.UP)
		st.set_color(tint.darkened(0.45))
		st.set_uv(Vector2(0.02, 0.02))
		st.add_vertex(p)
	# Darker ground floor with a canopy, and a plant room on the roof.
	for extra in [[Vector3(0, 1.6, 0), Vector3(size.x + 0.5, 0.35, size.z + 0.5), tint.darkened(0.6)],
			[Vector3(size.x * 0.18, size.y + 1.1, -size.z * 0.12), Vector3(size.x * 0.36, 2.2, size.z * 0.36), tint.darkened(0.3)]]:
		var box := BoxMesh.new()
		box.size = extra[1]
		var a := box.get_mesh_arrays()
		for i in a[Mesh.ARRAY_INDEX]:
			st.set_normal(a[Mesh.ARRAY_NORMAL][i])
			st.set_color(extra[2])
			st.set_uv(Vector2(0.02, 0.02))
			st.add_vertex(a[Mesh.ARRAY_VERTEX][i] + extra[0])
	var mesh := st.commit()
	mesh.surface_set_material(0, materials.window)
	return mesh
