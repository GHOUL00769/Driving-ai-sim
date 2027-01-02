class_name GaugeCluster
extends Node3D
## A live instrument panel: a small canvas drawn from the vehicle's real speed,
## fuel, gear and lamps, shown on a quad in the cockpit. It is redrawn only when
## something on it changes. There is no rev counter.

const SIZE := Vector2i(384, 192)
const LAYOUTS := {"car": "car", "suv": "car", "classic": "classic", "sport": "sport",
	"race": "race", "van": "truck", "truck": "truck", "bus": "bus", "moto": "moto",
	"scooter": "scooter"}

## A panel never looks narrower than this from the seat (width over distance).
const MIN_SPREAD := 0.42
const MAX_DROP := 0.25      # the furthest a steering wheel is lowered, metres

var layout := "car"
var dial_max := 140.0
var speed := 0.0            # km/h shown by needle and figures
var fuel := 1.0             # 0..1
var gear := "1"
var lamps := {"low": false, "lights": false, "left": false, "right": false,
	"handbrake": false, "damage": false}

var _viewport: SubViewport
var _face: Control
var _quad: MeshInstance3D
var _shown: Array = []


func _init(kind: String, top_kmh: float, width: float) -> void:
	layout = LAYOUTS[kind]
	dial_max = ceilf((top_kmh + 10.0) / 20.0) * 20.0
	_viewport = SubViewport.new()
	_viewport.size = SIZE
	_viewport.disable_3d = true
	_viewport.transparent_bg = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_viewport)
	_face = Control.new()
	_face.size = SIZE
	_face.draw.connect(_draw_face)
	_viewport.add_child(_face)
	var quad := QuadMesh.new()
	quad.size = Vector2(width, width * SIZE.y / SIZE.x)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	material.disable_fog = true
	material.albedo_texture = _viewport.get_texture()
	quad.material = material
	_quad = MeshInstance3D.new()
	_quad.mesh = quad
	_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_quad)


## Places the panel at `at` (in the parent's space), facing `toward`.
func face_toward(at: Vector3, toward: Vector3) -> void:
	var out := (toward - at).normalized()
	var right := Vector3.UP.cross(out).normalized()
	transform = Transform3D(Basis(right, out.cross(right), out), at)


## How far `wheels` must come down for their rims to stop covering `panel` as
## seen from `eye`. Everything is measured in `frame`'s space.
static func wheel_excess(wheels: Array, frame: Node3D, eye: Vector3, panel: GaugeCluster) -> float:
	var to_frame := frame.global_transform.affine_inverse()
	var shown := to_frame * panel.global_transform
	var half: float = (panel._quad.mesh as QuadMesh).size.y * 0.5
	var bottom := shown * Vector3(0.0, -half, 0.0)
	# The slope of the sight line to the panel's lower edge.
	var slope := (bottom.y - eye.y) / Vector2(bottom.x - eye.x, bottom.z - eye.z).length()
	var excess := 0.0
	for wheel: Node3D in wheels:
		var meshes: Array = wheel.find_children("*", "MeshInstance3D", true, false)
		if wheel is MeshInstance3D:
			meshes.append(wheel)
		for mesh: MeshInstance3D in meshes:
			var place := to_frame * mesh.global_transform
			for point in mesh.mesh.get_faces():
				var p := place * point
				var reach := Vector2(p.x - eye.x, p.z - eye.z).length()
				excess = maxf(excess, p.y - (eye.y + slope * reach))
	return excess


## Lowers the wheels, and any columns with them, until the panel reads clear
## above the rim. Returns how far they moved.
static func clear_wheel(wheels: Array, columns: Array, frame: Node3D, eye: Vector3,
		panel: GaugeCluster) -> float:
	var drop := minf(wheel_excess(wheels, frame, eye, panel), MAX_DROP)
	if drop > 0.0:
		var down := frame.global_basis.y.normalized() * -drop
		for node: Node3D in wheels + columns:
			node.global_position += down
	return drop


func show_state(kmh: float, level: float, gear_label: String, lit: Dictionary) -> void:
	# Steps too small to see are not worth a redraw.
	var now := [snappedf(kmh, 0.5), ceili(level * 100.0), gear_label, lit.low, lit.lights,
		lit.left, lit.right, lit.handbrake, lit.damage]
	speed = kmh
	fuel = level
	gear = gear_label
	lamps = lit.duplicate()
	if now != _shown:
		_shown = now
		_face.queue_redraw()
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


## Where the needle of a dial running from `low` to `high` points, in radians.
static func needle_angle(value: float, low: float, high: float) -> float:
	return deg_to_rad(lerpf(140.0, 400.0, clampf((value - low) / (high - low), 0.0, 1.0)))


func _draw_face() -> void:
	match layout:
		"classic":
			var cream := Color(0.93, 0.88, 0.74)
			var ink := Color(0.16, 0.12, 0.08)
			_panel(Color(0.30, 0.17, 0.09), Color(0.80, 0.70, 0.45))
			_dial(Vector2(100, 92), 86.0, cream, ink, Color(0.75, 0.12, 0.08), Color(0.85, 0.85, 0.88))
			_fuel_dial(Vector2(292, 82), 66.0, cream, ink, Color(0.75, 0.12, 0.08), Color(0.85, 0.85, 0.88))
			_gear_box(Rect2(178, 40, 44, 56), cream, ink, 44)
			_lamp_row(Vector2(210, 170), 31.0)
		"sport":
			_panel(Color(0.05, 0.05, 0.06), Color(0.9, 0.16, 0.1))
			_dial(Vector2(126, 98), 90.0, Color(0.08, 0.08, 0.09), Color.WHITE, Color(1.0, 0.2, 0.1), Color(0.9, 0.16, 0.1))
			_figure(Rect2(86, 118, 80, 34), str(roundi(speed)), 34, Color.WHITE)
			_gear_box(Rect2(232, 14, 70, 92), Color(0.12, 0.12, 0.14), Color(1.0, 0.85, 0.2), 72)
			_fuel_bar(Rect2(326, 16, 34, 112), true, Color(1.0, 0.45, 0.15))
			_lamp_row(Vector2(242, 152), 30.0)
		"race":
			_panel(Color(0.04, 0.04, 0.05), Color(0.2, 0.9, 1.0))
			_gear_box(Rect2(142, 8, 100, 132), Color(0.1, 0.1, 0.12), Color(1.0, 0.9, 0.2), 112)
			_figure(Rect2(8, 34, 128, 70), str(roundi(speed)), 64, Color.WHITE)
			_label(Vector2(72, 130), "km/h", 24, Color(0.6, 0.8, 0.9))
			_fuel_bar(Rect2(262, 40, 104, 34), false, Color(0.2, 0.9, 1.0))
			_label(Vector2(314, 106), "FUEL %d%%" % ceili(fuel * 100.0), 22, Color(0.6, 0.8, 0.9))
			_lamp_row(Vector2(36, 168), 62.0)
		"truck":
			_panel(Color(0.10, 0.10, 0.10), Color(0.55, 0.55, 0.57))
			_dial(Vector2(92, 82), 78.0, Color(0.03, 0.03, 0.03), Color.WHITE, Color(1.0, 0.55, 0.1), Color(0.5, 0.5, 0.52))
			_fuel_dial(Vector2(292, 82), 78.0, Color(0.03, 0.03, 0.03), Color.WHITE, Color(1.0, 0.55, 0.1), Color(0.5, 0.5, 0.52))
			_gear_box(Rect2(168, 22, 48, 66), Color(0.02, 0.05, 0.02), Color(0.4, 1.0, 0.5), 50)
			_figure(Rect2(162, 96, 60, 30), str(roundi(speed)), 30, Color.WHITE)
			_lamp_row(Vector2(36, 174), 62.0)
		"bus":
			_panel(Color(0.12, 0.13, 0.16), Color(0.95, 0.75, 0.2))
			_figure(Rect2(12, 18, 188, 88), str(roundi(speed)), 86, Color(1.0, 0.82, 0.3))
			_label(Vector2(106, 132), "km/h", 24, Color(0.8, 0.8, 0.85))
			_gear_box(Rect2(206, 22, 56, 82), Color(0.03, 0.03, 0.04), Color.WHITE, 62)
			_fuel_dial(Vector2(322, 70), 56.0, Color(0.03, 0.03, 0.03), Color.WHITE, Color(1.0, 0.55, 0.1), Color(0.95, 0.75, 0.2))
			_lamp_row(Vector2(36, 166), 62.0)
		"moto":
			_panel(Color(0.08, 0.08, 0.09), Color(0.6, 0.62, 0.66))
			_dial(Vector2(108, 98), 92.0, Color(0.02, 0.02, 0.03), Color.WHITE, Color(1.0, 0.35, 0.1), Color(0.75, 0.77, 0.8))
			_gear_box(Rect2(86, 120, 44, 48), Color(0.1, 0.1, 0.12), Color(0.4, 1.0, 0.5), 38)
			_figure(Rect2(206, 14, 96, 50), str(roundi(speed)), 46, Color.WHITE)
			_label(Vector2(338, 50), "km/h", 20, Color(0.7, 0.75, 0.8))
			_fuel_bar(Rect2(214, 74, 150, 28), false, Color(0.3, 0.85, 0.45))
			_label(Vector2(289, 126), "FUEL", 20, Color(0.7, 0.75, 0.8))
			_lamp_row(Vector2(226, 166), 31.0)
		"scooter":
			var ink := Color(0.06, 0.12, 0.10)
			_panel(Color(0.66, 0.80, 0.70), Color(0.25, 0.3, 0.3))
			_figure(Rect2(20, 12, 200, 98), str(roundi(speed)), 94, ink)
			_label(Vector2(256, 100), "km/h", 24, ink)
			_gear_box(Rect2(300, 20, 62, 82), Color(0.56, 0.71, 0.61), ink, 58)
			for i in 8:
				var on := fuel * 8.0 > i
				_face.draw_rect(Rect2(24 + i * 26, 118, 20, 24), ink if on else Color(ink, 0.15))
			_label(Vector2(296, 140), "%d%%" % ceili(fuel * 100.0), 24, ink)
			_lamp_row(Vector2(36, 170), 62.0)
		_:
			_panel(Color(0.07, 0.08, 0.10), Color(0.35, 0.6, 0.9))
			_dial(Vector2(104, 96), 90.0, Color(0.02, 0.03, 0.05), Color.WHITE, Color(1.0, 0.35, 0.1), Color(0.35, 0.6, 0.9))
			_figure(Rect2(64, 116, 80, 34), str(roundi(speed)), 32, Color.WHITE)
			_gear_box(Rect2(202, 20, 48, 66), Color(0.1, 0.12, 0.16), Color.WHITE, 52)
			_fuel_dial(Vector2(316, 76), 58.0, Color(0.02, 0.03, 0.05), Color.WHITE, Color(1.0, 0.35, 0.1), Color(0.35, 0.6, 0.9))
			_lamp_row(Vector2(218, 160), 33.0)


func _panel(fill: Color, edge: Color) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(4)
	box.set_corner_radius_all(26)
	_face.draw_style_box(box, Rect2(Vector2.ZERO, SIZE))


func _label(centre: Vector2, text: String, font_size: int, colour: Color) -> void:
	var font := ThemeDB.fallback_font
	_face.draw_string(font, Vector2(centre.x - 90.0, centre.y), text, HORIZONTAL_ALIGNMENT_CENTER, 180.0,
		font_size, colour)


func _figure(box: Rect2, text: String, font_size: int, colour: Color) -> void:
	_label(Vector2(box.get_center().x, box.get_center().y + font_size * 0.36), text, font_size, colour)


func _gear_box(box: Rect2, fill: Color, ink: Color, font_size: int) -> void:
	_face.draw_rect(box, fill)
	_face.draw_rect(box, Color(ink, 0.5), false, 2.0)
	_figure(box, gear, font_size, Color(1.0, 0.45, 0.35) if gear == "R" else ink)


func _needle(centre: Vector2, angle: float, length: float, colour: Color) -> void:
	var along := Vector2.from_angle(angle)
	var across := along.orthogonal() * 4.0
	_face.draw_colored_polygon(PackedVector2Array([centre + across, centre + along * length,
		centre - across, centre - along * 10.0]), colour)
	_face.draw_circle(centre, 8.0, colour.darkened(0.4))


func _dial(centre: Vector2, radius: float, fill: Color, ink: Color, pointer: Color, ring: Color) -> void:
	_face.draw_circle(centre, radius, fill)
	_face.draw_arc(centre, radius - 2.0, 0.0, TAU, 40, ring, 4.0)
	var step := 20.0 if dial_max <= 160.0 else 40.0
	var value := 0.0
	while value <= dial_max + 0.1:
		var along := Vector2.from_angle(needle_angle(value, 0.0, dial_max))
		_face.draw_line(centre + along * (radius - 16.0), centre + along * (radius - 6.0), ink, 3.0)
		_label(centre + along * (radius - 30.0) + Vector2(0.0, 6.0), str(roundi(value)), 17, ink)
		value += step
	_needle(centre, needle_angle(speed, 0.0, dial_max), radius - 10.0, pointer)


func _fuel_dial(centre: Vector2, radius: float, fill: Color, ink: Color, pointer: Color, ring: Color) -> void:
	_face.draw_circle(centre, radius, fill)
	_face.draw_arc(centre, radius - 2.0, 0.0, TAU, 32, ring, 4.0)
	# From empty at ten o'clock to full at two.
	var at := func(level: float) -> float: return deg_to_rad(lerpf(205.0, 335.0, clampf(level, 0.0, 1.0)))
	_face.draw_arc(centre, radius - 10.0, at.call(0.0), at.call(FuelTank.LOW), 6, Color(1.0, 0.3, 0.2), 7.0)
	for i in 5:
		var along := Vector2.from_angle(at.call(i / 4.0))
		_face.draw_line(centre + along * (radius - 16.0), centre + along * (radius - 6.0), ink, 3.0)
	_label(centre + Vector2(-radius * 0.55, -radius * 0.08), "E", 22, ink)
	_label(centre + Vector2(radius * 0.55, -radius * 0.08), "F", 22, ink)
	_label(centre + Vector2(0.0, radius * 0.52), "FUEL", 18, ink)
	_needle(centre, at.call(fuel), radius - 12.0, pointer)


func _fuel_bar(box: Rect2, upright: bool, colour: Color) -> void:
	_face.draw_rect(box, Color(1.0, 1.0, 1.0, 0.12))
	var fill := Color(1.0, 0.3, 0.2) if fuel <= FuelTank.LOW else colour
	var part := box
	if upright:
		part.size.y = box.size.y * fuel
		part.position.y = box.end.y - part.size.y
	else:
		part.size.x = box.size.x * fuel
	_face.draw_rect(part, fill)
	_face.draw_rect(box, Color(1.0, 1.0, 1.0, 0.5), false, 2.0)


## Warning lamps, left to right: left indicator, low fuel, handbrake, damage,
## headlights, right indicator. Unlit ones stay faintly visible.
func _lamp_row(from: Vector2, step: float) -> void:
	var order := ["left", "low", "handbrake", "damage", "lights", "right"]
	var colours := {"left": Color(0.2, 1.0, 0.35), "right": Color(0.2, 1.0, 0.35),
		"low": Color(1.0, 0.7, 0.1), "handbrake": Color(1.0, 0.25, 0.2),
		"damage": Color(1.0, 0.7, 0.1), "lights": Color(0.35, 0.65, 1.0)}
	for i in order.size():
		var key: String = order[i]
		var c := from + Vector2(step * i, 0.0)
		var on: bool = lamps[key]
		_face.draw_circle(c, 15.0, Color(0.02, 0.02, 0.02, 0.9))
		var colour: Color = colours[key] if on else Color(0.45, 0.45, 0.48, 0.45)
		match key:
			"left", "right":
				var s := -1.0 if key == "left" else 1.0
				_face.draw_colored_polygon(PackedVector2Array([c + Vector2(13.0 * s, 0.0),
					c + Vector2(0.0, -11.0), c + Vector2(0.0, 11.0)]), colour)
				_face.draw_rect(Rect2(c.x - (11.0 if s > 0.0 else 0.0), c.y - 4.0, 11.0, 8.0), colour)
			"low":      # a fuel pump
				_face.draw_rect(Rect2(c + Vector2(-9, -10), Vector2(12, 20)), colour)
				_face.draw_rect(Rect2(c + Vector2(-6, -7), Vector2(6, 6)), Color(0.02, 0.02, 0.02))
				_face.draw_polyline(PackedVector2Array([c + Vector2(3, -2), c + Vector2(9, 2),
					c + Vector2(9, 8), c + Vector2(6, 8)]), colour, 2.5)
			"handbrake":
				_face.draw_arc(c, 11.0, 0.0, TAU, 20, colour, 2.5)
				_label(c + Vector2(0.0, 6.0), "P", 17, colour)
			"damage":
				_face.draw_polyline(PackedVector2Array([c + Vector2(0, -11), c + Vector2(12, 9),
					c + Vector2(-12, 9), c + Vector2(0, -11)]), colour, 2.5)
				_label(c + Vector2(0.0, 8.0), "!", 16, colour)
			"lights":   # a lamp with its beam
				_face.draw_colored_polygon(PackedVector2Array([c + Vector2(1, -9), c + Vector2(8, -6),
					c + Vector2(11, 0), c + Vector2(8, 6), c + Vector2(1, 9)]), colour)
				for y in [-6.0, 0.0, 6.0]:
					_face.draw_line(c + Vector2(-12, y + 2.0), c + Vector2(-2, y), colour, 2.5)
