class_name Station
extends Node3D
## One fuel station and repair shop, built in code: forecourt, canopy with two
## pumps, workshop bay, office, parking, road sign and night lighting. The whole
## structure is a single mesh. Local x runs along the road, z away from it.

const DRAW_DISTANCE := 700.0

var _data: WorldData
var _index := 0
var _kit := MeshKit.new()
var _body := StaticBody3D.new()
var _glow: MeshInstance3D


func build(data: WorldData, index: int, solid: Material, glow: Material) -> void:
	_data = data
	_index = index
	var x_axis := Vector3(data.station_x[index].x, 0.0, data.station_x[index].y)
	var z_axis := Vector3(data.station_z[index].x, 0.0, data.station_z[index].y)
	var origin := data.from_station(index, 0.0, 0.0)
	transform = Transform3D(Basis(x_axis, Vector3.UP, z_axis), Vector3(origin.x, data.station_y[index], origin.y))
	add_child(_body)
	_forecourt()
	_pumps()
	_workshop()
	_sign()
	var mi := _kit.add_to(self, solid)
	mi.visibility_range_end = DRAW_DISTANCE
	_light_pools(glow)
	_kit = null


func set_night(night: bool) -> void:
	_glow.visible = night


## Ground height at a local point, relative to this node.
func floor_at(u: float, d: float) -> float:
	var p := _data.from_station(_index, u, d)
	return _data.height_at(p.x, p.y) - _data.station_y[_index]


func _at(u: float, y: float, d: float) -> Vector3:
	return Vector3(u, floor_at(u, d) + y, d)


func _box(u: float, y: float, d: float, size: Vector3, color: Color, solid := false) -> void:
	var centre := _at(u, y, d)
	_kit.box(centre, size, color)
	if solid:
		var shape := BoxShape3D.new()
		shape.size = size
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.position = centre
		_body.add_child(cs)


## A flat painted patch that follows the ground.
func _patch(u0: float, u1: float, d0: float, d1: float, lift: float, color: Color, cell := 4.0) -> void:
	var nu := ceili((u1 - u0) / cell)
	var nd := ceili((d1 - d0) / cell)
	for i in nu:
		for j in nd:
			var a := lerpf(u0, u1, float(i) / nu)
			var b := lerpf(u0, u1, float(i + 1) / nu)
			var c := lerpf(d0, d1, float(j) / nd)
			var e := lerpf(d0, d1, float(j + 1) / nd)
			_kit.quad(_at(a, lift, c), _at(b, lift, c), _at(b, lift, e), _at(a, lift, e), color,
				_at((a + b) * 0.5, -5.0, (c + e) * 0.5))


func _forecourt() -> void:
	var u := WorldData.PAD_U
	_patch(-u, u, 0.0, WorldData.PAD_DEPTH, 0.05, Color(0.50, 0.50, 0.49))
	_patch(-20.0, -2.0, 3.0, 17.0, 0.07, Color(0.30, 0.30, 0.32))       # pump lanes
	_patch(3.6, 11.9, 6.0, 12.0, 0.07, Color(0.30, 0.30, 0.32))        # bay approach
	for k in [-u + 0.2, u - 0.2]:                                      # edge lines
		_patch(k - 0.1, k + 0.1, 0.5, WorldData.PAD_DEPTH, 0.09, Color(0.92, 0.92, 0.85))
	var paint := Color(0.93, 0.93, 0.88)
	for k in 5:                                                        # parking
		var at := -18.0 + k * 3.5
		_patch(at - 0.06, at + 0.06, 20.0, 25.0, 0.09, paint)
	_patch(-18.0, -4.0, 25.0, 25.12, 0.09, paint)
	for k in 2:                                                        # planters
		_box(-21.5 + k * 43.0, 0.3, 24.0, Vector3(2.4, 0.6, 2.4), Color(0.42, 0.40, 0.38), true)
		_box(-21.5 + k * 43.0, 0.9, 24.0, Vector3(1.8, 0.8, 1.8), Color(0.22, 0.42, 0.16))


func _pumps() -> void:
	var d := WorldData.PUMP_D
	var steel := Color(0.82, 0.84, 0.87)
	var blue := Color(0.08, 0.32, 0.78)
	_patch(-17.6, -4.4, d - 0.7, d + 0.7, 0.14, Color(0.78, 0.76, 0.70), 2.0)
	for u in [-17.0, -5.0]:                                            # canopy pillars
		_box(u, 2.4, d, Vector3(0.4, 4.8, 0.4), steel, true)
	_box(-11.0, 5.0, d, Vector3(16.0, 0.45, 11.0), Color(0.93, 0.94, 0.96))
	for side in [-5.52, 5.52]:                                         # coloured fascia
		_box(-11.0, 5.0, d + side, Vector3(16.1, 0.5, 0.06), blue)
	for side in [-8.02, 8.02]:
		_box(-11.0 + side, 5.0, d, Vector3(0.06, 0.5, 11.1), blue)
	for u in [-15.0, -11.0, -7.0]:                                     # lamps (lit at night)
		for off in [-3.0, 3.0]:
			_box(u, 4.74, d + off, Vector3(1.6, 0.08, 0.5), Color(1.0, 0.96, 0.82, 0.5))
	for u in WorldData.PUMPS_U:
		_box(u, 0.95, d, Vector3(0.9, 1.7, 0.55), Color(0.85, 0.14, 0.10), true)
		_box(u, 1.92, d, Vector3(1.0, 0.25, 0.65), Color(0.95, 0.95, 0.95))
		for side in [-0.29, 0.29]:
			_box(u, 1.4, d + side, Vector3(0.6, 0.42, 0.03), Color(0.35, 0.75, 0.95, 0.5))   # display
			_box(u + 0.3, 0.85, d + side, Vector3(0.1, 0.45, 0.08), Color(0.06, 0.06, 0.07))  # nozzle
	_label("FUEL", _at(-11.0, 5.0, d - 5.58), PI, 0.011)


func _workshop() -> void:
	var wall := Color(0.80, 0.78, 0.72)
	var trim := Color(0.14, 0.17, 0.22)
	var glass := Color(0.45, 0.62, 0.75, 0.5)
	_patch(3.0, 19.0, 12.0, 23.0, 0.08, Color(0.40, 0.40, 0.41))
	_box(11.0, 2.1, 23.0, Vector3(16.3, 4.2, 0.3), wall, true)        # back
	_box(3.0, 2.1, 17.5, Vector3(0.3, 4.2, 11.0), wall, true)         # bay side
	_box(12.2, 2.1, 17.5, Vector3(0.3, 4.2, 11.0), wall, true)        # partition
	_box(19.0, 2.1, 17.5, Vector3(0.3, 4.2, 11.0), wall, true)        # office side
	_box(15.6, 2.1, 12.0, Vector3(7.0, 4.2, 0.3), wall, true)         # office front
	_box(3.6, 1.95, 12.0, Vector3(0.9, 3.9, 0.4), trim, true)         # door posts
	_box(11.8, 1.95, 12.0, Vector3(0.6, 3.9, 0.4), trim, true)
	_box(7.7, 4.0, 12.0, Vector3(8.6, 0.6, 0.45), trim)               # lintel
	_box(11.0, 4.4, 17.5, Vector3(17.0, 0.35, 11.8), trim)            # roof
	for u in [14.3, 17.0]:
		_box(u, 2.2, 11.83, Vector3(2.0, 1.6, 0.06), glass)
	_box(15.6, 1.1, 11.83, Vector3(0.9, 2.2, 0.07), Color(0.30, 0.20, 0.12))
	_box(19.17, 2.2, 17.5, Vector3(0.06, 1.4, 5.0), glass)
	# Inside the bay: lift rails, bench, tool chest, tyres and strip lights.
	for u in [6.4, 9.1]:
		_patch(u - 0.3, u + 0.3, 14.0, 20.5, 0.11, Color(0.92, 0.70, 0.12), 3.5)
	_box(7.6, 0.5, 22.4, Vector3(4.0, 1.0, 0.8), Color(0.45, 0.30, 0.18), true)
	_box(3.7, 0.8, 20.0, Vector3(0.8, 1.6, 1.4), Color(0.75, 0.12, 0.08), true)
	for k in 3:
		_box(11.5, 0.2 + k * 0.36, 21.5, Vector3(0.9, 0.3, 0.9), Color(0.05, 0.05, 0.055))
	for d in [15.0, 19.0]:
		_box(7.7, 4.18, d, Vector3(4.0, 0.08, 0.3), Color(1.0, 0.98, 0.9, 0.5))
	_label("REPAIR  GARAGE", _at(7.7, 4.0, 11.74), PI, 0.0075)
	_label("SHOP", _at(15.6, 3.55, 11.8), PI, 0.0065)


func _sign() -> void:
	_box(-22.0, 2.6, 3.0, Vector3(0.3, 5.2, 0.3), Color(0.45, 0.47, 0.5), true)
	_box(-22.0, 6.1, 3.0, Vector3(0.35, 2.4, 3.4), Color(0.06, 0.20, 0.55))
	_box(-22.0, 7.4, 3.0, Vector3(0.4, 0.18, 3.6), Color(1.0, 0.8, 0.2, 0.5))
	for side in [1.0, -1.0]:
		var at := _at(-22.0 + 0.2 * side, 6.55, 3.0)
		_label("FUEL", at, PI * 0.5 * side, 0.009)
		_label("REPAIR", at - Vector3(0.0, 0.9, 0.0), PI * 0.5 * side, 0.007)


func _label(text: String, at: Vector3, yaw: float, pixel: float) -> void:
	var label := Label3D.new()
	label.text = text
	label.font_size = 96
	label.pixel_size = pixel
	label.double_sided = false
	label.position = at
	label.rotation.y = yaw
	label.visibility_range_end = 260.0
	add_child(label)


## Painted pools of light under the canopy and in the bay, shown at night.
func _light_pools(glow: Material) -> void:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	for pool in [[-15.0, 10.0, 7.0, 8.0], [-7.0, 10.0, 7.0, 8.0], [7.7, 16.0, 4.0, 6.0]]:
		var corners := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
		for k in [0, 1, 2, 0, 2, 3]:
			var c: Vector2 = corners[k]
			verts.append(_at(pool[0] + c.x * pool[2], 0.16, pool[1] + c.y * pool[3]))
			uvs.append(c * 0.5 + Vector2(0.5, 0.5))
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = verts
	a[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	_glow = MeshInstance3D.new()
	_glow.mesh = mesh
	_glow.material_override = glow
	_glow.visible = false
	_glow.visibility_range_end = 300.0
	add_child(_glow)
