extends SceneTree
## Fuel burn with the real vehicle physics, an empty tank, the tow and saving.

const ACTIONS := ["throttle", "brake", "steer_left", "steer_right", "handbrake"]

var failures := 0
var floor_body: StaticBody3D
var v: Node3D


func _initialize() -> void:
	_run.call_deferred()


func _check(label: String, ok: bool, detail := "") -> void:
	print("%s [fuel] %s %s" % ["PASS" if ok else "FAIL", label, detail])
	if not ok:
		failures += 1


func _press(actions: Array) -> void:
	for a in ACTIONS:
		if a in actions:
			Input.action_press(a)
		else:
			Input.action_release(a)


func _wait(seconds: float) -> void:
	for i in int(seconds * 60.0):
		await physics_frame


func _make_floor(degrees := 0.0) -> void:
	if floor_body != null:
		floor_body.free()
	floor_body = StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(400.0, 2.0, 16000.0)
	cs.shape = shape
	floor_body.add_child(cs)
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(degrees))
	floor_body.transform = Transform3D(tilt, -tilt.y)
	root.add_child(floor_body)


func _spawn(id: String, level := 1.0, z := 4000.0, degrees := 0.0) -> void:
	_press([])
	if v != null:
		v.free()
	v = Car.new() if id == "sedan" else Motorcycle.new()
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(degrees))
	v.transform = Transform3D(tilt, tilt * Vector3(0.0, 0.9 if id == "sedan" else 0.05, z))
	root.add_child(v)
	v.set_controlled(true)
	v.tank.level = level
	await _wait(1.0)


## Holds a speed with the accelerator; returns litres per kilometre.
func _cruise(id: String, kmh: float, seconds: float, z := 4000.0, degrees := 0.0) -> float:
	await _spawn(id, 1.0, z, degrees)
	for i in 1500:                      # get up to speed first
		Input.action_press("throttle")
		await physics_frame
		if v.get_speed_kmh() >= kmh:
			break
	var fuel: float = v.tank.litres()
	var from := v.global_position
	var distance := 0.0
	for i in int(seconds * 60.0):
		_press(["throttle"] if v.get_speed_kmh() < kmh else [])
		await physics_frame
		distance += v.global_position.distance_to(from)
		from = v.global_position
	_press([])
	return (fuel - v.tank.litres()) / maxf(distance / 1000.0, 0.001)


func _run() -> void:
	for a in ACTIONS:
		InputMap.add_action(a)
	_make_floor()
	for id in ["sedan", "motorcycle"]:
		await _spawn(id)
		var full: float = v.tank.litres()
		await _wait(20.0)
		var idle: float = full - v.tank.litres()
		_check("%s: idling burns a little" % id, idle > 0.0 and idle < 0.01 * full, "%.3f L in 20 s" % idle)
		full = v.tank.litres()
		_press(["throttle"])
		await _wait(20.0)
		var hard: float = full - v.tank.litres()
		_check("%s: full throttle burns much more than idling" % id, hard > idle * 5.0, "%.3f L in 20 s" % hard)
		v.set_controlled(false)
		full = v.tank.litres()
		await _wait(5.0)
		_check("%s: a parked vehicle burns nothing" % id, v.tank.litres() == full)

		var flat := await _cruise(id, 80.0, 40.0)
		var range_km: float = v.tank.config.litres / flat
		_check("%s: a full tank lasts a sensible distance" % id, range_km > 25.0 and range_km < 70.0,
			"%.0f km at 80 km/h" % range_km)
		_make_floor(6.0)
		var uphill := await _cruise(id, 60.0, 20.0, 1000.0, 6.0)
		_make_floor()
		var level_60 := await _cruise(id, 60.0, 20.0)
		_check("%s: climbing uses more than level road" % id, uphill > level_60 * 1.4,
			"%.2f L/km up, %.2f level" % [uphill, level_60])

		# Running dry at speed.
		await _spawn(id)
		_press(["throttle"])
		await _wait(8.0)
		var speed: float = v.get_speed_kmh()
		v.tank.level = 0.0001
		await _wait(1.0)
		_check("%s: the tank runs out and stays at zero" % id, v.tank.is_empty() and v.tank.level == 0.0)
		await _wait(6.0)
		_check("%s: GAS does nothing and it slows down" % id, v.get_speed_kmh() < speed - 9.0,
			"%.0f then %.0f km/h" % [speed, v.get_speed_kmh()])
		_check("%s: engine off" % id, not v.engine_sound.enabled and v.gearbox.rpm < 100.0, "%.0f rpm" % v.gearbox.rpm)
		_press(["brake"])
		await _wait(6.0)
		_check("%s: the brakes still work" % id, v.get_speed_kmh() < 1.0, "%.1f km/h" % v.get_speed_kmh())
		_press([])
		await _wait(0.3)
		_press(["brake"])
		await _wait(2.0)
		if id == "sedan":
			_check("sedan: no reverse without fuel", v.get_speed_kmh() < 1.0, "%.1f km/h" % v.get_speed_kmh())
		else:
			_check("motorcycle: can still be pushed back by foot", v.get_speed_kmh() > 3.0)
		_press([])
	v.free()
	v = null
	floor_body.free()
	floor_body = null
	await _in_game()
	print("RESULT failures=%d" % failures)
	quit(1 if failures > 0 else 0)


func _tap(game: Node3D, at: Vector2) -> void:
	for down in [true, false]:
		var event := InputEventScreenTouch.new()
		event.position = at
		event.pressed = down
		game.hud._input(event)
		await process_frame
	await _wait(0.3)


func _open() -> Node3D:
	var game: Node3D = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	await _wait(2.0)
	return game


func _in_game() -> void:
	SaveGame.wipe()
	root.size = Vector2i(1520, 720)
	var game := await _open()
	var hud: HUD = game.hud
	var car: Node3D = game.vehicles[0]
	_check("both tanks start full", car.tank.level > 0.99 and game.vehicles[1].tank.level == 1.0)
	_check("no tow offered with fuel", not hud._rects().has("tow"))
	car.tank.level = 0.4
	await _wait(0.5)
	_check("the display shows the fuel", hud.speedometer.fuel_percent() == 40, str(hud.speedometer.fuel_percent()))
	game.save_progress()
	game.free()
	SaveGame.unload()
	game = await _open()
	hud = game.hud
	car = game.vehicles[0]
	_check("the level is still there after reopening", absf(car.tank.level - 0.4) < 0.01
		and game.vehicles[1].tank.level == 1.0, "%.3f" % car.tank.level)

	# Run dry out in the country, away from the road.
	var at := Vector3(800.0, 0.0, 140.0)
	game.world.update(at)
	at.y = game.world.height_at(at.x, at.z) + 0.9
	car.global_position = at
	car.damage.reset()
	car.linear_velocity = Vector3.ZERO
	car.damage.amount = 0.2
	await _wait(1.0)
	car.linear_velocity = -car.global_basis.z * 8.0
	car.tank.level = 0.00001
	await _wait(0.4)
	_check("no tow while still rolling", car.tank.is_empty() and not hud.tow_offered)
	_check("running out is saved at once", SaveGame._read(SaveGame.PATH).vehicles.sedan.fuel == 0.0)
	Input.action_press("handbrake")
	await _wait(4.0)
	Input.action_release("handbrake")
	_check("tow offered once stopped", hud._rects().has("tow"))
	var boxes := hud._rects()
	var clash := []
	for name_ in boxes:
		if name_ != "tow" and boxes[name_].intersects(boxes.tow):
			clash.append(name_)
	_check("the tow button covers no other control", clash.is_empty(), str(clash))

	# The other vehicle still works, so nothing is ever stuck.
	game._on_tap("switch_vehicle")
	await _wait(1.0)
	_check("the motorcycle has its own tank", game.vehicles[1].tank.level > 0.99 and not hud.tow_offered)
	game._on_tap("switch_vehicle")
	await _wait(3.0)
	_check("back in the car it is still empty", car.tank.is_empty() and hud.tow_offered)

	var from := car.global_position
	await _tap(game, hud._rects().tow.get_center())
	await _wait(1.5)
	var zone: String = game.world.data.station_zone(car.global_position.x, car.global_position.z)
	_check("TOW puts it upright beside a station pump", zone == "pump" and car.global_basis.y.y > 0.9,
		"zone '%s', towed %.0f m" % [zone, from.distance_to(car.global_position)])
	_check("the tank is still empty, with REFUEL offered", car.tank.is_empty() and hud.service.begins_with("REFUEL")
		and not hud.tow_offered, hud.service)
	await _tap(game, hud._rects().service.get_center())
	_check("REFUEL fills the tank", car.tank.level > 0.99)
	_check("without repairing or damaging it", car.damage.amount == 0.2, "%.2f" % car.damage.amount)
	var start := car.global_position
	Input.action_press("throttle")
	await _wait(3.0)
	Input.action_release("throttle")
	_check("it drives again", car.global_position.distance_to(start) > 5.0)
	var fuel: float = car.tank.level
	game._on_tap("tow")
	_check("tow does nothing while there is fuel", car.tank.level == fuel)
	game.free()
	SaveGame.wipe()
