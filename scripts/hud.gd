class_name HUD
extends Control
## Status readout plus on-screen touch controls. Multi-touch is tracked by hand
## so holding GAS and steering at the same time works on phones.

signal tapped(action: String)

const HOLD_ACTIONS := ["throttle", "brake", "steer_left", "steer_right", "handbrake"]
const TAP_ACTIONS := ["camera_toggle", "weather_cycle", "time_skip", "switch_vehicle", "quality_cycle"]
const BUTTON_LABELS := {
	"throttle": "GAS",
	"brake": "BRAKE",
	"steer_left": "LEFT",
	"steer_right": "RIGHT",
	"handbrake": "HAND",
	"camera_toggle": "CAMERA",
	"weather_cycle": "WEATHER",
	"time_skip": "+3 HRS",
	"switch_vehicle": "VEHICLE",
	"quality_cycle": "GFX LOW",
}

var quality_name := "LOW":
	set(value):
		quality_name = value
		queue_redraw()
var _info: Label
var _touches: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_info = Label.new()
	_info.position = Vector2(20.0, 16.0)
	_info.add_theme_font_size_override("font_size", 24)
	_info.add_theme_color_override("font_color", Color.WHITE)
	_info.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.8))
	_info.add_theme_constant_override("shadow_offset_x", 2)
	_info.add_theme_constant_override("shadow_offset_y", 2)
	add_child(_info)
	resized.connect(queue_redraw)
	queue_redraw()


func update_info(kmh: float, vehicle: String, weather_name: String, clock: String, cam: String, place: String) -> void:
	_info.text = "%d FPS  |  " % Engine.get_frames_per_second() + "%s  |  %d km/h  |  %s\n%s  |  %s  |  %s\nKeys: WASD/arrows, Space handbrake, C camera, R weather, T time, V vehicle" % [
		vehicle, roundi(kmh), place, weather_name, clock, cam]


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
	return {
		"steer_left": Rect2(20.0, h - 170.0, 140.0, 140.0),
		"steer_right": Rect2(175.0, h - 170.0, 140.0, 140.0),
		"brake": Rect2(w - 335.0, h - 170.0, 150.0, 150.0),
		"throttle": Rect2(w - 170.0, h - 170.0, 150.0, 150.0),
		"handbrake": Rect2(w - 170.0, h - 330.0, 150.0, 140.0),
		"camera_toggle": Rect2(w - 170.0, 20.0, 150.0, 60.0),
		"weather_cycle": Rect2(w - 170.0, 90.0, 150.0, 60.0),
		"time_skip": Rect2(w - 170.0, 160.0, 150.0, 60.0),
		"switch_vehicle": Rect2(w - 170.0, 230.0, 150.0, 60.0),
		"quality_cycle": Rect2(w - 330.0, 20.0, 150.0, 60.0),
	}


func _action_at(pos: Vector2) -> String:
	var rects := _rects()
	for action in rects:
		if rects[action].has_point(pos):
			return action
	return ""


func _draw() -> void:
	var rects := _rects()
	for action in rects:
		var rect: Rect2 = rects[action]
		var pressed := _touches.values().has(action)
		draw_rect(rect, Color(1.0, 1.0, 1.0, 0.35 if pressed else 0.15), true)
		draw_rect(rect, Color(1.0, 1.0, 1.0, 0.6), false, 2.0)
		draw_string(ThemeDB.fallback_font, rect.position + Vector2(0.0, rect.size.y * 0.55),
			("GFX " + quality_name) if action == "quality_cycle" else BUTTON_LABELS[action], HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 20, Color(1.0, 1.0, 1.0, 0.9))
