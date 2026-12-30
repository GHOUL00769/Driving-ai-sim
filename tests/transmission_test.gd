extends SceneTree
## Both gearboxes with the real vehicle physics: shifting order, top speed,
## per-gear speed limits, manual controls, the HUD buttons and saving.

const ACTIONS := ["throttle", "brake", "steer_left", "steer_right", "handbrake"]

var failures := 0
var floor_body: StaticBody3D


func _initialize() -> void:
	_run.call_deferred()


func _check(label: String, ok: bool, detail := "") -> void:
	print("%s [gears] %s %s" % ["PASS" if ok else "FAIL", label, detail])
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
	shape.size = Vector3(400.0, 2.0, 12000.0)
	cs.shape = shape
	floor_body.add_child(cs)
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(degrees))
	floor_body.transform = Transform3D(tilt, -tilt.y)
	root.add_child(floor_body)


func _spawn(id: String, manual := false, z := 3000.0) -> Node3D:
	_press([])
	var v: Node3D = Car.new() if id == "sedan" else Motorcycle.new()
	v.position = Vector3(0.0, 0.9 if id == "sedan" else 0.05, z)
	root.add_child(v)
	v.set_controlled(true)
	v.gearbox.manual = manual
	await _wait(1.5)
	return v


func _run() -> void:
	for a in ACTIONS:
		InputMap.add_action(a)
	_make_floor()
	for id in ["sedan", "motorcycle"]:
		await _automatic(id)
		await _manual(id)
	await _high_speed_steering()
	await _hill()
	floor_body.free()
	floor_body = null
	await _in_game()
	print("RESULT failures=%d" % failures)
	quit(1 if failures > 0 else 0)


func _automatic(id: String) -> void:
	var v := await _spawn(id)
	var box: Transmission = v.gearbox
	_press(["throttle"])
	var order := [box.gear]
	var top := 0.0
	var revs := 0.0
	var to_100 := -1.0
	var upshift_speeds := []
	for i in 3600:
		await physics_frame
		var kmh: float = v.get_speed_kmh()
		top = maxf(top, kmh)
		revs = maxf(revs, box.rpm)
		if to_100 < 0.0 and kmh >= 100.0:
			to_100 = i / 60.0
		if box.gear != order[-1]:
			order.append(box.gear)
			upshift_speeds.append(roundi(kmh))
	var expected := range(1, box.gear_count() + 1)
	_check("%s automatic goes up one gear at a time without hunting" % id, order == Array(expected),
		"gears %s at %s km/h" % [order, upshift_speeds])
	_check("%s top speed is 120 km/h" % id, top > 118.0 and top <= 120.5 and v.get_speed_kmh() > 118.0,
		"%.1f km/h, 0-100 in %.1f s" % [top, to_100])
	_check("%s stays within the redline" % id, revs <= box.config.redline_rpm * 1.02, "%.0f rpm" % revs)

	# Lifting off and braking brings the gears back down.
	_press([])
	await _wait(2.0)
	var coasting: float = v.get_speed_kmh()
	_check("%s slows when the throttle is closed" % id, coasting < 116.0, "%.0f km/h" % coasting)
	_press(["brake"])
	await _wait(8.0)
	_check("%s is back in first gear once stopped" % id, box.gear == 1 and v.get_speed_kmh() < 1.0,
		"gear %d, %.1f km/h" % [box.gear, v.get_speed_kmh()])
	_press([])
	await _wait(0.3)
	_press(["brake"])
	await _wait(3.0)
	var reverse: float = v.get_speed_kmh()
	_check("%s reverse shows R and stays slow" % id, box.gear_label() == "R" and reverse > 3.0 and reverse < 28.0,
		"%s at %.0f km/h" % [box.gear_label(), reverse])
	_press([])
	v.free()


func _manual(id: String) -> void:
	# Hold GAS in every gear: each gear must have its own, higher, speed limit.
	var limits := []
	var count := 0
	var good := true
	var probe := Transmission.new(Transmission.SEDAN if id == "sedan" else Transmission.MOTORCYCLE)
	count = probe.gear_count()
	for g in range(1, count + 1):
		var v := await _spawn(id, true, 5000.0)
		var box: Transmission = v.gearbox
		_press(["throttle"])
		var shifted := 1
		var top := 0.0
		var wait := 0.0
		for i in 3000:
			await physics_frame
			wait -= 1.0 / 60.0
			if shifted < g and wait <= 0.0 and v.get_speed_kmh() / 3.6 > box.redline_speed(shifted) * 0.85:
				box.shift_up()
				shifted += 1
				wait = 0.6
			top = maxf(top, v.get_speed_kmh())
		var limit := minf(box.redline_speed(g) * 3.6, 120.0)
		limits.append(roundi(top))
		good = good and box.gear == g and top > limit * 0.95 and top < limit * 1.04
		v.free()
	for i in range(1, limits.size()):
		good = good and limits[i] > limits[i - 1]
	_check("%s manual: every gear has its own speed limit" % id, good, "%s km/h" % [limits])

	# Starting in top gear is far slower than starting in first.
	var reached := []
	for g in [1, count]:
		var v := await _spawn(id, true)
		for i in g - 1:
			v.gearbox.shift_up()
		await _wait(0.5)
		_press(["throttle"])
		await _wait(3.0)
		reached.append(v.get_speed_kmh())
		_check("%s manual keeps gear %d" % [id, g], v.gearbox.gear == g, "gear %d" % v.gearbox.gear)
		v.free()
	_check("%s pulls away badly in top gear" % id, reached[1] < reached[0] * 0.4,
		"%.0f km/h in first, %.0f in top after 3 s" % [reached[0], reached[1]])

	var v := await _spawn(id, true)
	var box: Transmission = v.gearbox
	for i in 12:
		box.shift_up()
	_check("%s cannot shift past top gear" % id, box.gear == count)
	_check("%s refuses a downshift that would over-rev" % id,
		not box.shift_down(100.0 / 3.6) or box.redline_speed(count - 1) * 3.6 >= 98.0)
	for i in 12:
		box.shift_down(0.0)
	_check("%s cannot shift below first" % id, box.gear == 1)
	for i in count - 1:
		box.shift_up()
	_check("%s refuses first gear at speed" % id, not box.shift_down(30.0) or box.gear > 2, box.notice)
	v.free()


func _high_speed_steering() -> void:
	for side in ["steer_left", "steer_right"]:
		var v := await _spawn("sedan")
		_press(["throttle"])
		await _wait(30.0)
		var fast: float = v.get_speed_kmh()
		var lowest := 1.0
		_press(["throttle", side])
		for i in 300:
			await physics_frame
			lowest = minf(lowest, v.global_basis.y.y)
		_check("car stays upright on full lock at speed (%s)" % side, fast > 115.0 and lowest > 0.85,
			"from %.0f km/h, upright %.2f" % [fast, lowest])
		v.free()


func _hill() -> void:
	_make_floor(7.0)
	for id in ["sedan", "motorcycle"]:
		var v: Node3D = await _spawn(id, false, 0.0)
		_press(["throttle"])
		var changes := 0
		var last := 1
		for i in 1500:
			await physics_frame
			if v.gearbox.gear != last:
				changes += 1
				last = v.gearbox.gear
		_check("%s climbs a 7 degree hill without hunting" % id,
			changes <= v.gearbox.gear_count() and v.get_speed_kmh() > 40.0,
			"%d changes, gear %d, %.0f km/h" % [changes, v.gearbox.gear, v.get_speed_kmh()])
		v.free()
	_make_floor()


func _tap(at: Vector2) -> void:
	for down in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.position = at
		touch.pressed = down
		Input.parse_input_event(touch)
		await process_frame
		await process_frame


## The real game scene: the HUD buttons, both vehicles and the saved choice.
func _in_game() -> void:
	SaveGame.wipe()
	root.size = Vector2i(1520, 720)
	var game: Node3D = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	await _wait(1.0)
	var hud: HUD = game.hud
	_check("starts in automatic", not game.vehicles[0].gearbox.manual and not hud.manual)
	_check("no gear buttons in automatic", not hud._rects().has("gear_up"))
	await _tap(hud._gear_rect().get_center())
	_check("tapping the gear display selects manual", hud.manual and game.vehicles[0].gearbox.manual
		and game.vehicles[1].gearbox.manual and hud._rects().has("gear_up"))
	await _tap(hud._rects().gear_up.get_center())
	_check("+ button changes up", game.vehicles[0].gearbox.gear == 2)
	await _tap(hud._rects().gear_down.get_center())
	_check("- button changes down", game.vehicles[0].gearbox.gear == 1)
	var overlap := []
	var rects := hud._rects()
	for a in rects:
		for b in rects:
			if a < b and rects[a].intersects(rects[b]):
				overlap.append([a, b])
	_check("no HUD buttons overlap", overlap.is_empty(), str(overlap))
	game.vehicles[0].gearbox.shift_up()
	game._on_tap("switch_vehicle")
	await _wait(0.5)
	_check("the motorcycle starts in first", game.vehicles[1].gearbox.gear == 1 and game.vehicles[1].gearbox.manual)
	await _tap(hud._rects().gear_up.get_center())
	_check("+ button works on the motorcycle", game.vehicles[1].gearbox.gear == 2)
	game.free()
	SaveGame.unload()
	_check("manual is still selected after reopening", Profile.manual_gears())
	SaveGame.data().settings.transmission = "nonsense"
	SaveGame.commit()
	SaveGame.unload()
	_check("a bad saved value falls back to automatic", not Profile.manual_gears())
	SaveGame.wipe()
