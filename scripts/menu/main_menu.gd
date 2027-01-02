extends Node
## The start screen: live showroom behind home, garage, statistics, settings and
## about screens. PLAY loads the unchanged gameplay scene.

const GAME_SCENE := "res://scenes/Main.tscn"
const SCREENS := ["home", "garage", "statistics", "settings", "about"]

var showroom: Showroom
var screen := "home"
var screens := {}             # name -> root Control
var buttons := {}             # id -> Button, so tests can press the real ones
var values := {}              # id -> Label or other widget showing live data
var sliders := {}

var _ui: Control
var _fade: ColorRect
var _loading: Label
var _garage_index := 0
var _tween: Tween
var _fingers := {}
var _leaving := false
var _preview: EngineSound


func _ready() -> void:
	Engine.max_fps = 60
	Profile.apply_audio()
	showroom = Showroom.new()
	add_child(showroom)
	showroom.sensitivity = Profile.sensitivity()
	_garage_index = Profile.selected_vehicle()
	showroom.show_vehicle(_garage_index)
	_preview = EngineSound.new()
	_preview.base_hz = 45.0
	_preview.enabled = false
	add_child(_preview)

	var layer := CanvasLayer.new()
	add_child(layer)
	_ui = Control.new()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_ui)

	var touch := Control.new()      # everything not covered by a widget drags the showroom
	touch.set_anchors_preset(Control.PRESET_FULL_RECT)
	touch.gui_input.connect(_on_drag)
	_ui.add_child(touch)

	_build_header()
	_build_home()
	_build_garage()
	_build_statistics()
	_build_settings()
	_build_about()
	_apply_graphics()
	_apply_gears()

	_fade = ColorRect.new()
	_fade.color = Color(0.0, 0.01, 0.03, 1.0)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_fade)
	_loading = MenuStyle.label("LOADING THE OPEN ROAD…", 30, MenuStyle.TEXT, 6, 0.4)
	_loading.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_loading.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_loading.visible = false
	_ui.add_child(_loading)
	create_tween().tween_property(_fade, "color:a", 0.0, 0.6)
	open("home")


## Switches screen with a short slide and fade.
func open(name_: String) -> void:
	screen = name_
	if _tween != null:
		_tween.kill()
	_tween = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	for key in screens:
		var c: Control = screens[key]
		c.visible = key == name_
		c.modulate.a = 0.0 if key == name_ else 1.0
		if key == name_:
			c.position = Vector2(-50.0, 0.0) if key == "home" else Vector2(60.0, 0.0)
			_tween.tween_property(c, "modulate:a", 1.0, 0.3)
			_tween.tween_property(c, "position", Vector2.ZERO, 0.35)
	if name_ != "garage":
		# Leaving the garage without choosing goes back to the chosen vehicle.
		_garage_index = Profile.selected_vehicle()
		showroom.show_vehicle(_garage_index)
	showroom.shift = {"home": -0.7, "garage": 1.1, "statistics": 1.9, "settings": 1.9, "about": 1.9}[name_]
	if name_ == "garage":
		_refresh_vehicle()
	elif name_ == "statistics":
		_refresh_statistics()
	_refresh_header()


func play() -> void:
	if _leaving:
		return
	_leaving = true
	var t := create_tween()
	t.tween_property(_fade, "color:a", 1.0, 0.35)
	await t.finished
	_loading.visible = true
	# Two frames so the message is on screen before the world is built.
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().change_scene_to_file(GAME_SCENE)


func browse(step: int) -> void:
	_garage_index = posmod(_garage_index + step, VehicleCatalog.count())
	showroom.show_vehicle(_garage_index)
	_refresh_vehicle()


func choose() -> void:
	Profile.select_vehicle(_garage_index)
	_refresh_vehicle()
	_refresh_header()


func set_quality(level: int) -> void:
	GraphicsSettings.save_level(level)
	_apply_graphics()


func set_gears(manual: bool) -> void:
	Profile.set_manual_gears(manual)
	_apply_gears()


func _apply_gears() -> void:
	buttons.gears_automatic.button_pressed = not Profile.manual_gears()
	buttons.gears_manual.button_pressed = Profile.manual_gears()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and not _leaving:
		if screen == "home":
			get_tree().quit()
		else:
			open("home")


# ---------------------------------------------------------------- screens

func _screen(name_: String) -> Control:
	var c := Control.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.visible = false
	_ui.add_child(c)
	screens[name_] = c
	return c


func _press(id: String, b: Button, action: Callable) -> Button:
	buttons[id] = b
	b.pressed.connect(action)
	return b


## Pins a control to a corner or edge of its screen with a margin.
func _place(c: Control, preset: int, width: float, height: float, margin := 40.0) -> void:
	c.custom_minimum_size = Vector2(width, height)
	c.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_MINSIZE, int(margin))


func _build_header() -> void:
	var title := MenuStyle.label("DRIVING SIM", 40, MenuStyle.TEXT, 8, 0.8)
	title.position = Vector2(40.0, 26.0)
	_ui.add_child(title)
	var line := ColorRect.new()
	line.color = MenuStyle.BLUE
	line.position = Vector2(42.0, 80.0)
	line.size = Vector2(90.0, 3.0)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(line)
	values.header = MenuStyle.label("", 17, MenuStyle.DIM, 3)
	values.header.position = Vector2(42.0, 90.0)
	_ui.add_child(values.header)


func _build_home() -> void:
	var root := _screen("home")
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 12)
	_place(list, Control.PRESET_BOTTOM_LEFT, 290.0, 0.0, 40.0)
	list.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(list)
	var play_button := MenuStyle.button("PLAY", 38, true)
	play_button.custom_minimum_size.y = 92.0
	list.add_child(_press("play", play_button, play))
	# The PLAY button breathes gently.
	var pulse := play_button.create_tween().set_loops()
	pulse.tween_property(play_button, "self_modulate", Color(1.25, 1.25, 1.25), 1.1).set_trans(Tween.TRANS_SINE)
	pulse.tween_property(play_button, "self_modulate", Color.WHITE, 1.1).set_trans(Tween.TRANS_SINE)
	for entry in [["garage", "GARAGE"], ["statistics", "STATISTICS"], ["settings", "SETTINGS"], ["about", "ABOUT"]]:
		var b := MenuStyle.button(entry[1], 24)
		b.custom_minimum_size.y = 62.0
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		list.add_child(_press(entry[0], b, open.bind(entry[0])))
	var view := MenuStyle.button("VIEW", 20)
	_place(view, Control.PRESET_BOTTOM_RIGHT, 170.0, 58.0)
	view.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	view.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(_press("view", view, showroom.next_view))


func _back_button(root: Control, id: String) -> void:
	var b := MenuStyle.button("‹  BACK", 22)
	_place(b, Control.PRESET_BOTTOM_LEFT, 180.0, 64.0)
	b.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(_press(id + "_back", b, open.bind("home")))


## Panel down the right-hand side with a title; returns its content column.
func _side_panel(root: Control, title: String, width: float) -> VBoxContainer:
	var p := MenuStyle.panel()
	p.custom_minimum_size.x = width
	p.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	p.offset_left = -width - 30.0
	p.offset_right = -30.0
	p.offset_top = 30.0
	p.offset_bottom = -30.0
	root.add_child(p)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	p.add_child(column)
	column.add_child(MenuStyle.label(title, 28, MenuStyle.TEXT, 5, 0.6))
	return column


func _build_garage() -> void:
	var root := _screen("garage")
	var column := _side_panel(root, "", 420.0)
	values.vehicle_name = column.get_child(0)
	values.vehicle_type = MenuStyle.label("", 17, MenuStyle.BLUE, 1)
	column.add_child(values.vehicle_type)
	column.add_child(HSeparator.new())
	for metric in VehicleCatalog.METRICS:
		var row := HBoxContainer.new()
		var name_label := MenuStyle.label(metric[1], 17, MenuStyle.DIM)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)
		var value := MenuStyle.label("", 22, MenuStyle.TEXT, 0, 0.6)
		row.add_child(value)
		column.add_child(row)
		var bar := MenuStyle.bar()
		column.add_child(bar)
		values[metric[0]] = value
		values[metric[0] + "_bar"] = bar
	var condition := HBoxContainer.new()
	var condition_name := MenuStyle.label("Condition", 17, MenuStyle.DIM)
	condition_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	condition.add_child(condition_name)
	values.condition = MenuStyle.label("", 22, MenuStyle.TEXT, 0, 0.6)
	condition.add_child(values.condition)
	column.add_child(condition)
	var fuel := HBoxContainer.new()
	var fuel_name := MenuStyle.label("Fuel", 17, MenuStyle.DIM)
	fuel_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fuel.add_child(fuel_name)
	values.fuel = MenuStyle.label("", 22, MenuStyle.TEXT, 0, 0.6)
	fuel.add_child(values.fuel)
	column.add_child(fuel)
	var note := MenuStyle.label("Measured with the game's physics on flat, dry ground.\nBars compare all the vehicles.", 14, MenuStyle.DIM)
	column.add_child(note)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(spacer)
	var select := MenuStyle.button("SELECT", 26, true)
	select.custom_minimum_size.y = 66.0
	column.add_child(_press("select", select, choose))

	var arrows := HBoxContainer.new()
	arrows.add_theme_constant_override("separation", 12)
	root.add_child(arrows)
	for entry in [["previous", "‹", browse.bind(-1)], ["next", "›", browse.bind(1)], ["garage_view", "VIEW", showroom.next_view]]:
		var b := MenuStyle.button(entry[1], 34 if entry[1].length() == 1 else 20)
		b.custom_minimum_size = Vector2(110.0, 72.0)
		arrows.add_child(_press(entry[0], b, entry[2]))
	# Anchored to the bottom centre, to the left of the information panel.
	# Far sides first: an anchor is clamped so it never passes its opposite.
	arrows.set_anchor_and_offset(SIDE_RIGHT, 0.5, 24.0)
	arrows.set_anchor_and_offset(SIDE_BOTTOM, 1.0, -40.0)
	arrows.set_anchor_and_offset(SIDE_LEFT, 0.5, -330.0)
	arrows.set_anchor_and_offset(SIDE_TOP, 1.0, -112.0)
	arrows.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_back_button(root, "garage")


func _build_statistics() -> void:
	var root := _screen("statistics")
	var column := _side_panel(root, "STATISTICS", 540.0)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 6)
	column.add_child(rows)
	values.statistics = rows
	_back_button(root, "statistics")


func _build_settings() -> void:
	var root := _screen("settings")
	var column := _side_panel(root, "SETTINGS", 540.0)
	column.add_theme_constant_override("separation", 14)
	column.add_child(MenuStyle.label("Graphics quality", 18, MenuStyle.DIM))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	column.add_child(row)
	for level in 3:
		var b := MenuStyle.button(GraphicsSettings.NAMES[level], 20)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 58.0
		b.toggle_mode = true
		row.add_child(_press("quality_%d" % level, b, set_quality.bind(level)))
	values.quality_note = MenuStyle.label("", 14, MenuStyle.DIM)
	column.add_child(values.quality_note)
	var gears := HBoxContainer.new()
	gears.add_theme_constant_override("separation", 10)
	column.add_child(gears)
	var gears_label := MenuStyle.label("Gearbox", 18, MenuStyle.DIM)
	gears_label.custom_minimum_size.x = 120.0
	gears.add_child(gears_label)
	for entry in [["automatic", "AUTOMATIC", false], ["manual", "MANUAL", true]]:
		var b := MenuStyle.button(entry[1], 20)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 52.0
		b.toggle_mode = true
		gears.add_child(_press("gears_" + entry[0], b, set_gears.bind(entry[2])))
	_slider(column, "master", "Audio volume (everything)", 0.0, 1.0, Profile.master_volume(), "audio")
	_slider(column, "sfx", "Sound effects (engine, rain, wind)", 0.0, 1.0, Profile.sfx_volume(), "audio")
	_slider(column, "sensitivity", "Showroom camera sensitivity", 0.4, 2.0, Profile.sensitivity(), "menu")
	column.add_child(MenuStyle.label("The game has no music yet, so there is no music slider.", 14, MenuStyle.DIM))
	_back_button(root, "settings")


func _slider(column: VBoxContainer, key: String, title: String, low: float, high: float, value: float, section: String) -> void:
	var row := HBoxContainer.new()
	var name_label := MenuStyle.label(title, 18, MenuStyle.DIM)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	var readout := MenuStyle.label("%d%%" % roundi(value * 100.0), 18)
	row.add_child(readout)
	column.add_child(row)
	var s := HSlider.new()
	s.min_value = low
	s.max_value = high
	s.step = 0.05
	s.value = value
	s.custom_minimum_size.y = 44.0
	s.focus_mode = Control.FOCUS_NONE
	column.add_child(s)
	sliders[key] = s
	s.value_changed.connect(func(v: float) -> void:
		readout.text = "%d%%" % roundi(v * 100.0)
		Profile.set_setting(key, v)
		if section == "audio":
			Profile.apply_audio()
		else:
			showroom.sensitivity = v)
	if section == "audio":
		# A short engine blip lets the player hear the new level.
		s.drag_ended.connect(func(_changed: bool) -> void: _blip())


func _blip() -> void:
	_preview.enabled = true
	_preview.rpm = 0.3
	await get_tree().create_timer(0.6).timeout
	_preview.enabled = false


func _build_about() -> void:
	var root := _screen("about")
	var column := _side_panel(root, "ABOUT", 540.0)
	var version: String = ProjectSettings.get_setting("application/config/version", "")
	values.about = MenuStyle.label("Driving Sim %s\n\nA free-roam driving simulator: city, countryside, villages, forest, lake and mountain roads, with day and night and changing weather.\n\nDrive: GAS, BRAKE (press again when stopped to reverse), arrows and (P) handbrake. The top-right buttons change camera, weather, time, vehicle and graphics. Tap the round gear button for RPM, AUTO / MANUAL and the + and − buttons.\n\nUse your phone's Back button to return to this menu.\n\nBuilt with Godot Engine %s (MIT licence)." % [version, Engine.get_version_info().string], 18)
	values.about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(values.about)
	_back_button(root, "about")


# ---------------------------------------------------------------- live data

func _refresh_header() -> void:
	var chosen: String = VehicleCatalog.info(Profile.selected_vehicle()).name
	values.header.text = "SELECTED VEHICLE:  %s" % chosen.to_upper()


func _refresh_vehicle() -> void:
	var v := VehicleCatalog.info(_garage_index)
	values.vehicle_name.text = v.name.to_upper()
	values.vehicle_type.text = v.type
	values.condition.text = "%d%%" % roundi((1.0 - SaveGame.data().vehicles[v.id].damage) * 100.0)
	var tank := FuelTank.new(FuelTank.MOTORCYCLE if VehicleCatalog.is_bike(v.id) else FuelTank.SEDAN)
	tank.level = SaveGame.data().vehicles[v.id].fuel
	values.fuel.text = "%d%% of %d L" % [ceili(tank.level * 100.0), roundi(tank.config.litres)]
	var t := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	for metric in VehicleCatalog.METRICS:
		values[metric[0]].text = metric[2] % v[metric[0]]
		t.tween_property(values[metric[0] + "_bar"], "value",
			VehicleCatalog.score(_garage_index, metric[0], metric[3]), 0.5)
	var chosen := Profile.selected_vehicle() == _garage_index
	buttons.select.text = "SELECTED" if chosen else "SELECT"
	buttons.select.disabled = chosen


func _refresh_statistics() -> void:
	var rows: VBoxContainer = values.statistics
	for child in rows.get_children():
		rows.remove_child(child)
		child.queue_free()
	var stats := Profile.stats()
	var distance := 0.0
	var time := 0.0
	for id in stats:
		distance += stats[id].distance
		time += stats[id].time
	_stat(rows, "Cash", Wallet.text(Wallet.balance()))
	_stat(rows, "Total earned", Wallet.text(SaveGame.data().player.earned))
	_stat(rows, "Total spent", Wallet.text(SaveGame.data().player.spent))
	_stat(rows, "Total distance driven", _km(distance))
	_stat(rows, "Total driving time", _clock(time))
	_stat(rows, "Average moving speed", "%.0f km/h" % (distance / time * 3.6) if time > 0.0 else "—")
	_stat(rows, "Vehicles available", "%d of %d" % [VehicleCatalog.count(), VehicleCatalog.count()])
	for i in VehicleCatalog.count():
		var v := VehicleCatalog.info(i)
		var s: Dictionary = stats[v.id]
		if i >= 2 and s.time <= 0.0:
			continue    # only the models that have been driven
		rows.add_child(HSeparator.new())
		rows.add_child(MenuStyle.label(v.name.to_upper(), 18, MenuStyle.BLUE, 3, 0.5))
		if s.time <= 0.0:
			rows.add_child(MenuStyle.label("Not driven yet", 17, MenuStyle.DIM))
			continue
		_stat(rows, "Distance", _km(s.distance))
		_stat(rows, "Driving time", _clock(s.time))
		_stat(rows, "Highest speed reached", "%.0f km/h" % s.top)
	rows.add_child(MenuStyle.label("Recorded from this version on; earlier drives were not tracked.", 14, MenuStyle.DIM))


func _stat(rows: VBoxContainer, title: String, value: String) -> void:
	var row := HBoxContainer.new()
	var name_label := MenuStyle.label(title, 18, MenuStyle.DIM)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	row.add_child(MenuStyle.label(value, 20, MenuStyle.TEXT, 0, 0.5))
	rows.add_child(row)


func _km(metres: float) -> String:
	return "%.2f km" % (metres / 1000.0)


func _clock(seconds: float) -> String:
	var s := int(seconds)
	return "%d h %02d min %02d s" % [s / 3600, s / 60 % 60, s % 60]


func _apply_graphics() -> void:
	var level := GraphicsSettings.load_level()
	# The showroom is light to draw, so it stays sharper than the open world.
	get_viewport().scaling_3d_scale = maxf(GraphicsSettings.SCALE[level], 0.75)
	for i in 3:
		buttons["quality_%d" % i].button_pressed = i == level
	values.quality_note.text = [
		"Best frame rate. Recommended for low-end phones.",
		"Sharper picture and more scenery.",
		"Full resolution and shadows. Heavy on low-end phones."][level]


# ---------------------------------------------------------------- touch

func _on_drag(event: InputEvent) -> void:
	# One finger (seen as the mouse) rotates and tilts.
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT and _fingers.size() < 2:
		showroom.drag(event.relative)


func _input(event: InputEvent) -> void:
	# Two fingers zoom.
	if event is InputEventScreenTouch:
		if event.pressed:
			_fingers[event.index] = event.position
		else:
			_fingers.erase(event.index)
	elif event is InputEventScreenDrag and _fingers.has(event.index):
		var before := _span()
		_fingers[event.index] = event.position
		if _fingers.size() == 2 and before > 10.0:
			showroom.pinch(_span() / before)


func _span() -> float:
	var p := _fingers.values()
	return p[0].distance_to(p[1]) if p.size() >= 2 else 0.0
