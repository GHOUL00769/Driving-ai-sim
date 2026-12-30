class_name HUD
extends Control
## Touch controls and dashboard readout. Every button and dial comes from one
## generated texture atlas, so the whole interface batches into few draw calls.
## Multi-touch is tracked by hand so GAS and steering work together.

signal tapped(action: String)

const HOLD_ACTIONS := ["throttle", "brake", "steer_left", "steer_right", "handbrake"]
const TAP_ACTIONS := ["camera_toggle", "weather_cycle", "time_skip", "switch_vehicle", "quality_cycle",
	"gear_up", "gear_down", "transmission_toggle"]
const TILE := 128
const ICONS := ["throttle", "brake", "steer_left", "steer_right", "handbrake",
	"camera_toggle", "weather_cycle", "time_skip", "switch_vehicle", "quality_cycle", "dial", "panel",
	"gear_up", "gear_down"]
const ACCENT := {"throttle": Color(0.25, 0.85, 0.45), "brake": Color(0.95, 0.3, 0.25),
	"handbrake": Color(1.0, 0.7, 0.2)}

var quality_name := "LOW":
	set(value):
		quality_name = value
		queue_redraw()

var manual := false:       # shows the gear buttons
	set(value):
		manual = value
		queue_redraw()

var _gear := "1"
var _rpm := 0
var _revs := 0.0
var _notice := ""
var _atlas: ImageTexture
var _touches: Dictionary = {}
var _speed := 0
var _title := ""
var _status := ""
var _fps := 0
var _cpu := 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_atlas = _make_atlas()
	resized.connect(queue_redraw)
	queue_redraw()


func update_info(kmh: float, vehicle: String, weather_name: String, clock: String, cam: String, place: String) -> void:
	var speed := roundi(kmh)
	var title := "%s   %s" % [place.to_upper(), clock]
	var status := "%s · %s · %s" % [vehicle, weather_name, cam]
	var fps := int(Engine.get_frames_per_second())
	if speed == _speed and title == _title and status == _status and fps == _fps:
		return
	_speed = speed
	_title = title
	_status = status
	_fps = fps
	_cpu = roundi((Performance.get_monitor(Performance.TIME_PROCESS) 
		+ Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0)
	queue_redraw()


func update_gear(box: Transmission) -> void:
	var rpm := roundi(box.rpm / 100.0) * 100
	if box.gear_label() == _gear and rpm == _rpm and box.notice == _notice:
		return
	_gear = box.gear_label()
	_rpm = rpm
	_revs = clampf(box.rpm / box.config.redline_rpm, 0.0, 1.0)
	_notice = box.notice
	queue_redraw()


## The gear and RPM box under the speedometer; tapping it changes the mode.
func _gear_rect() -> Rect2:
	return Rect2(size.x * 0.5 - 110.0, 172.0, 220.0, 74.0)


func _input(event: InputEvent) -> void:
	if not (event is InputEventScreenTouch):
		return
	var touch := event as InputEventScreenTouch
	if touch.pressed:
		var action := _action_at(touch.position)
		if action == "":
			return
		_touches[touch.index] = action
		if action in HOLD_ACTIONS:
			Input.action_press(action)
		else:
			tapped.emit(action)
		get_viewport().set_input_as_handled()
	elif _touches.has(touch.index):
		var released: String = _touches[touch.index]
		_touches.erase(touch.index)
		if released in HOLD_ACTIONS:
			Input.action_release(released)
	queue_redraw()


func _rects() -> Dictionary:
	var w := size.x
	var h := size.y
	var out := {
		"steer_left": Rect2(30.0, h - 180.0, 150.0, 150.0),
		"steer_right": Rect2(205.0, h - 180.0, 150.0, 150.0),
		"brake": Rect2(w - 345.0, h - 170.0, 140.0, 140.0),
		"throttle": Rect2(w - 185.0, h - 200.0, 170.0, 170.0),
		"handbrake": Rect2(w - 155.0, h - 325.0, 110.0, 110.0),
	}
	out.transmission_toggle = _gear_rect()
	if manual:
		out.gear_up = Rect2(w - 285.0, h - 420.0, 110.0, 110.0)
		out.gear_down = Rect2(w - 285.0, h - 300.0, 110.0, 110.0)
	var x := w - 100.0
	for action in ["camera_toggle", "weather_cycle", "time_skip", "switch_vehicle", "quality_cycle"]:
		out[action] = Rect2(x, 18.0, 82.0, 82.0)
		x -= 96.0
	return out


func _action_at(pos: Vector2) -> String:
	var rects := _rects()
	for action in rects:
		if rects[action].has_point(pos):
			return action
	return ""


func _tile(name_: String) -> Rect2:
	var i := ICONS.find(name_)
	return Rect2((i % 4) * TILE, (i / 4) * TILE, TILE, TILE)


func _draw() -> void:
	var rects := _rects()
	var dial := Rect2(size.x * 0.5 - 80.0, 8.0, 160.0, 160.0)
	# All atlas quads first, then all text, so each batches together.
	draw_texture_rect_region(_atlas, Rect2(14.0, 14.0, 330.0, 92.0), _tile("panel"))
	draw_texture_rect_region(_atlas, dial, _tile("dial"))
	var box := _gear_rect()
	draw_texture_rect_region(_atlas, box, _tile("panel"))
	for action in rects:
		if action == "transmission_toggle":
			continue
		var pressed := _touches.values().has(action)
		var tint: Color = ACCENT.get(action, Color.WHITE)
		var rect: Rect2 = rects[action]
		if pressed:
			rect = rect.grow(-5.0)
		draw_texture_rect_region(_atlas, rect, _tile(action), Color(tint, 1.0 if pressed else 0.72))
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(28.0, 48.0), _title, HORIZONTAL_ALIGNMENT_LEFT, 310.0, 26)
	draw_string(font, Vector2(28.0, 76.0), _status, HORIZONTAL_ALIGNMENT_LEFT, 310.0, 17, Color(0.8, 0.85, 0.9))
	draw_string(font, Vector2(28.0, 98.0), "%d FPS   cpu %d ms" % [_fps, _cpu], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.6, 0.9, 0.6))
	draw_string(font, dial.position + Vector2(0.0, 92.0), str(_speed), HORIZONTAL_ALIGNMENT_CENTER, dial.size.x, 56)
	draw_string(font, dial.position + Vector2(0.0, 118.0), "km/h", HORIZONTAL_ALIGNMENT_CENTER, dial.size.x, 18,
		Color(0.75, 0.8, 0.85))
	draw_string(font, box.position + Vector2(20.0, 50.0), _gear, HORIZONTAL_ALIGNMENT_LEFT, -1, 46)
	draw_string(font, box.position + Vector2(64.0, 30.0), "%d rpm" % _rpm, HORIZONTAL_ALIGNMENT_LEFT, -1, 20)
	var mode := _notice if _notice != "" else ("MANUAL" if manual else "AUTO")
	draw_string(font, box.position + Vector2(64.0, 52.0), mode, HORIZONTAL_ALIGNMENT_LEFT, -1, 15,
		Color(1.0, 0.45, 0.35) if _notice != "" else Color(0.55, 0.75, 1.0))
	var bar := Rect2(box.position + Vector2(20.0, 60.0), Vector2(180.0, 6.0))
	draw_rect(bar, Color(1.0, 1.0, 1.0, 0.15))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * _revs, bar.size.y)),
		Color(0.95, 0.3, 0.25) if _revs > 0.9 else Color(0.3, 0.7, 1.0))
	var q: Rect2 = rects["quality_cycle"]
	draw_string(font, q.position + Vector2(0.0, q.size.y + 18.0), quality_name, HORIZONTAL_ALIGNMENT_CENTER,
		q.size.x, 14)


func _make_atlas() -> ImageTexture:
	var img := Image.create(TILE * 4, TILE * 4, false, Image.FORMAT_RGBA8)
	for index in ICONS.size():
		var icon: String = ICONS[index]
		var origin := Vector2i((index % 4) * TILE, (index / 4) * TILE)
		for y in TILE:
			for x in TILE:
				var p := (Vector2(x + 0.5, y + 0.5) / TILE - Vector2(0.5, 0.5)) * 2.0
				img.set_pixel(origin.x + x, origin.y + y, _pixel(icon, p))
	return ImageTexture.create_from_image(img)


## Colour of one atlas pixel; p runs from -1 to 1 across the tile.
func _pixel(icon: String, p: Vector2) -> Color:
	var glass := Color(0.04, 0.06, 0.09, 0.62)
	if icon == "panel":
		var q := Vector2(maxf(absf(p.x) - 0.9, 0.0), maxf(absf(p.y) - 0.72, 0.0) * 0.4)
		return Color(glass, glass.a * clampf((0.1 - q.length()) * 40.0, 0.0, 1.0))
	var r := p.length()
	if r > 0.98:
		return Color(0, 0, 0, 0)
	if icon == "dial":
		var deg := rad_to_deg(atan2(p.y, p.x))
		if r > 0.78 and r < 0.9 and not (deg > 50.0 and deg < 130.0):
			return Color(0.95, 0.97, 1.0, 0.95 if fposmod(deg, 15.0) < 4.0 else 0.3)
		return glass
	if r > 0.88:
		return Color(1, 1, 1, clampf((0.98 - r) * 30.0, 0.0, 0.9))
	return Color(1, 1, 1, 1.0) if _icon_covers(icon, p) else Color(glass, 0.5)


func _icon_covers(icon: String, p: Vector2) -> bool:
	var ax := absf(p.x)
	var ay := absf(p.y)
	match icon:
		"steer_left":
			return p.x > -0.5 and p.x < 0.3 and ay < (p.x + 0.5) * 0.65
		"gear_up":                        # plus
			return (ax < 0.09 and ay < 0.42) or (ay < 0.09 and ax < 0.42)
		"gear_down":                      # minus
			return ay < 0.09 and ax < 0.42
		"steer_right":
			return p.x < 0.5 and p.x > -0.3 and ay < (0.5 - p.x) * 0.65
		"throttle":                       # accelerator pedal
			return ax < 0.2 and ay < 0.52 and fposmod(p.y + 0.52, 0.26) < 0.19
		"brake":                          # wide brake pedal
			return ax < 0.45 and ay < 0.3 and fposmod(p.x + 0.45, 0.22) < 0.16
		"handbrake":                      # (P) in a ring
			var ring := absf(p.length() - 0.55) < 0.07
			var stem := p.x > -0.22 and p.x < -0.07 and ay < 0.34
			var bowl := p.x >= -0.07 and absf(Vector2(p.x + 0.02, p.y + 0.12).length() - 0.17) < 0.07
			return ring or stem or bowl
		"camera_toggle":
			var body := ax < 0.55 and p.y > -0.25 and p.y < 0.4
			var bump := ax < 0.22 and p.y > -0.42 and p.y <= -0.25
			var lens := Vector2(p.x, p.y - 0.07).length()
			return (body or bump) and not (lens > 0.14 and lens < 0.24)
		"weather_cycle":                  # cloud with rain
			var cloud := Vector2(p.x + 0.22, p.y - 0.0).length() < 0.24 or Vector2(p.x - 0.05, p.y + 0.18).length() < 0.32 \
				or Vector2(p.x - 0.3, p.y - 0.02).length() < 0.22 or (ax < 0.34 and p.y > 0.0 and p.y < 0.22)
			var rain := p.y > 0.32 and p.y < 0.55 and fposmod(p.x + p.y * 0.5 + 0.05, 0.28) < 0.08 and ax < 0.45
			return cloud or rain
		"time_skip":                      # clock
			var rim := absf(p.length() - 0.55) < 0.07
			return rim or (ax < 0.06 and p.y < 0.06 and p.y > -0.4) or (ay < 0.06 and p.x > 0.0 and p.x < 0.32)
		"switch_vehicle":                 # car side view
			var body := ax < 0.62 and p.y > -0.05 and p.y < 0.25
			var roof := ax < 0.32 - (p.y + 0.3) * -0.4 and p.y > -0.32 and p.y <= -0.05
			var wheel := Vector2(ax - 0.36, p.y - 0.28).length() < 0.16
			return body or roof or wheel
		"quality_cycle":                  # three settings sliders
			for k in 3:
				var y := -0.32 + k * 0.32
				var knob: float = [0.2, -0.25, 0.05][k]
				if (ax < 0.52 and absf(p.y - y) < 0.035) or Vector2(p.x - knob, p.y - y).length() < 0.11:
					return true
	return false
