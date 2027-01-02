extends SceneTree
## Every processed model from the driver's eye and from outside, on sheets of
## eight, printed to the log.

const W := 320
const H := 180
const PER_SHEET := 8


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	SaveGame.wipe()
	for a in ["throttle", "brake", "steer_left", "steer_right", "handbrake"]:
		InputMap.add_action(a)
	_stage()
	var camera := Camera3D.new()
	camera.near = 0.08
	root.add_child(camera)
	camera.current = true
	var sheet: Image
	var row := 0
	var page := 0
	for i in range(2, VehicleCatalog.count()):
		var id: String = VehicleCatalog.info(i).id
		var v: Node3D
		if VehicleCatalog.is_bike(id):
			var bike := Motorcycle.new()
			bike.pack = PackModel.new(id)
			bike.position.y = 0.05
			v = bike
		else:
			var car := Car.new()
			car.pack = PackModel.new(id)
			car.position.y = 0.9
			v = car
		root.add_child(v)
		for f in 45:
			await physics_frame
		if sheet == null:
			sheet = Image.create(W * 2, H * PER_SHEET, false, Image.FORMAT_RGB8)
		v.set_first_person(true)
		# A driving moment, with lamps lit, to show the panel at work.
		v.cluster.show_state(v.gearbox.config.top_kmh * 0.5, 0.6, "D" if v.gearbox.gear_count() == 1 else "3",
			{"low": false, "lights": true, "left": true, "right": false, "handbrake": false, "damage": false})
		camera.fov = 72.0
		camera.global_transform = v.fp_marker.global_transform
		await _capture(sheet, Vector2i(0, row * H))
		v.set_first_person(false)
		camera.fov = 50.0
		var size: Vector3 = v.pack.box.size
		var far := maxf(size.z, size.y * 1.5) * 1.15 + 1.5
		camera.global_position = v.global_position + Vector3(-0.8, 0.35, -0.55).normalized() * far + Vector3.UP * 0.6
		camera.look_at(v.global_position + Vector3.UP * (0.6 if v is Motorcycle else 0.0))
		await _capture(sheet, Vector2i(W, row * H))
		print("SHEETROW %d %d %s" % [page, row, id])
		v.free()
		row += 1
		if row == PER_SHEET or i == VehicleCatalog.count() - 1:
			print("SHOT fleet_%d %s" % [page, Marshalls.raw_to_base64(sheet.save_jpg_to_buffer(0.65))])
			sheet = null
			row = 0
			page += 1
	quit()


func _capture(sheet: Image, at: Vector2i) -> void:
	for f in 2:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	img.resize(W, H, Image.INTERPOLATE_BILINEAR)
	sheet.blit_rect(img, Rect2i(0, 0, W, H), at)


## A flat road with markings under a plain sky.
func _stage() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.55, 0.70, 0.88)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.65, 0.68, 0.75)
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.9, 2.4, 0.0)
	root.add_child(sun)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(400.0, 2.0, 400.0)
	cs.shape = shape
	body.add_child(cs)
	body.position.y = -1.0
	root.add_child(body)
	var k := MeshKit.new()
	k.box(Vector3(0.0, -0.05, 0.0), Vector3(400.0, 0.1, 400.0), Color(0.24, 0.25, 0.26))
	for n in 40:
		for x in [-2.5, 2.5]:
			k.box(Vector3(x, 0.005, 20.0 - n * 5.0), Vector3(0.15, 0.01, 2.5), Color(0.85, 0.85, 0.8))
	var road := Node3D.new()
	root.add_child(road)
	k.add_to(road, MeshKit.material(0.9))
