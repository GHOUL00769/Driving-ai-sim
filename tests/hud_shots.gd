extends SceneTree
## Renders the HUD at the phone's shape, for looking at.


func _initialize() -> void:
	_run.call_deferred()


func _shot(name_: String) -> void:
	for i in 30:
		await process_frame
	var img := root.get_texture().get_image()
	img.resize(960, 455, Image.INTERPOLATE_BILINEAR)
	print("SHOT %s %s" % [name_, Marshalls.raw_to_base64(img.save_jpg_to_buffer(0.7))])


func _run() -> void:
	SaveGame.wipe()
	var game: Node3D = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	await _shot("hud_closed")
	game.hud.gear_open = true
	game.hud.queue_redraw()
	await _shot("hud_open_auto")
	game._on_tap("transmission_toggle")
	Input.action_press("throttle")
	for i in 60:
		await process_frame
	await _shot("hud_open_manual")
	Input.action_release("throttle")
	SaveGame.wipe()
	quit()
