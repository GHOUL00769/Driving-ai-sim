extends SceneTree
## Renders each menu screen at the phone's resolution and prints it to the log.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Profile.add_drive("sedan", 1234.0, 120.0, 52.0)
	var menu: Node = load("res://scenes/MainMenu.tscn").instantiate()
	root.add_child(menu)
	await _shot("menu_home", 60)
	menu.open("garage")
	await _shot("menu_garage_car", 45)
	menu.browse(1)
	await _shot("menu_garage_bike", 45)
	print("INFO showroom draw calls=%d triangles=%d" % [
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
	menu.open("statistics")
	await _shot("menu_statistics", 40)
	menu.open("settings")
	await _shot("menu_settings", 40)
	menu.open("about")
	await _shot("menu_about", 40)
	DirAccess.remove_absolute(Profile.STATS_PATH)
	quit()


func _shot(name_: String, frames: int) -> void:
	for i in frames:
		await process_frame
	var img := root.get_texture().get_image()
	img.resize(640, 303, Image.INTERPOLATE_BILINEAR)
	print("SHOT %s %s" % [name_, Marshalls.raw_to_base64(img.save_jpg_to_buffer(0.7))])
