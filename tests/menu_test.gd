extends SceneTree
## Presses every menu control with simulated clicks and checks what it does,
## then PLAY, driving statistics, and the way back.

var failures := 0
var menu: Node


func _initialize() -> void:
	_run.call_deferred()


func _check(label: String, ok: bool, detail := "") -> void:
	print("%s [menu] %s %s" % ["PASS" if ok else "FAIL", label, detail])
	if not ok:
		failures += 1


func _frames(count: int) -> void:
	for i in count:
		await process_frame


## A real click at the button's centre, so a covered or off-screen button fails.
func _click(id: String) -> void:
	var b: Button = menu.buttons[id]
	var at := b.get_global_rect().get_center()
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		e.pressed = down
		e.position = at
		e.global_position = at
		root.push_input(e, true)
		await process_frame
	await _frames(25)


func _open_menu() -> void:
	menu = load("res://scenes/MainMenu.tscn").instantiate()
	root.add_child(menu)
	current_scene = menu
	await _frames(40)


func _model_is(type: String) -> bool:
	var found: Array = menu.showroom.turntable.find_children("*", "", true, false)
	for node in found:
		var script: Script = node.get_script()
		if script != null and script.get_global_name() == type and not node.is_queued_for_deletion():
			return true
	return false


func _run() -> void:
	# Headless ignores --resolution; use the phone's screen size (M01s).
	root.size = Vector2i(1520, 720)
	SaveGame.wipe()
	_check("the game starts on the menu",
		ProjectSettings.get_setting("application/run/main_scene") == "res://scenes/MainMenu.tscn")
	await _open_menu()
	_check("home screen shows", menu.screen == "home")
	_check("live 3D car in the showroom", _model_is("CarModel"))
	_layout()

	# Showroom movement.
	var table: Node3D = menu.showroom.turntable
	var yaw := table.rotation.y
	await _frames(150)
	_check("turns by itself when idle", absf(table.rotation.y - yaw) > 0.3, "%.2f rad" % (table.rotation.y - yaw))
	yaw = table.rotation.y
	var pitch: float = menu.showroom.pitch
	await _drag(Vector2(100, 40))
	_check("drag rotates the vehicle", table.rotation.y - yaw > 0.5, "%.2f rad" % (table.rotation.y - yaw))
	_check("drag tilts the camera", menu.showroom.pitch > pitch + 0.1)
	var cam: Vector3 = menu.showroom.camera.position
	await _click("view")
	await _frames(40)
	_check("VIEW moves the camera", menu.showroom.camera.position.distance_to(cam) > 0.5)
	var zoom: float = menu.showroom.zoom
	menu.showroom.pinch(1.3)
	_check("pinch zooms", menu.showroom.zoom < zoom)

	# Every navigation button and its way back.
	for id in ["garage", "statistics", "settings", "about"]:
		await _click(id)
		_check("%s button opens its screen" % id.to_upper(), menu.screen == id and menu.screens[id].visible)
		_layout()
		await _click(id + "_back")
		_check("BACK from %s" % id, menu.screen == "home")

	# Garage.
	await _click("garage")
	_check("garage shows car figures", menu.values.vehicle_name.text == "SEDAN" and menu.values.top_kmh.text == "120 km/h",
		menu.values.top_kmh.text)
	await _click("next")
	_check("next shows the motorcycle model", _model_is("BikeModel") and not _model_is("CarModel"))
	_check("information updates", menu.values.vehicle_name.text == "MOTORCYCLE" and menu.values.top_kmh.text == "120 km/h",
		menu.values.top_kmh.text)
	await _click("previous")
	_check("previous goes back to the car", _model_is("CarModel"))
	await _click("next")
	await _click("garage_view")
	await _click("select")
	_check("SELECT remembers the motorcycle", Profile.selected_vehicle() == 1 and menu.buttons.select.disabled)
	await _click("garage_back")

	# Settings.
	await _click("settings")
	await _click("quality_1")
	_check("quality MEDIUM saved and applied", GraphicsSettings.load_level() == 1
		and is_equal_approx(root.scaling_3d_scale, 0.75) and menu.buttons.quality_1.button_pressed)
	menu.sliders.master.value = 0.5
	menu.sliders.sfx.value = 0.0
	menu.sliders.sensitivity.value = 2.0
	var bus := AudioServer.get_bus_index(Profile.SFX_BUS)
	_check("audio volume changes the master bus", absf(AudioServer.get_bus_volume_db(0) - linear_to_db(0.5)) < 0.1)
	_check("effects volume 0 mutes the effects bus", bus > 0 and AudioServer.is_bus_mute(bus))
	_check("sensitivity reaches the showroom", is_equal_approx(menu.showroom.sensitivity, 2.0))
	await _click("quality_0")
	_check("changing quality keeps the other settings", is_equal_approx(Profile.master_volume(), 0.5)
		and Profile.selected_vehicle() == 1)
	_check("automatic gears by default", menu.buttons.gears_automatic.button_pressed)
	await _click("gears_manual")
	_check("MANUAL gearbox saved", Profile.manual_gears() and menu.buttons.gears_manual.button_pressed
		and not menu.buttons.gears_automatic.button_pressed)
	await _click("gears_automatic")
	_check("AUTOMATIC gearbox saved", not Profile.manual_gears())
	await _click("settings_back")

	# Statistics before driving.
	await _click("statistics")
	_check("nothing invented before driving", _texts().count("Not driven yet") == 2)
	await _click("statistics_back")

	# PLAY, drive, and return.
	var before := 0
	for trip in 3:
		await _click("play")
		await _frames(90)
		var game: Node = current_scene
		_check("PLAY enters the game (trip %d)" % (trip + 1), game != null and game.name == "Main")
		_check("chosen motorcycle is driven", game.active == 1 and game.vehicles[1].visible and not game.vehicles[0].visible)
		var sfx_ok: bool = game.vehicles[1].engine_sound.bus == Profile.SFX_BUS
		_check("engine sound follows the effects volume", sfx_ok)
		Input.action_press("throttle")
		for i in 180:
			await physics_frame
		Input.action_release("throttle")
		game.to_menu()
		await _frames(40)
		menu = current_scene
		_check("back to the menu", menu != null and menu.name == "MainMenu" and menu.screen == "home")
		var nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
		if trip == 1:
			before = nodes
		elif trip == 2:
			_check("no node build-up over repeated trips", absi(nodes - before) <= 3, "%d then %d" % [before, nodes])
	var stats := Profile.stats()
	_check("distance and time recorded", stats.motorcycle.distance > 50.0 and stats.motorcycle.time > 5.0
		and stats.sedan.time == 0.0, "%.0f m in %.0f s" % [stats.motorcycle.distance, stats.motorcycle.time])
	await _click("statistics")
	_check("statistics screen shows the drive", _texts().count("Not driven yet") == 1)

	SaveGame.wipe()
	print("RESULT failures=%d" % failures)
	quit(1 if failures > 0 else 0)


func _texts() -> Array:
	return menu.values.statistics.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)


func _drag(by: Vector2) -> void:
	var from := root.get_visible_rect().size * Vector2(0.55, 0.4)
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.button_mask = MOUSE_BUTTON_MASK_LEFT
	down.pressed = true
	down.position = from
	root.push_input(down, true)
	var move := InputEventMouseMotion.new()
	move.button_mask = MOUSE_BUTTON_MASK_LEFT
	move.position = from + by
	move.relative = by
	root.push_input(move, true)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.position = from + by
	root.push_input(up, true)
	await process_frame


## Visible buttons stay on screen and do not overlap, on the phone's aspect.
func _layout() -> void:
	var screen_rect := root.get_visible_rect().grow(1.0)
	var shown: Array = menu.buttons.values().filter(func(b: Button) -> bool: return b.is_visible_in_tree())
	var bad := ""
	for i in shown.size():
		var r: Rect2 = shown[i].get_global_rect()
		if not screen_rect.encloses(r):
			bad += " off-screen:%s %s in %s" % [shown[i].text, r, screen_rect]
		for j in range(i + 1, shown.size()):
			if r.intersects(shown[j].get_global_rect()):
				bad += " overlap:%s/%s" % [shown[i].text, shown[j].text]
	_check("layout of %s" % menu.screen, bad == "", bad)
