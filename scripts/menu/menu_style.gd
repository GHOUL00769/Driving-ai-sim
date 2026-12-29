class_name MenuStyle
extends RefCounted
## Colours, fonts and widgets shared by the menu screens.

const BLUE := Color(0.12, 0.58, 1.0)
const TEXT := Color(0.93, 0.96, 1.0)
const DIM := Color(0.55, 0.64, 0.78)
const PANEL := Color(0.025, 0.045, 0.085, 0.88)


static func font(spacing := 0, bold := 0.0) -> FontVariation:
	var f := FontVariation.new()
	f.base_font = ThemeDB.fallback_font
	f.spacing_glyph = spacing
	f.variation_embolden = bold
	return f


static func box(fill: Color, border: Color, glow := 0.0, left := 1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.set_border_width_all(1)
	s.border_width_left = left
	s.set_corner_radius_all(6)
	s.content_margin_left = 22.0
	s.content_margin_right = 22.0
	s.content_margin_top = 10.0
	s.content_margin_bottom = 10.0
	if glow > 0.0:
		s.shadow_color = Color(BLUE, 0.35 * glow)
		s.shadow_size = int(14.0 * glow)
	return s


static func label(text: String, size: int, color := TEXT, spacing := 0, bold := 0.0) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font(spacing, bold))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## A button with a blue edge that lights up and dips when pressed.
static func button(text: String, size := 26, primary := false) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", font(4, 0.5))
	b.add_theme_font_size_override("font_size", size)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(state, TEXT)
	b.add_theme_color_override("font_disabled_color", DIM)
	var rest := box(Color(0.08, 0.35, 0.75, 0.92) if primary else PANEL, Color(BLUE, 0.75),
		0.9 if primary else 0.0, 5)
	b.add_theme_stylebox_override("normal", rest)
	b.add_theme_stylebox_override("hover", rest)
	b.add_theme_stylebox_override("disabled", box(PANEL, Color(DIM, 0.3), 0.0, 5))
	b.add_theme_stylebox_override("pressed", box(Color(0.1, 0.45, 0.95, 0.95), BLUE, 1.0, 5))
	b.button_down.connect(func() -> void: _scale(b, 0.96))
	b.button_up.connect(func() -> void: _scale(b, 1.0))
	return b


static func _scale(c: Control, to: float) -> void:
	c.pivot_offset = c.size * 0.5
	c.create_tween().tween_property(c, "scale", Vector2.ONE * to, 0.1)


static func panel() -> PanelContainer:
	var p := PanelContainer.new()
	var s := box(PANEL, Color(BLUE, 0.45), 0.5)
	s.content_margin_left = 26.0
	s.content_margin_right = 26.0
	s.content_margin_top = 18.0
	s.content_margin_bottom = 18.0
	p.add_theme_stylebox_override("panel", s)
	return p


## Thin bar that fills smoothly to a new value.
static func bar() -> ProgressBar:
	var p := ProgressBar.new()
	p.max_value = 1.0
	p.step = 0.001
	p.show_percentage = false
	p.custom_minimum_size = Vector2(0.0, 6.0)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var back := StyleBoxFlat.new()
	back.bg_color = Color(1, 1, 1, 0.1)
	var fill := StyleBoxFlat.new()
	fill.bg_color = BLUE
	p.add_theme_stylebox_override("background", back)
	p.add_theme_stylebox_override("fill", fill)
	return p
