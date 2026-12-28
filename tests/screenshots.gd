extends SceneTree
## Renders the real game at several places and prints small JPEGs to the log.

# name, x, z, look-at x, look-at z
const SPOTS := [
	["city", 2.5, 120.0, 2.5, 0.0],
	["countryside", 800.0, 62.0, 1200.0, -100.0],
	["village", 2050.0, 250.0, 2200.0, 300.0],
	["forest", -1300.0, 250.0, -1800.0, 500.0],
	["mountain", -900.0, -2500.0, -300.0, -2300.0],
	["lake", 1300.0, 2000.0, 1200.0, 2420.0],
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var game: Node3D = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	for i in 30:
		await process_frame
	var car: Node3D = game.vehicles[0]
	for spot in SPOTS:
		var y: float = game.world.height_at(spot[1], spot[2])
		var dir := Vector3(spot[3] - spot[1], 0, spot[4] - spot[2]).normalized()
		car.global_transform = Transform3D(Basis(Vector3.UP, atan2(-dir.x, -dir.z)), Vector3(spot[1], y + 0.8, spot[2]))
		car.linear_velocity = Vector3.ZERO
		car.angular_velocity = Vector3.ZERO
		game.camera.snap()
		for i in 150:
			await process_frame
		var img := root.get_texture().get_image()
		img.resize(480, 270, Image.INTERPOLATE_BILINEAR)
		print("SHOT %s %s" % [spot[0], Marshalls.raw_to_base64(img.save_jpg_to_buffer(0.6))])
		print("INFO %s draw calls=%d triangles=%d" % [spot[0],
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
	# Snow on the motorcycle, to check the weather and vehicle buttons visually.
	game._on_tap("weather_cycle")
	game._on_tap("weather_cycle")
	game._on_tap("switch_vehicle")
	for i in 200:
		await process_frame
	var snow := root.get_texture().get_image()
	snow.resize(480, 270, Image.INTERPOLATE_BILINEAR)
	print("SHOT snow_bike %s" % Marshalls.raw_to_base64(snow.save_jpg_to_buffer(0.6)))
	# First person in the car and on the bike.
	for kind in ["cockpit", "bike_view"]:
		game._on_tap("switch_vehicle")
		if kind == "cockpit":
			game._on_tap("weather_cycle")
			game._on_tap("weather_cycle")
			game._on_tap("camera_toggle")
		for i in 90:
			await process_frame
		var shot := root.get_texture().get_image()
		shot.resize(480, 270, Image.INTERPOLATE_BILINEAR)
		print("SHOT %s %s" % [kind, Marshalls.raw_to_base64(shot.save_jpg_to_buffer(0.6))])
	game._on_tap("camera_toggle")
	for i in 90:
		await process_frame
	var third := root.get_texture().get_image()
	third.resize(480, 270, Image.INTERPOLATE_BILINEAR)
	print("SHOT bike_chase %s" % Marshalls.raw_to_base64(third.save_jpg_to_buffer(0.6)))
	# Night, then measure whether lower 3D resolution really renders faster.
	for i in 4:
		game._on_tap("time_skip")
	for i in 120:
		await process_frame
	var night := root.get_texture().get_image()
	night.resize(480, 270, Image.INTERPOLATE_BILINEAR)
	print("SHOT night %s" % Marshalls.raw_to_base64(night.save_jpg_to_buffer(0.6)))
	Engine.max_fps = 0
	for scale in [1.0, 0.6]:
		root.scaling_3d_scale = scale
		for i in 10:
			await process_frame
		var t := Time.get_ticks_msec()
		for i in 40:
			await process_frame
		print("INFO 3D scale %.1f: %d ms per frame on this server" % [scale, (Time.get_ticks_msec() - t) / 40])
	quit()
