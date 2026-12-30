extends SceneTree
## The digital speedometer and the gear panel on the real game scene, with real
## touches. Screen sizes include the phone's 1520x720 and narrower ones.

var failures := 0
var game: Node3D
var hud: HUD


func _initialize() -> void:
	_run.call_deferred()


func _check(label: String, ok: bool, detail := "") -> void:
	print("%s [hud] %s %s" % ["PASS" if ok else "FAIL", label, detail])
	if not ok:
		failures += 1


func _wait(seconds: float) -> void:
	for i in int(seconds * 60.0):
		await physics_frame
		await process_frame


func _touch(at: Vector2, down: bool, finger := 0) -> void:
	var event := InputEventScreenTouch.new()
	event.position = at
	event.pressed = down
	event.index = finger
	hud._input(event)


func _tap(action: String, finger := 0) -> void:
	var at: Vector2 = hud._rects()[action].get_center()
	_touch(at, true, finger)
	await process_frame
	_touch(at, false, finger)
	await _wait(0.4)


## Every pair of things on screen that must not cover each other.
func _overlaps() -> Array:
	var boxes := hud._rects()
	boxes["info"] = Rect2(14.0, 14.0, 330.0, 92.0)
	boxes["speed"] = hud.speedometer.get_rect()
	if hud.gear_open:
		boxes["readout"] = hud._readout_rect()
	var bad := []
	var screen := Rect2(Vector2.ZERO, hud.size)
	for a in boxes:
		if not screen.encloses(boxes[a]):
			bad.append([a, "off screen"])
		for b in boxes:
			if a < b and boxes[a].intersects(boxes[b]):
				bad.append([a, b])
	return bad


## Drives with real input and compares the display with the vehicle every frame.
func _speedometer(label: String) -> void:
	var v: Node3D = game.vehicles[game.active]
	var meter := hud.speedometer
	var worst_step := 0
	var worst_lag := 0.0
	var last := meter.value()
	var peak := 0.0
	for phase in [["throttle", 6.0], ["brake", 5.0]]:
		Input.action_press(phase[0])
		for i in int(phase[1] * 60.0):
			await physics_frame
			await process_frame
			var real: float = v.get_speed_kmh()
			# Skip the frames where the brake has become reverse or a crash.
			worst_step = maxi(worst_step, absi(meter.value() - last))
			worst_lag = maxf(worst_lag, absf(meter.shown - real))
			peak = maxf(peak, real)
			last = meter.value()
			if phase[0] == "brake" and real < 0.3:
				break
		Input.action_release(phase[0])
	_check("%s: speed counts through the numbers" % label, peak > 25.0 and worst_step <= 3,
		"largest jump %d km/h, top %.0f" % [worst_step, peak])
	_check("%s: display stays close to the real speed" % label, worst_lag < 9.0, "%.1f km/h at most" % worst_lag)
	await _wait(1.0)
	_check("%s: settles at 0 when stopped" % label, meter.value() == 0 and v.get_speed_kmh() < 0.5,
		"shows %d, real %.2f" % [meter.value(), v.get_speed_kmh()])


func _run() -> void:
	SaveGame.wipe()
	root.size = Vector2i(1520, 720)
	game = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	await _wait(2.0)
	hud = game.hud

	var meter := hud.speedometer
	_check("speedometer is just below the information panel",
		meter.position.x == 14.0 and meter.position.y >= 106.0 and meter.position.y <= 120.0, str(meter.get_rect()))
	_check("panel starts closed with the gear button showing",
		not hud.gear_open and hud._rects().has("gear_menu") and not hud._rects().has("gear_up"))
	var knob: Rect2 = hud._rects().gear_menu
	var hand: Rect2 = hud._rects().handbrake
	_check("gear button is directly above the handbrake",
		knob.get_center().x == hand.get_center().x and knob.end.y <= hand.position.y)

	# The easing itself, frame by frame, including a low frame rate.
	for fps in [60.0, 20.0]:
		var probe := SpeedReadout.new()
		probe.snap(67.0)
		var seen := [67]
		for i in int(fps):
			probe.follow(62.0, 1.0 / fps)
			if probe.value() != seen[-1]:
				seen.append(probe.value())
		_check("67 to 62 at %d fps passes the numbers between" % int(fps),
			seen[-1] == 62 and seen.size() >= (6 if fps == 60.0 else 4), str(seen))
		for i in int(fps):
			probe.follow(0.0, 1.0 / fps)
		_check("settles exactly at zero at %d fps" % int(fps), probe.value() == 0 and probe.shown == 0.0)
		probe.free()

	for open in [false, true]:
		for width in [1520, 1280, 960]:
			root.size = Vector2i(width, 720)
			await _wait(0.2)
			hud.gear_open = open
			_check("nothing overlaps, panel %s, %d wide" % ["open" if open else "closed", width],
				_overlaps().is_empty(), str(_overlaps()))
	root.size = Vector2i(1520, 720)
	hud.gear_open = false
	await _wait(0.2)

	var always := true
	for i in 20:
		await _tap("gear_menu")
		always = always and hud._rects().has("gear_menu") and hud._rects().gear_menu == knob
		always = always and hud.gear_open == (i % 2 == 0) and hud._rects().has("gear_up") == hud.gear_open
	_check("opens and closes 20 times, button never moves or goes", always and not hud.gear_open)

	for id in ["sedan", "motorcycle"]:
		if id == "motorcycle":
			game._on_tap("switch_vehicle")
			await _wait(1.0)
		var v: Node3D = game.vehicles[game.active]
		var box: Transmission = v.gearbox
		await _tap("gear_menu")

		# Automatic: buttons disabled, gears change by themselves, HUD follows.
		_check("%s: starts in automatic" % id, not hud.manual)
		await _tap("gear_up")
		_check("%s: + does nothing in automatic" % id, box.gear == 1)
		Input.action_press("throttle")
		await _wait(4.0)
		_check("%s: automatic shifts and the button follows" % id, box.gear > 1 and hud._gear == str(box.gear),
			"gear %d, shows %s" % [box.gear, hud._gear])
		_check("%s: RPM is live" % id, absf(hud._rpm - box.rpm) < 600.0 and hud._rpm > 1500,
			"shows %d, engine %.0f" % [hud._rpm, box.rpm])
		Input.action_release("throttle")
		Input.action_press("brake")
		await _wait(5.0)
		Input.action_release("brake")
		await _wait(0.5)

		# Manual, using the panel.
		await _tap("transmission_toggle")
		_check("%s: the panel switches to manual" % id, hud.manual and box.manual)
		await _tap("gear_up")
		await _tap("gear_up")
		_check("%s: + changes up" % id, box.gear == 3 and hud._gear == "3", "gear %d" % box.gear)
		await _tap("gear_down")
		_check("%s: - changes down" % id, box.gear == 2 and hud._gear == "2", "gear %d" % box.gear)
		# A second finger can shift while the first holds GAS.
		_touch(hud._rects().throttle.get_center(), true, 0)
		await _wait(0.5)
		await _tap("gear_up", 1)
		_check("%s: shift while holding GAS" % id, box.gear == 3 and Input.is_action_pressed("throttle"))
		_touch(hud._rects().throttle.get_center(), false, 0)
		Input.action_press("brake")
		await _wait(5.0)
		Input.action_release("brake")
		await _tap("gear_down")
		await _tap("gear_down")
		await _tap("transmission_toggle")
		await _tap("gear_menu")
		_check("%s: closing hides the panel and keeps the button" % id,
			not hud.gear_open and not hud._rects().has("gear_up") and hud._rects().has("gear_menu"))

		# Back to the start of the road for the speed run.
		var turn := Basis()
		v.global_transform = Transform3D(turn, Vector3(2.5, game.world.height_at(2.5, 100.0) + (0.9 if v is Car else 0.15), 100.0))
		if v is Car:
			v.linear_velocity = Vector3.ZERO
			v.angular_velocity = Vector3.ZERO
		await _wait(2.0)
		await _speedometer(id)

	game.free()
	SaveGame.wipe()
	print("RESULT failures=%d" % failures)
	quit(1 if failures > 0 else 0)
