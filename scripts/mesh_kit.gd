class_name MeshKit
extends RefCounted
## Builds one flat-shaded, vertex-coloured mesh out of quads, boxes, tubes and
## ellipsoids, so a detailed model still costs a single draw call.

var verts := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()


func tri(a: Vector3, b: Vector3, c: Vector3, color: Color, inside: Vector3) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-10:
		return
	n = n.normalized()
	# Godot front faces are clockwise: flip so the face points away from `inside`.
	if n.dot((a + b + c) / 3.0 - inside) > 0.0:
		var swap := b
		b = c
		c = swap
	else:
		n = -n
	for v in [a, b, c]:
		verts.append(v)
		normals.append(n)
		colors.append(color)


func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, inside: Vector3) -> void:
	tri(a, b, c, color, inside)
	tri(a, c, d, color, inside)


func box(center: Vector3, size: Vector3, color: Color, basis := Basis.IDENTITY) -> void:
	var p: Array[Vector3] = []
	for i in 8:
		var corner := Vector3(-1.0 if i & 1 == 0 else 1.0, -1.0 if i & 2 == 0 else 1.0, -1.0 if i & 4 == 0 else 1.0)
		p.append(center + basis * (corner * size * 0.5))
	for f in [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]:
		quad(p[f[0]], p[f[1]], p[f[2]], p[f[3]], color, center)


## Tube (or cone) from a to b.
func tube(a: Vector3, b: Vector3, ra: float, rb: float, sides: int, color: Color, caps := true) -> void:
	var axis := (b - a).normalized()
	var u := axis.cross(Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT).normalized()
	var v := axis.cross(u)
	var mid := (a + b) * 0.5
	for i in sides:
		var t0 := TAU * i / sides
		var t1 := TAU * (i + 1) / sides
		var d0 := u * cos(t0) + v * sin(t0)
		var d1 := u * cos(t1) + v * sin(t1)
		quad(a + d0 * ra, a + d1 * ra, b + d1 * rb, b + d0 * rb, color, mid)
		if caps:
			tri(a, a + d0 * ra, a + d1 * ra, color, mid)
			tri(b, b + d0 * rb, b + d1 * rb, color, mid)


func ellipsoid(center: Vector3, radius: Vector3, color: Color, sides := 10, rings := 6) -> void:
	for j in rings:
		var a0 := PI * j / rings - PI * 0.5
		var a1 := PI * (j + 1) / rings - PI * 0.5
		for i in sides:
			var t0 := TAU * i / sides
			var t1 := TAU * (i + 1) / sides
			quad(center + Vector3(cos(a0) * cos(t0), sin(a0), cos(a0) * sin(t0)) * radius,
				center + Vector3(cos(a0) * cos(t1), sin(a0), cos(a0) * sin(t1)) * radius,
				center + Vector3(cos(a1) * cos(t1), sin(a1), cos(a1) * sin(t1)) * radius,
				center + Vector3(cos(a1) * cos(t0), sin(a1), cos(a1) * sin(t0)) * radius, color, center)


func mesh(material: Material) -> ArrayMesh:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = verts
	a[Mesh.ARRAY_NORMAL] = normals
	a[Mesh.ARRAY_COLOR] = colors
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	out.surface_set_material(0, material)
	return out


func add_to(parent: Node3D, material: Material, pos := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh(material)
	mi.position = pos
	parent.add_child(mi)
	return mi


static func material(roughness: float, metallic := 0.0, unshaded := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = roughness
	m.metallic = metallic
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


## Cheap visible beam on the road ahead. Hidden until the lights are on.
static func headlight_beam(size: Vector2) -> MeshInstance3D:
	var m := ShaderMaterial.new()
	m.shader = preload("res://scripts/glow.gdshader")
	m.set_shader_parameter("color", Color(1.0, 0.93, 0.75))
	m.set_shader_parameter("strength", 0.3)
	m.set_shader_parameter("cone", 1.0)
	var plane := PlaneMesh.new()
	plane.size = size
	plane.material = m
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.visible = false
	return mi


## Soft dark patch that grounds a vehicle without real-time shadows.
static func blob_shadow(size: Vector2) -> MeshInstance3D:
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var d := Vector2((x + 0.5) / 16.0 - 1.0, (y + 0.5) / 16.0 - 1.0).length()
			img.set_pixel(x, y, Color(0, 0, 0, 0.6 * clampf((1.0 - d) * 2.2, 0.0, 1.0)))
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_texture = ImageTexture.create_from_image(img)
	var plane := PlaneMesh.new()
	plane.size = size
	plane.material = m
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	return mi
