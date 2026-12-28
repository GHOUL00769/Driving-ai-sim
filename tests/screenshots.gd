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
	for i in 3:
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
	# Times of day and weather, in the car. Weather is currently Sunny.
	game._on_tap("switch_vehicle")
	for view in [["sunset", 17.6, 0, 800.0, 62.0, 1200.0, -100.0], ["night_city", 22.0, 0, 2.5, 140.0, 2.5, 0.0],
			["rain_night_city", 22.0, 2, 2.5, 140.0, 2.5, 0.0], ["snow_mountain", 14.0, 1, -900.0, -2500.0, -300.0, -2300.0],
			["misty_forest", 6.5, 1, -1300.0, 250.0, -1800.0, 500.0], ["night_road", 22.0, 1, 800.0, 62.0, 1200.0, -100.0]]:
		for i in view[2]:
			game._on_tap("weather_cycle")
		game.day_night.hour = view[1]
		game.day_night.refresh()
		var y: float = game.world.height_at(view[3], view[4])
		var dir := Vector3(view[5] - view[3], 0, view[6] - view[4]).normalized()
		var target: Node3D = game.vehicles[game.active]
		target.global_transform = Transform3D(Basis(Vector3.UP, atan2(-dir.x, -dir.z)), Vector3(view[3], y + 0.8, view[4]))
		target.linear_velocity = Vector3.ZERO
		game.camera.snap()
		for i in 200:
			await process_frame
		var img := root.get_texture().get_image()
		img.resize(480, 270, Image.INTERPOLATE_BILINEAR)
		print("SHOT %s %s" % [view[0], Marshalls.raw_to_base64(img.save_jpg_to_buffer(0.6))])
		print("INFO %s draw calls=%d" % [view[0], RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
	game.day_night.hour = 22.0
	game.day_night.refresh()
	var night_car: Node3D = game.vehicles[0]
	night_car.global_transform = Transform3D(Basis(), Vector3(2.5, 0.8, 140.0))
	night_car.linear_velocity = Vector3.ZERO
	for i in 120:
		await process_frame
	var chunk: Node3D = game.world.chunks[Vector2i(0, 0)]
	var glow: Node = chunk.get_node_or_null("glow")
	print("INFO glow node=%s visible=%s strength=%s beam=%s headlights_on=%s night=%s" % [glow, glow.visible if glow else false,
		game.world.glow_material.get_shader_parameter("strength"), night_car._beam.visible, night_car._lights_on, game.day_night.is_night])
	var top := Camera3D.new()
	game.add_child(top)
	top.position = Vector3(2.5, 45.0, 140.0)
	top.rotation_degrees = Vector3(-65.0, 0, 0)
	top.current = true
	for i in 30:
		await process_frame
	var above := root.get_texture().get_image()
	above.resize(480, 270, Image.INTERPOLATE_BILINEAR)
	print("SHOT top_night %s" % Marshalls.raw_to_base64(above.save_jpg_to_buffer(0.7)))
	quit()
