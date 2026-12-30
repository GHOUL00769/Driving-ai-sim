extends SceneTree
## Pictures of a station by day and night, and of the garage window.

var game: Node3D


func _initialize() -> void:
	_run.call_deferred()


func _shot(name_: String) -> void:
	for i in 40:
		await process_frame
	var img := root.get_texture().get_image()
	img.resize(960, 455, Image.INTERPOLATE_BILINEAR)
	print("SHOT %s %s" % [name_, Marshalls.raw_to_base64(img.save_jpg_to_buffer(0.7))])
	print("INFO %s draw calls=%d" % [name_,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])


func _put(u: float, d: float, heading: Vector2) -> void:
	var data: WorldData = game.world.data
	var p := data.from_station(0, u, d)
	var at := Vector3(p.x, data.height_at(p.x, p.y) + 0.8, p.y)
	var dir := data.station_x[0] * heading.x + data.station_z[0] * heading.y
	var car: Node3D = game.vehicles[0]
	game.world.update(at)
	car.global_transform = Transform3D(Basis(Vector3.UP, atan2(-dir.x, -dir.y)), at)
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	car.hold_still = true
	game.camera.snap()


func _run() -> void:
	SaveGame.wipe()
	game = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	for i in 30:
		await process_frame
	_put(-38.0, -2.0, Vector2(1, 0.15))
	await _shot("station_road")
	_put(2.0, -3.0, Vector2(-0.45, 1))
	await _shot("station_front")
	_put(-9.0, 7.0, Vector2(1, 0))
	await _shot("station_pump")
	_put(7.7, 17.0, Vector2(0, 1))
	game.vehicles[0].damage.amount = 0.35
	await _shot("station_bay")
	game._on_tap("service")
	await _shot("garage_window")
	game.service.cancel()
	game.day_night.hour = 22.0
	game.day_night.refresh()
	_put(2.0, -3.0, Vector2(-0.45, 1))
	await _shot("station_night")
	SaveGame.wipe()
	quit()
