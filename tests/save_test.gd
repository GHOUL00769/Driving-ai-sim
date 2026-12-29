extends SceneTree
## Save system checks. Run three times by the build:
##   (no argument)  file safety: versions, damage, backup, old saves
##   -- write       drive in the real game and leave, then the process exits
##   -- verify      a new process opens the game and compares what it restores

const EXPECTED := "user://save_test_expected.json"

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(label: String, ok: bool, detail := "") -> void:
	print("%s [save] %s %s" % ["PASS" if ok else "FAIL", label, detail])
	if not ok:
		failures += 1


func _run() -> void:
	root.size = Vector2i(1520, 720)
	var args := OS.get_cmdline_user_args()
	if args.has("write"):
		await _write_session()
	elif args.has("verify"):
		await _verify_session()
	else:
		_files()
		await _game_triggers()
		SaveGame.wipe()
	print("RESULT failures=%d" % failures)
	quit(1 if failures > 0 else 0)


func _corrupt(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _cash() -> int:
	return SaveGame.data().player.cash


## Writes a save with `cash`, then forgets it as closing the app would.
func _save_cash(cash: int) -> void:
	SaveGame.data().player.cash = cash
	SaveGame.commit()


func _reload() -> void:
	SaveGame.unload()
	SaveGame.data()


func _files() -> void:
	SaveGame.wipe()
	var d := SaveGame.data()
	_check("first launch starts with defaults", SaveGame.last_load == "new" and d.player.cash == 0
		and d.vehicles.sedan.fuel == 1.0 and d.vehicles.motorcycle.owned)
	d.player.cash = 750
	d.player.xp = 40
	d.vehicles.sedan.damage = 0.25
	d.vehicles.motorcycle.mods = ["test"]
	d.player.missions = {"m1": {"progress": 3}}
	_check("saving succeeds", SaveGame.commit() and FileAccess.file_exists(SaveGame.PATH)
		and not FileAccess.file_exists(SaveGame.TEMP))
	_reload()
	d = SaveGame.data()
	_check("every field comes back with its type", SaveGame.last_load == "primary" and d.player.cash == 750
		and typeof(d.player.cash) == TYPE_INT and d.player.xp == 40 and d.vehicles.sedan.damage == 0.25
		and d.vehicles.motorcycle.mods == ["test"] and d.player.missions.m1.progress == 3)

	# Each commit keeps the one before as a backup.
	_save_cash(100)
	_save_cash(200)
	_corrupt(SaveGame.PATH, "garbage")
	_reload()
	_check("damaged save falls back to the backup", SaveGame.last_load == "backup" and _cash() == 100, str(_cash()))
	_reload()
	_check("and repairs the main file", SaveGame.last_load == "primary" and _cash() == 100)

	_save_cash(300)
	var text := FileAccess.get_file_as_string(SaveGame.PATH)
	_corrupt(SaveGame.PATH, text.left(text.length() / 2))
	_reload()
	_check("half-written save is rejected", SaveGame.last_load == "backup" and _cash() == 100)

	_save_cash(400)
	text = FileAccess.get_file_as_string(SaveGame.PATH)
	_corrupt(SaveGame.PATH, text.replace("\"cash\":400", "\"cash\":999"))
	_reload()
	_check("edited save fails its checksum", SaveGame.last_load == "backup" and _cash() == 100, str(_cash()))

	# Stopped between writing the temporary file and renaming it.
	_save_cash(500)
	DirAccess.copy_absolute(SaveGame.PATH, SaveGame.TEMP)
	_corrupt(SaveGame.PATH, "")
	_reload()
	_check("a finished temporary file is recovered", SaveGame.last_load == "temporary" and _cash() == 500)
	_corrupt(SaveGame.TEMP, "half a wri")
	_reload()
	_check("an unfinished temporary file is ignored", SaveGame.last_load == "primary" and _cash() == 500)

	_corrupt(SaveGame.PATH, "bad")
	_corrupt(SaveGame.BACKUP, "bad")
	_reload()
	_check("with both damaged, starts fresh but keeps the damaged file",
		SaveGame.last_load == "new" and _cash() == 0 and FileAccess.file_exists(SaveGame.CORRUPT))

	# A save from before new fields existed, or from a later version.
	SaveGame.wipe()
	var body := JSON.stringify({"version": 7, "player": {"cash": 1234, "gems": 5}, "future": {"a": 1},
		"vehicles": {"sedan": {"distance": 5000.0, "fuel": 9.0}}, "settings": {"graphics": "high"}})
	_corrupt(SaveGame.PATH, body.sha256_text() + "\n" + body)
	d = SaveGame.data()
	_check("older or newer layouts keep progress", d.player.cash == 1234 and d.player.level == 1
		and d.vehicles.sedan.distance == 5000.0 and d.vehicles.motorcycle.fuel == 1.0)
	_check("unknown fields are kept", d.player.gems == 5 and d.future.a == 1 and d.version == 7)
	_check("impossible values are corrected", d.vehicles.sedan.fuel == 1.0 and d.settings.graphics == 0)

	# What the previous game versions wrote.
	SaveGame.wipe()
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "level", 1)
	cfg.set_value("audio", "master", 0.4)
	cfg.set_value("audio", "sfx", 0.6)
	cfg.set_value("menu", "sensitivity", 1.5)
	cfg.set_value("menu", "vehicle", 1)
	cfg.save(SaveGame.OLD_SETTINGS)
	var stats := ConfigFile.new()
	stats.set_value("sedan", "distance", 2500.0)
	stats.set_value("sedan", "time", 300.0)
	stats.set_value("motorcycle", "top", 118.0)
	stats.save(SaveGame.OLD_STATS)
	d = SaveGame.data()
	_check("settings and statistics from version 0.8 are imported", SaveGame.last_load == "migrated"
		and d.settings.graphics == 1 and is_equal_approx(d.settings.master, 0.4)
		and is_equal_approx(d.settings.sensitivity, 1.5) and d.selected_vehicle == "motorcycle"
		and d.vehicles.sedan.distance == 2500.0 and d.vehicles.motorcycle.top == 118.0)
	_reload()
	_check("import happens once", SaveGame.last_load == "primary" and SaveGame.data().vehicles.sedan.distance == 2500.0)


func _frames(count: int) -> void:
	for i in count:
		await physics_frame


func _start_game() -> Node3D:
	var game: Node3D = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	await _frames(60)
	return game


func _drive(seconds: float, steer := "") -> void:
	Input.action_press("throttle")
	if steer != "":
		Input.action_press(steer)
	await _frames(int(seconds * 60.0))
	Input.action_release("throttle")
	if steer != "":
		Input.action_release(steer)


func _on_disk() -> Dictionary:
	_reload()
	return SaveGame.data()


func _game_triggers() -> void:
	SaveGame.wipe()
	var game := await _start_game()
	await _drive(4.0)

	# Periodic autosave, with nothing else asking for a save.
	_check("nothing saved yet after a few seconds", not FileAccess.file_exists(SaveGame.PATH))
	game._save_wait = 0.05
	await _frames(10)
	var d := _on_disk()
	_check("periodic autosave", d.world.has_position and d.vehicles.sedan.distance > 3.0, "%.0f m" % d.vehicles.sedan.distance)

	for event in [["app paused", Node.NOTIFICATION_APPLICATION_PAUSED], ["app loses focus", Node.NOTIFICATION_APPLICATION_FOCUS_OUT]]:
		await _drive(1.5)
		game.notification(event[1])
		var at: Vector3 = game.vehicles[game.active].global_position
		var p: Array = _on_disk().world.position
		_check("saved when the %s" % event[0], at.distance_to(Vector3(p[0], p[1], p[2])) < 0.5)

	game._on_tap("switch_vehicle")
	await _frames(5)
	d = _on_disk()
	_check("saved on switching vehicle", d.selected_vehicle == "motorcycle" and d.world.vehicle == "motorcycle")

	await _drive(2.0)
	var left_at: Vector3 = game.vehicles[game.active].global_position
	game.to_menu()
	await _frames(20)
	var p: Array = _on_disk().world.position
	_check("saved on returning to the menu", current_scene.name == "MainMenu"
		and left_at.distance_to(Vector3(p[0], p[1], p[2])) < 0.5)
	current_scene.free()

	# A vehicle saved upside down comes back on its wheels.
	d = SaveGame.data()
	d.selected_vehicle = "sedan"
	d.world.vehicle = "sedan"
	var flipped := Quaternion(Vector3(0, 0, 1), PI)
	d.world.rotation = [flipped.x, flipped.y, flipped.z, flipped.w]
	SaveGame.commit()
	game = await _start_game()
	_check("a flipped car is restored upright", game.vehicles[0].global_basis.y.y > 0.9)
	game.free()

	# A position under the ground or off the map is brought back.
	d = SaveGame.data()
	d.world.position = [999999.0, -500.0, 0.0]
	SaveGame.commit()
	game = await _start_game()
	var at: Vector3 = game.vehicles[0].global_position
	_check("an impossible position is corrected", absf(at.x) < WorldData.HALF and at.y > game.world.height_at(at.x, at.z) - 1.0,
		str(at))
	game.free()

	# Saved on a slope (the spot where an Android run rolled 18 m after loading).
	SaveGame.wipe()
	d = SaveGame.data()
	d.world.has_position = true
	d.world.position = [13.3, 7.9, -893.9]
	SaveGame.commit()
	game = await _start_game()
	var car: Node3D = game.vehicles[0]
	var parked := car.global_position
	await _frames(900)
	var rolled := Vector2(car.global_position.x - parked.x, car.global_position.z - parked.z).length()
	_check("a restored car does not roll away on a slope", rolled < 0.15, "%.2f m in 15 s" % rolled)
	parked = car.global_position
	await _drive(3.0)
	_check("and drives off as soon as GAS is pressed", car.global_position.distance_to(parked) > 2.0,
		"%.1f m" % car.global_position.distance_to(parked))
	# Switching away from a held car and back must not leave it locked.
	car.hold_still = true
	await _frames(120)
	game._on_tap("switch_vehicle")
	await _frames(30)
	game._on_tap("switch_vehicle")
	await _frames(60)
	# Path length, not straight-line distance: on a slope the car may first
	# roll back before the engine carries it up.
	var path := 0.0
	var top := 0.0
	var last := car.global_position
	Input.action_press("throttle")
	for i in 240:
		await physics_frame
		path += car.global_position.distance_to(last)
		last = car.global_position
		top = maxf(top, car.get_speed_kmh())
	Input.action_release("throttle")
	_check("a held car is released by switching vehicles", not car.freeze and not car.hold_still and path > 2.0,
		"frozen=%s path %.1f m, top %.0f km/h, upright %.2f" % [car.freeze, path, top, car.global_basis.y.y])
	game.free()


func _write_session() -> void:
	SaveGame.wipe()
	var game := await _start_game()
	await _drive(5.0)
	# A short turn only, so the car ends on open road with a new heading.
	await _drive(0.6, "steer_left")
	game._on_tap("camera_toggle")
	game._on_tap("weather_cycle")
	game._on_tap("weather_cycle")
	game._on_tap("quality_cycle")
	game.day_night.hour = 17.5
	game.day_night.hours_per_second = 0.0
	await _frames(240)      # come to rest
	var v: Node3D = game.vehicles[0]
	var at := v.global_position
	var forward := -v.global_basis.z
	game.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_corrupt(EXPECTED, JSON.stringify({"x": at.x, "y": at.y, "z": at.z, "fx": forward.x, "fz": forward.z,
		"weather": game.weather.kind, "distance": SaveGame.data().vehicles.sedan.distance}))
	_check("drove away from the start", at.distance_to(Vector3(2.5, 0.9, 100.0)) > 15.0, str(at))


func _verify_session() -> void:
	var want: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(EXPECTED))
	var game := await _start_game()
	_check("loaded the saved file", SaveGame.last_load == "primary", SaveGame.last_load)
	var v: Node3D = game.vehicles[game.active]
	var moved := v.global_position.distance_to(Vector3(want.x, want.y, want.z))
	_check("same vehicle and position after reopening", game.active == 0 and moved < 0.6, "%.2f m off" % moved)
	var forward := -v.global_basis.z
	_check("same heading", Vector2(forward.x, forward.z).angle_to(Vector2(want.fx, want.fz)) < 0.05)
	_check("same camera view, weather and time", game.camera.first_person and game.weather.kind == int(want.weather)
		and absf(game.day_night.hour - 17.5) < 0.5, "%d %.1f" % [game.weather.kind, game.day_night.hour])
	_check("same graphics setting and distance", game.quality == 1
		and is_equal_approx(SaveGame.data().vehicles.sedan.distance, want.distance) and want.distance > 15.0,
		"%.0f m" % want.distance)
	var from := v.global_position
	await _drive(2.5)
	_check("drives normally after loading", v.global_position.distance_to(from) > 1.5,
		"moved %.1f m from %s" % [v.global_position.distance_to(from), from])
	SaveGame.wipe()
	DirAccess.remove_absolute(EXPECTED)
