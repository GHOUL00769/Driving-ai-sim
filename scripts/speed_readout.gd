class_name SpeedReadout
extends Control
## Digital speedometer. It follows the real speed with a short, frame-rate
## independent easing so the figures in between are seen, and it is its own
## node so that only this small box is redrawn while the number changes.
## It only reads the speed; the vehicle is never touched.

# Seconds the display trails by. Shorter when slowing, so braking never lags.
const EASE_UP := 0.08
const EASE_DOWN := 0.05

var shown := 0.0              # km/h currently on screen (unrounded)
var _value := 0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = Vector2(14.0, 112.0)     # just under the information panel
	size = Vector2(220.0, 76.0)


## Call every frame with the vehicle's real speed.
func follow(kmh: float, delta: float) -> void:
	var ease_time := EASE_DOWN if kmh < shown else EASE_UP
	shown = lerpf(shown, kmh, 1.0 - exp(-delta / ease_time))
	if absf(shown - kmh) < 0.05 or (kmh < 0.5 and shown < 1.0):
		shown = kmh
	_refresh()


## Jumps straight to a speed, for when the vehicle itself is changed.
func snap(kmh: float) -> void:
	shown = kmh
	_refresh()


func value() -> int:
	return _value


func _refresh() -> void:
	var now := roundi(shown)
	if now != _value:
		_value = now
		queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.04, 0.06, 0.09, 0.62))
	draw_rect(Rect2(0.0, 0.0, 4.0, size.y), Color(0.3, 0.7, 1.0))
	var font := ThemeDB.fallback_font
	# Right-aligned in a fixed field, so "km/h" does not move about.
	draw_string(font, Vector2(14.0, 60.0), str(_value), HORIZONTAL_ALIGNMENT_RIGHT, 124.0, 62)
	draw_string(font, Vector2(148.0, 60.0), "km/h", HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color(0.75, 0.8, 0.85))
