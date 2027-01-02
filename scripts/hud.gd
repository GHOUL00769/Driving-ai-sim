class_name HUD
extends Control
## Touch controls and dashboard readout. Every button and dial comes from one
## generated texture atlas, so the whole interface batches into few draw calls.
## Multi-touch is tracked by hand so GAS and steering work together.

signal tapped(action: String)

const HOLD_ACTIONS := ["throttle", "brake", "steer_left", "steer_right", "handbrake"]
const TAP_ACTIONS := ["camera_toggle", "weather_cycle", "time_skip", "switch_vehicle", "quality_cycle",
	"gear_up", "gear_down", "transmission_toggle",
	"gear_menu", "turn_left", "turn_right", "lights"]
const TILE := 128
const ICONS := ["throttle", "brake", "steer_left", "steer_right", "handbrake",
	"camera_toggle", "weather_cycle", "time_skip", "switch_vehicle", "quality_cycle", "gear_menu", "panel",
	"gear_up", "gear_down", "turn_left", "turn_right", "lights"]
const ACCENT := {"throttle": Color(0.25, 0.85, 0.45), "brake": Color(0.95, 0.3, 0.25),
	"handbrake": Color(1.0, 0.7, 0.2)}

var quality_name := "LOW":
	set(value):
		quality_name = value
		queue_redraw()

var manual := false:       # in automatic the + and - buttons are disabled
	set(value):
		manual = value
		queue_redraw()

var gear_open := false     # the panel around the gear button
var speedometer: SpeedReadout
var tow_offered := false:     # shown when the tank is empty and stopped
	set(value):
		if value != tow_offered:
			tow_offered = value
			queue_redraw()

var service := "":            # the button offered where the vehicle stands
	set(value):
		if value != service:
			service = value
			queue_redraw()
var cash := 0:
	set(value):
		if value != cash:
			cash = value
			queue_redraw()
var hint := "":               # the way to the nearest station, when needed
	set(value):
		if value != hint:
			hint = value
			queue_redraw()
var blocked := false:         # a window is open over the controls
	set(value):
		blocked = value
		if value:
			for action in _touches.values():
				if action in HOLD_ACTIONS:
					Input.action_release(action)
			_touches.clear()
			queue_redraw()

var _left_lit := false
var _right_lit := false
var _lights_lit := false
var _gear := "1"
var _rpm := 0
var _notice := ""
var _atlas: ImageTexture
var _touches: Dictionary = {}
var _title := ""
var _status := ""
var _fps := 0
var _cpu := 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_atlas = _make_atlas()
	speedometer = SpeedReadout.new()
	add_child(speedometer)
	resized.connect(queue_redraw)
	queue_redraw()


func update_info(vehicle: String, weather_name: String, clock: String, cam: String, place: String) -> void:
	var title := "%s   %s" % [place.to_upper(), clock]
	var status := "%s · %s · %s" % [vehicle, weather_name, cam]
	var fps := int(Engine.get_frames_per_second())
	if title == _title and status == _status and fps == _fps:
		return
	_title = title
	_status = status
	_fps = fps
	_cpu = roundi((Performance.get_monitor(Performance.TIME_PROCESS) 
		+ Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0)
	queue_redraw()


## The turn signal and headlight buttons light up with the lamps themselves.
func show_lamps(left: bool, right: bool, lights: bool) -> void:
	if left == _left_lit and right == _right_lit and lights == _lights_lit:
		return
	_left_lit = left
	_right_lit = right
	_lights_lit = lights
	queue_redraw()


## True while the button and panel show this gearbox's gear and message.
func shows_gear(box: Transmission) -> bool:
	return box.gear_label() == _gear and box.notice == _notice


func update_gear(box: Transmission) -> void:
	var rpm := roundi(box.rpm / 100.0) * 100
	# With the panel closed the RPM is not on screen, so it causes no redraw.
	var redraw := not shows_gear(box) or (gear_open and rpm != _rpm)
	_gear = box.gear_label()
	_rpm = rpm
	_notice = box.notice
	if redraw:
		queue_redraw()


func _input(event: InputEvent) -> void:
	if blocked or not (event is InputEventScreenTouch):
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
			if action == "gear_menu":
				gear_open = not gear_open
			elif not _disabled(action):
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
	out.turn_left = Rect2(45.0, h - 290.0, 95.0, 95.0)
	out.turn_right = Rect2(240.0, h - 290.0, 95.0, 95.0)
	out.gear_menu = Rect2(w - 155.0, h - 450.0, 110.0, 110.0)
	if gear_open:
		out.gear_up = Rect2(w - 150.0, h - 562.0, 100.0, 100.0)
		out.gear_down = Rect2(w - 268.0, h - 445.0, 100.0, 100.0)
		out.transmission_toggle = Rect2(w - 330.0, h - 506.0, 165.0, 48.0)
	if tow_offered:
		out.tow = Rect2(w * 0.5 - 150.0, 140.0, 300.0, 86.0)
	elif service != "":
		out.service = Rect2(w * 0.5 - 150.0, 140.0, 300.0, 86.0)
	var x := w - 100.0
	for action in ["camera_toggle", "weather_cycle", "time_skip", "switch_vehicle", "quality_cycle", "lights"]:
		out[action] = Rect2(x, 18.0, 82.0, 82.0)
		x -= 96.0
	return out


## The RPM read-out in the open panel, above the AUTO / MANUAL button.
func _readout_rect() -> Rect2:
	return Rect2(size.x - 330.0, size.y - 562.0, 165.0, 52.0)


func _disabled(action: String) -> bool:
	return not manual and (action == "gear_up" or action == "gear_down")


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
	var mode_rect: Rect2 = rects.get("transmission_toggle", Rect2())
	# All atlas quads first, then all text, so each batches together.
	draw_texture_rect_region(_atlas, Rect2(14.0, 14.0, 330.0, 92.0), _tile("panel"))
	if gear_open:
		draw_texture_rect_region(_atlas, _readout_rect(), _tile("panel"))
		draw_texture_rect_region(_atlas, mode_rect, _tile("panel"))
	for action in rects:
		if action == "transmission_toggle" or action == "tow" or action == "service":
			continue
		var pressed := _touches.values().has(action) and not _disabled(action)
		var tint: Color = ACCENT.get(action, Color.WHITE)
		var alpha := 1.0 if pressed else (0.22 if _disabled(action) else 0.72)
		if (action == "turn_left" and _left_lit) or (action == "turn_right" and _right_lit):
			tint = Color(0.25, 1.0, 0.4)
			alpha = 1.0
		elif action == "lights" and _lights_lit:
			tint = Color(0.4, 0.7, 1.0)
			alpha = 1.0
		var rect: Rect2 = rects[action]
		if pressed:
			rect = rect.grow(-5.0)
		draw_texture_rect_region(_atlas, rect, _tile(action), Color(tint, alpha))
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(28.0, 48.0), _title, HORIZONTAL_ALIGNMENT_LEFT, 310.0, 26)
	draw_string(font, Vector2(28.0, 76.0), _status, HORIZONTAL_ALIGNMENT_LEFT, 310.0, 17, Color(0.8, 0.85, 0.9))
	draw_string(font, Vector2(28.0, 98.0), "%d FPS   cpu %d ms" % [_fps, _cpu], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.6, 0.9, 0.6))
	draw_string(font, Vector2(28.0, 98.0), Wallet.text(cash), HORIZONTAL_ALIGNMENT_RIGHT, 302.0, 22,
		Color(1.0, 0.85, 0.35))
	var knob: Rect2 = rects["gear_menu"]
	draw_string(font, knob.position + Vector2(0.0, 74.0), _gear, HORIZONTAL_ALIGNMENT_CENTER, knob.size.x, 54)
	if gear_open:
		var box := _readout_rect()
		draw_string(font, box.position + Vector2(0.0, 27.0), "%d rpm" % _rpm, HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 26)
		var note := _notice if _notice != "" else "GEAR %s" % _gear
		draw_string(font, box.position + Vector2(0.0, 45.0), note, HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 15,
			Color(1.0, 0.45, 0.35) if _notice != "" else Color(0.75, 0.8, 0.85))
		draw_string(font, mode_rect.position + Vector2(0.0, 31.0), "MANUAL" if manual else "AUTO",
			HORIZONTAL_ALIGNMENT_CENTER, mode_rect.size.x, 22, Color(0.55, 0.75, 1.0))
	if tow_offered:
		var tow: Rect2 = rects["tow"]
		draw_rect(tow, Color(0.05, 0.12, 0.24, 0.92))
		draw_rect(tow, Color(0.3, 0.7, 1.0), false, 3.0)
		draw_string(font, tow.position + Vector2(0.0, -14.0), "OUT OF FUEL", HORIZONTAL_ALIGNMENT_CENTER,
			tow.size.x, 30, Color(1.0, 0.45, 0.35))
		draw_string(font, tow.position + Vector2(0.0, 54.0), "TOW TO STATION", HORIZONTAL_ALIGNMENT_CENTER,
			tow.size.x, 30)
	elif service != "":
		var pad: Rect2 = rects["service"]
		draw_rect(pad, Color(0.05, 0.12, 0.24, 0.92))
		draw_rect(pad, Color(0.3, 0.7, 1.0), false, 3.0)
		draw_string(font, pad.position + Vector2(0.0, 53.0), service, HORIZONTAL_ALIGNMENT_CENTER,
			pad.size.x, 24)
	if hint != "":
		draw_string(font, Vector2(18.0, 244.0), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(1.0, 0.8, 0.3))
	var q: Rect2 = rects["quality_cycle"]
	draw_string(font, q.position + Vector2(0.0, q.size.y + 18.0), quality_name, HORIZONTAL_ALIGNMENT_CENTER,
		q.size.x, 14)


func _make_atlas() -> ImageTexture:
	var img := Image.create(TILE * 4, TILE * 5, false, Image.FORMAT_RGBA8)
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
		"turn_left", "turn_right":        # a signal arrow with its tail
			var x := p.x if icon == "turn_right" else -p.x
			return (x > 0.0 and x < 0.55 and ay < (0.55 - x) * 0.8) or (x > -0.5 and x <= 0.0 and ay < 0.17)
		"lights":                         # a headlamp and its beam
			var lamp := p.x > 0.0 and Vector2(p.x, p.y).length() < 0.4
			var beam := p.x > -0.55 and p.x < -0.12 and fposmod(p.y - p.x * 0.25 + 0.06, 0.24) < 0.09 and ay < 0.42
			return lamp or beam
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
