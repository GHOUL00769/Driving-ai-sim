extends SceneTree
## Frame time at the three places measured on the target phone, plus the CPU
## cost of terrain lookups. Software rendering: compare runs, not the phone.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	SaveGame.wipe()
	var game: Node3D = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	for i in 30:
		await process_frame
	Engine.max_fps = 0
	var car: Node3D = game.vehicles[0]
	car.global_position = Vector3(2.5, 0.8, 140.0)
	for view in [["city_day", 10.0, 0], ["city_night", 22.0, 0], ["city_rain_night", 22.0, 2]]:
		for i in view[2]:
			game._on_tap("weather_cycle")
		game.day_night.hour = view[1]
		game.day_night.refresh()
		for i in 90:
			await process_frame
		var t := Time.get_ticks_usec()
		for i in 60:
			await process_frame
		print("BENCH %s %.1f ms/frame" % [view[0], (Time.get_ticks_usec() - t) / 60000.0])
	var start := Time.get_ticks_usec()
	for i in 2000:
		game.world.height_at(2.5 + (i % 7), 140.0)
	print("BENCH terrain lookup %.0f us each" % ((Time.get_ticks_usec() - start) / 2000.0))
	quit()
