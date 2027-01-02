extends SceneTree
## Drives every processed model in the catalogue with the game's own physics:
## stands on its wheels, accelerates, brakes, turns, spins and steers its parts,
## and has a working cockpit view. Then picks one car and one motorcycle in the
## save and plays them in the real game scene.

const ACTIONS := ["throttle", "brake", "steer_left", "steer_right", "handbrake"]

var failures := 0
var _floor: StaticBody3D
var measured := {}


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
	_compare_classes()
	for i in range(2, VehicleCatalog.count()):
		await _instruments(VehicleCatalog.info(i).id)
	await _lamps_in_game()
	_floor.free()
	for a in ACTIONS:
		InputMap.erase_action(a)
	# (_floor is gone: the game brings its own world.)
	await _in_game("taxi")
	await _in_game("scooter")
	SaveGame.wipe()
	print("RESULT failures=%d" % failures)
	quit(1 if failures > 0 else 0)


func _add_floor() -> void:
	_floor = StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(30000.0, 2.0, 30000.0)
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
	for i in 3600:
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
	for i in 7200:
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

	measured[id] = {"top": top, "accel": accel, "brake": brake, "circle": circle}
	var spec := VehicleSpecs.spec(id)
	_check("%s reaches its own top speed" % id, absf(top - spec.top) < maxf(3.0, spec.top * 0.03),
		"%.0f km/h, meant to be %d" % [top, spec.top])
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


## No two vehicles share a specification, and the classes differ as they should.
func _compare_classes() -> void:
	var seen := {}
	for id in VehicleSpecs.TABLE:
		var row := str(VehicleSpecs.TABLE[id])
		_check("%s has its own specification" % id, not seen.has(row), "same as %s" % seen.get(row, ""))
		seen[row] = id
	var mean := func(kinds: Array, key: String) -> float:
		var total := 0.0
		var n := 0
		for id in measured:
			if VehicleSpecs.spec(id).kind in kinds:
				total += measured[id][key]
				n += 1
		return total / n
	var order := [["sports cars accelerate harder than cars", "accel", ["sport"], ["car"]],
		["cars accelerate harder than trucks", "accel", ["car"], ["truck", "bus"]],
		["trucks and buses brake longer than cars", "brake", ["car"], ["truck", "bus"]],
		["trucks and buses turn wider than cars", "circle", ["car"], ["truck", "bus"]],
		["cars are slower than sports cars", "top", ["car"], ["sport"]]]
	for line in order:
		var a: float = mean.call(line[2], line[1])
		var b: float = mean.call(line[3], line[1])
		_check(line[0], a < b, "%.2f against %.2f" % [a, b])


## The live panel shows what the vehicle is really doing, in manual and automatic.
func _instruments(id: String) -> void:
	var v := await _spawn(id)
	var box: Transmission = v.gearbox
	v.set_first_person(true)
	var panel: GaugeCluster = v.cluster
	_check("%s has a live panel" % id, panel != null and panel.is_visible_in_tree())
	if panel == null:
		v.free()
		return
	var to_eye: Vector3 = (v.fp_marker.global_position - panel.global_position)
	var ahead: Vector3 = -v.fp_marker.global_basis.z
	var off := ahead.angle_to(-to_eye)
	_check("%s: the panel is in view from the driver's seat" % id,
		off < 0.8 and to_eye.length() > 0.2 and to_eye.length() < 1.6,
		"%.0f degrees off, %.2f m" % [rad_to_deg(off), to_eye.length()])
	_check("%s: the panel faces the driver" % id, panel.global_basis.z.dot(to_eye.normalized()) > 0.9)
	if v is Car:
		if v.pack.handlebar == null:
			_check("%s has a steering wheel that turns" % id, not v.pack.steering_wheels().is_empty())
		else:
			_check("%s: only the three-wheeler uses handlebars" % id, id == "tuk-tuk",
				String(v.pack.handlebar.name))
		var hidden := GaugeCluster.wheel_excess(v.pack.steering_wheels(), v.pack, v.pack.eye, panel)
		_check("%s: the steering wheel does not cover the panel" % id, hidden < 0.01,
			"%.3f m of rim in the way" % hidden)
	var still := not v.find_children("*Needle_*", "MeshInstance3D", true, false).any(
		func(n: Node) -> bool: return n.visible)
	_check("%s: no motionless needles are left showing" % id, still)
	_check("%s: dial reaches past its top speed" % id, panel.dial_max >= box.config.top_kmh)

	var lit := {"low": false, "lights": false, "left": false, "right": false, "handbrake": false, "damage": false}
	Input.action_press("throttle")
	await _frames(150)
	panel.show_state(v.get_speed_kmh(), v.tank.level, box.gear_label(), lit)
	_check("%s: shows the real speed and gear" % id, v.get_speed_kmh() > 5.0
		and is_equal_approx(panel.speed, v.get_speed_kmh()) and panel.gear == box.gear_label(),
		"%.1f / %.1f km/h, gear %s / %s" % [panel.speed, v.get_speed_kmh(), panel.gear, box.gear_label()])
	var before: float = v.tank.level
	await _frames(240)
	panel.show_state(v.get_speed_kmh(), v.tank.level, box.gear_label(), lit)
	_check("%s: fuel goes down as it drives" % id, v.tank.level < before and panel.fuel == v.tank.level)
	v.tank.refill()
	panel.show_state(0.0, v.tank.level, box.gear_label(), lit)
	_check("%s: fuel shows full after refuelling" % id, panel.fuel == 1.0)
	Input.action_release("throttle")
	Input.action_press("handbrake")
	await _frames(5)
	_check("%s: handbrake lamp follows the handbrake" % id, v.handbrake_on)
	await _frames(600)
	Input.action_release("handbrake")
	await _frames(30)
	_check("%s: handbrake lamp goes out" % id, not v.handbrake_on)

	# Manual: neutral gives no drive, first does, and BRAKE again gives R.
	box.manual = true
	box.reset()
	box.shift_down(0.0)
	var rolling: float = v.get_speed_kmh()    # a fast one may still be coasting
	Input.action_press("throttle")
	await _frames(90)
	_check("%s: neutral shows N and does not drive" % id,
		box.gear_label() == "N" and v.get_speed_kmh() <= rolling + 0.5,
		"%s, %.1f to %.1f km/h" % [box.gear_label(), rolling, v.get_speed_kmh()])
	Input.action_release("throttle")
	await _frames(60)
	box.shift_up()
	_check("%s: up from neutral" % id, box.gear_label() == ("D" if box.gear_count() == 1 else "1"))
	# Come to a stop first: BRAKE only selects reverse when pressed at a standstill.
	Input.action_press("brake")
	for i in 900:
		await physics_frame
		if v.get_speed_kmh() < 1.0:
			break
	Input.action_release("brake")
	await _frames(60)
	Input.action_press("brake")
	await _frames(90)
	_check("%s: shows R when reversing" % id, box.gear_label() == "R", "%s at %.1f km/h" % [box.gear_label(), v.get_speed_kmh()])
	Input.action_release("brake")
	v.set_first_person(false)
	_check("%s: the panel is off outside the cockpit" % id, not panel.visible)
	v.free()
	_release()


## In the real game: the buttons light the lamps, and the sedan and motorcycle
## have panels too.
func _lamps_in_game() -> void:
	_floor.process_mode = Node.PROCESS_MODE_DISABLED
	SaveGame.wipe()
	var game: Node3D = await _open()
	for slot in 2:
		var name_: String = game.vehicle_ids[slot]
		if slot == 1:
			game._on_tap("switch_vehicle")
		if not game.camera.first_person:
			game._on_tap("camera_toggle")
		await _frames(40)
		var v: Node3D = game.vehicles[slot]
		_check("%s has a live panel" % name_, v.cluster != null and v.cluster.visible)
		game._on_tap("turn_left")
		var seen_left := false
		var seen_dark := false
		for i in 90:
			await process_frame
			seen_left = seen_left or v.cluster.lamps.left
			seen_dark = seen_dark or not v.cluster.lamps.left
			_check_once(i == 45, "%s: only the left lamp" % name_, not v.cluster.lamps.right)
		_check("%s: left indicator blinks" % name_, seen_left and seen_dark)
		game._on_tap("turn_left")
		await _frames(5)
		_check("%s: indicator cancels" % name_, game.turn_signal == 0 and not v.cluster.lamps.left)
		var was: bool = v.headlights_on()
		game._on_tap("lights")
		await _frames(5)
		_check("%s: headlight switch and lamp agree" % name_,
			v.headlights_on() != was and v.cluster.lamps.lights == v.headlights_on())
		v.tank.level = 0.1
		await _frames(5)
		_check("%s: low fuel lamp" % name_, v.cluster.lamps.low and is_equal_approx(v.cluster.fuel, v.tank.level))
		v.tank.refill()
		Input.action_press("throttle")
		await _frames(180)
		await process_frame
		_check("%s: panel matches the HUD speed" % name_,
			v.cluster.speed > 5.0 and absf(v.cluster.speed - v.get_speed_kmh()) < 3.0,
			"%.1f against %.1f" % [v.cluster.speed, v.get_speed_kmh()])
		Input.action_release("throttle")
		_check("%s keeps its original numbers" % name_, v.tank.config.litres == (45.0 if slot == 0 else 12.0)
			and is_equal_approx(v.gearbox.config.top_kmh, 120.0))
	game.free()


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
