extends SceneTree
## Drives every processed model in the catalogue with the game's own physics:
## stands on its wheels, accelerates, brakes, turns, spins and steers its parts,
## and has a working cockpit view. Then picks one car and one motorcycle in the
## save and plays them in the real game scene.

const ACTIONS := ["throttle", "brake", "steer_left", "steer_right", "handbrake"]

var failures := 0
var _floor: StaticBody3D


func _initialize() -> void:
	_run.call_deferred()


func _check(label: String, ok: bool, detail := "") -> void:
	if not ok:
		failures += 1
		print("FAIL [fleet] %s %s" % [label, detail])


func _run() -> void:
	SaveGame.wipe()
	for a in ACTIONS:
		InputMap.add_action(a)
	_add_floor()
	_check("fifty vehicles in the catalogue", VehicleCatalog.count() == 2 + ModelData.MODELS.size() - VehicleCatalog.NOT_SOLD.size(),
		str(VehicleCatalog.count()))
	for i in range(2, VehicleCatalog.count()):
		var before := failures
		await _vehicle(i)
		var holder := VehicleCatalog.build_model(i)
		_check("%s shows in the showroom" % VehicleCatalog.info(i).id, holder.has_meta("size"))
		holder.free()
		if failures == before:
			print("PASS [fleet] %s" % VehicleCatalog.info(i).id)
	_textures("pickup_blue")
	_textures("sedan_classic")
	_floor.free()
	for a in ACTIONS:
		InputMap.erase_action(a)
	await _in_game("taxi")
	await _in_game("scooter")
	SaveGame.wipe()
	print("RESULT failures=%d" % failures)
	quit(1 if failures > 0 else 0)


func _add_floor() -> void:
	_floor = StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(8000.0, 2.0, 8000.0)
	cs.shape = shape
	_floor.add_child(cs)
	_floor.position.y = -1.0
	root.add_child(_floor)


func _spawn(id: String) -> Node3D:
	_release()
	var v: Node3D
	if VehicleCatalog.is_bike(id):
		var bike := Motorcycle.new()
		bike.pack = PackModel.new(id)
		bike.position = Vector3(0.0, 0.05, 1500.0)
		v = bike
	else:
		var car := Car.new()
		car.pack = PackModel.new(id)
		car.position = Vector3(0.0, 0.9, 1500.0)
		v = car
	root.add_child(v)
	v.set_controlled(true)
	await _frames(90)
	return v


func _frames(count: int) -> void:
	for i in count:
		await physics_frame


func _release() -> void:
	for a in ACTIONS:
		Input.action_release(a)


func _reach(v: Node3D, kmh: float) -> float:
	Input.action_press("throttle")
	for i in 1800:
		await physics_frame
		if v.get_speed_kmh() >= kmh:
			return (i + 1) / float(Engine.physics_ticks_per_second)
	return -1.0


func _vehicle(index: int) -> void:
	var id: String = VehicleCatalog.info(index).id
	var v := await _spawn(id)
	var pack: PackModel = v.pack
	var bike := v is Motorcycle
	_check("%s has wheels" % id, pack.wheels.size() >= (2 if bike else 3), str(pack.wheels.size()))
	_check("%s stands upright" % id, v.global_basis.y.y > 0.97, "%.2f" % v.global_basis.y.y)
	var floor_y := v.global_position.y + (0.0 if bike else Car.GROUND)
	_check("%s rests on the road" % id, absf(floor_y) < 0.2, "%.2f m" % floor_y)
	if not bike:
		var touching := 0
		for child in v.get_children():
			if child is VehicleWheel3D and child.is_in_contact():
				touching += 1
		_check("%s: four wheels on the ground" % id, touching == 4, str(touching))

	# Acceleration, spinning wheels, braking.
	var poses := pack.wheels.map(func(w: Dictionary) -> Basis: return w.node.global_basis)
	var accel := await _reach(v, 40.0)
	_check("%s reaches 40 km/h" % id, accel > 0.0)
	var still := 0
	for i in pack.wheels.size():
		if pack.wheels[i].node.global_basis.is_equal_approx(poses[i]):
			still += 1
	_check("%s: wheels turn" % id, still == 0, "%d still" % still)
	Input.action_release("throttle")
	var from := v.global_position
	Input.action_press("brake")
	for i in 900:
		await physics_frame
		if v.get_speed_kmh() < 1.0:
			break
	var brake := Vector2(v.global_position.x - from.x, v.global_position.z - from.z).length()
	v.free()

	# Top speed: hold GAS until it stops rising.
	v = await _spawn(id)
	Input.action_press("throttle")
	var top := 0.0
	var flat := 0
	for i in 2400:
		await physics_frame
		var now: float = v.get_speed_kmh()
		flat = flat + 1 if now < top + 0.01 else 0
		top = maxf(top, now)
		if flat > 180:
			break
	v.free()

	# Turning circle at 25 km/h with full lock.
	v = await _spawn(id)
	pack = v.pack
	await _reach(v, 25.0)
	var wheel_rest := _steering_pose(pack)
	Input.action_press("steer_left")
	var turned := 0.0
	var distance := 0.0
	var last_yaw := v.global_rotation.y
	var last := v.global_position
	for i in 600:
		if v.get_speed_kmh() < 25.0:
			Input.action_press("throttle")
		else:
			Input.action_release("throttle")
		await physics_frame
		if i > 180:
			turned += absf(wrapf(v.global_rotation.y - last_yaw, -PI, PI))
			distance += Vector2(v.global_position.x - last.x, v.global_position.z - last.z).length()
		last_yaw = v.global_rotation.y
		last = v.global_position
		_check_once(i == 300, "%s stays upright in a turn" % id, v.global_basis.y.y > 0.85)
	var circle := 2.0 * distance / maxf(turned, 0.001)
	_check("%s turns left" % id, turned > 0.5, "%.2f rad" % turned)

	# Cockpit view and steering wheel or handlebar.
	v.set_first_person(true)
	await _frames(2)
	var eye := pack.eye
	_check("%s: the eye is inside the vehicle's outline" % id,
		pack.box.grow(0.5).has_point(eye), "%s in %s" % [eye, pack.box])
	_check("%s has a speed needle, fuel needle and gear display" % id,
		_has(pack, "Needle_Speed") and _has(pack, "Needle_Fuel") and _has(pack, "Gear_Display"))
	_check("%s has a steering wheel or handlebar" % id,
		pack.handlebar != null or not pack._steering.is_empty())
	await _frames(20)
	_check("%s: steering wheel or handlebar moves" % id,
		not _steering_pose(pack).is_equal_approx(wheel_rest))
	v.set_first_person(false)
	v.free()
	_release()

	var figures := [snappedf(top, 0.01), snappedf(accel, 0.01), snappedf(brake, 0.01), snappedf(circle, 0.01)]
	print("METRIC \"%s\": [%.2f, %.2f, %.2f, %.2f]," % [id, figures[0], figures[1], figures[2], figures[3]])
	_check("%s has measured garage figures" % id, FleetFigures.FIGURES.has(id))
	if FleetFigures.FIGURES.has(id):
		var shown: Array = FleetFigures.FIGURES[id]
		for k in 4:
			_check("%s: garage figure %d matches" % [id, k],
				absf(figures[k] - shown[k]) <= 0.05 * maxf(absf(shown[k]), 0.1), "%.2f, shown %.2f" % [figures[k], shown[k]])


func _check_once(when: bool, label: String, ok: bool) -> void:
	if when:
		_check(label, ok)


func _has(node: Node, part: String) -> bool:
	return not node.find_children("*%s*" % part, "", true, false).is_empty()


## The orientation of the handlebar or of the cockpit's steering wheel.
func _steering_pose(pack: PackModel) -> Basis:
	if pack.handlebar != null:
		return pack.handlebar.basis
	if pack._steering.is_empty() and pack.info.fp:
		pack.set_first_person(true)
		pack.set_first_person(false)
		return _steering_pose(pack) if not pack._steering.is_empty() else Basis.IDENTITY
	return pack._steering[0][0].basis if not pack._steering.is_empty() else Basis.IDENTITY


## The shared textures reached the materials, with mipmaps.
func _textures(id: String) -> void:
	var model := PackModel.new(id)
	var found := 0
	var flat := 0
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var material := mi.mesh.surface_get_material(s) as BaseMaterial3D
			if material != null and material.albedo_texture != null:
				found += 1
				var image: Image = material.albedo_texture.get_image()
				if image != null and not image.has_mipmaps():
					flat += 1
	_check("%s is textured" % id, found > 0 and flat == 0, "%d textured, %d without mipmaps" % [found, flat])
	model.free()


## Chosen in the garage, driven in the real game, saved, and reopened.
func _in_game(id: String) -> void:
	SaveGame.wipe()
	Profile.select_vehicle(VehicleCatalog.ids().find(id))
	var game: Node3D = await _open()
	_check("%s: the game starts in it" % id, game.vehicle_ids[game.active] == id and game.vehicles.size() == 3
		and game.vehicles[game.active].visible and not game.vehicles[0].visible and not game.vehicles[1].visible)
	var v: Node3D = game.vehicles[game.active]
	var from := v.global_position
	Input.action_press("throttle")
	await _frames(300)
	Input.action_release("throttle")
	var moved := v.global_position.distance_to(from)
	Input.action_press("handbrake")
	for i in 600:
		await physics_frame
		if v.get_speed_kmh() < 0.5:
			break
	_check("%s drives in the world" % id, moved > 20.0, "%.0f m" % moved)
	game._on_tap("camera_toggle")
	await _frames(30)
	_check("%s: camera is at the driver's eye" % id,
		game.camera.global_position.distance_to(v.fp_marker.global_position) < 0.05)
	for i in 3:
		game._on_tap("switch_vehicle")
		await _frames(60)
	_check("%s: switching goes round all three and back" % id, game.vehicle_ids[game.active] == id)
	Input.action_release("handbrake")
	game.save_progress()
	var left := v.global_position
	game.free()
	SaveGame.unload()
	var data := SaveGame.data()
	_check("%s: selection and distance are saved" % id,
		data.selected_vehicle == id and data.vehicles[id].distance > 10.0)
	game = await _open()
	v = game.vehicles[game.active]
	_check("%s: reopens where it was left" % id, game.vehicle_ids[game.active] == id
		and Vector2(v.global_position.x - left.x, v.global_position.z - left.z).length() < 1.0)
	game.free()


func _open() -> Node3D:
	var game: Node3D = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	await _frames(60)
	return game
