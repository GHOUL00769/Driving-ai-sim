extends SceneTree
## Measures each vehicle with its real physics on a flat floor. The garage shows
## these figures (scripts/menu/vehicle_catalog.gd), and this fails if the two
## have drifted apart.

const ACTIONS := ["throttle", "brake", "steer_left", "steer_right", "handbrake"]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for a in ACTIONS:
		InputMap.add_action(a)
	_add_floor()
	var failures := 0
	for id in ["sedan", "motorcycle"]:
		var m := await _measure(id)
		print("MEASURE %s top=%.1f t40=%.2f brake40=%.2f circle25=%.2f" % [id, m.top_kmh, m.accel_s, m.brake_m, m.circle_m])
		var shown: Dictionary = VehicleCatalog.VEHICLES[VehicleCatalog.ids().find(id)]
		for key in m:
			if absf(m[key] - shown[key]) > 0.05 * maxf(absf(shown[key]), 0.1):
				print("FAIL [measure] %s %s: garage shows %.2f, measured %.2f" % [id, key, shown[key], m[key]])
				failures += 1
	print("RESULT failures=%d" % failures)
	quit(1 if failures > 0 else 0)


func _add_floor() -> void:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(8000.0, 2.0, 8000.0)
	cs.shape = shape
	body.add_child(cs)
	body.position.y = -1.0
	root.add_child(body)


func _spawn(id: String) -> Node3D:
	_release()
	var v: Node3D = Car.new() if id == "sedan" else Motorcycle.new()
	v.position = Vector3(0.0, 0.9 if id == "sedan" else 0.05, 1500.0)
	root.add_child(v)
	v.set_controlled(true)
	for i in 90:
		await physics_frame
	return v


func _release() -> void:
	for a in ACTIONS:
		Input.action_release(a)


## Accelerates to `kmh`; returns the seconds it took, or -1 if never reached.
func _reach(v: Node3D, kmh: float) -> float:
	Input.action_press("throttle")
	for i in 1800:
		await physics_frame
		if v.get_speed_kmh() >= kmh:
			return (i + 1) / float(Engine.physics_ticks_per_second)
	return -1.0


func _measure(id: String) -> Dictionary:
	var out := {}
	var v := await _spawn(id)
	out.accel_s = await _reach(v, 40.0)

	# Braking from 40 km/h.
	Input.action_release("throttle")
	var from := v.global_position
	Input.action_press("brake")
	for i in 900:
		await physics_frame
		if v.get_speed_kmh() < 1.0:
			break
	out.brake_m = Vector2(v.global_position.x - from.x, v.global_position.z - from.z).length()
	v.free()

	# Top speed: hold GAS until it stops rising.
	v = await _spawn(id)
	Input.action_press("throttle")
	var top := 0.0
	for i in 2400:
		await physics_frame
		top = maxf(top, v.get_speed_kmh())
	out.top_kmh = top
	v.free()

	# Turning circle at 25 km/h with full lock: speed divided by turn rate.
	v = await _spawn(id)
	await _reach(v, 25.0)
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
	out.circle_m = 2.0 * distance / maxf(turned, 0.001)
	v.free()
	_release()
	return out
