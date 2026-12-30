extends SceneTree
## Headless driving tests. Each case spawns a fresh vehicle on a flat floor,
## presses the same input actions the touch buttons use, and checks the motion.
## Forward is -Z; a positive heading angle means the vehicle turned left.

const ACTIONS := ["throttle", "brake", "steer_left", "steer_right", "handbrake"]

var _failures := 0
var _v: Node3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for a in ACTIONS:
		InputMap.add_action(a)
	_add_floor()
	for kind in ["car", "motorcycle"]:
		await _test_vehicle(kind)
	print("RESULT failures=%d" % _failures)
	quit(1 if _failures > 0 else 0)


func _test_vehicle(kind: String) -> void:
	await _spawn(kind)
	var start := _v.global_position
	await _hold(["throttle"], 3.0)
	_check(kind, "GAS drives forward", _v.global_position.z - start.z < -5.0,
		"moved z=%.1f" % (_v.global_position.z - start.z))

	var min_fwd := 0.0
	_press(["brake"])
	for i in 360:
		await physics_frame
		min_fwd = minf(min_fwd, _forward_speed())
	_check(kind, "BRAKE stops and stays stopped", absf(_forward_speed()) < 0.5 and min_fwd > -0.8,
		"speed=%.2f lowest=%.2f" % [_forward_speed(), min_fwd])
	_press([])

	if kind == "car" or kind == "motorcycle":
		await _wait(0.3)
		await _hold(["brake"], 2.0)
		_check(kind, "BRAKE pressed again when stopped reverses", _forward_speed() < -1.0,
			"speed=%.2f" % _forward_speed())

	for side in [["steer_left", 1.0, "LEFT"], ["steer_right", -1.0, "RIGHT"]]:
		await _spawn(kind)
		await _hold(["throttle"], 2.0)
		await _hold(["throttle", side[0]], 1.0)
		var f := -_v.global_transform.basis.z
		var angle := atan2(-f.x, -f.z)
		_check(kind, "%s turns %s" % [side[2], side[2].to_lower()], angle * side[1] > 0.15,
			"heading=%.2f rad" % angle)

	await _spawn(kind)
	await _hold(["throttle"], 3.0)
	var v0 := _forward_speed()
	await _hold(["handbrake"], 1.5)
	_check(kind, "HANDBRAKE slows the vehicle", _forward_speed() < v0 * 0.5,
		"speed %.1f -> %.1f" % [v0, _forward_speed()])

	await _spawn(kind)
	await _hold(["throttle", "handbrake"], 2.0)
	_check(kind, "HANDBRAKE holds against GAS", absf(_forward_speed()) < 1.0,
		"speed=%.2f" % _forward_speed())


func _add_floor() -> void:
	var shape := BoxShape3D.new()
	shape.size = Vector3(2000.0, 2.0, 2000.0)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	var body := StaticBody3D.new()
	body.position.y = -1.0
	body.add_child(cs)
	root.add_child(body)


func _spawn(kind: String) -> void:
	_press([])
	if _v != null:
		_v.free()
	_v = Car.new() if kind == "car" else Motorcycle.new()
	_v.position = Vector3(0.0, 0.8 if kind == "car" else 0.05, 0.0)
	root.add_child(_v)
	_v.set_controlled(true)
	await _wait(1.0)


func _forward_speed() -> float:
	var vel: Vector3 = _v.linear_velocity if _v is VehicleBody3D else _v.velocity
	return vel.dot(-_v.global_transform.basis.z)


func _press(actions: Array) -> void:
	for a in ACTIONS:
		if a in actions:
			Input.action_press(a)
		else:
			Input.action_release(a)


func _wait(seconds: float) -> void:
	for i in int(seconds * 60.0):
		await physics_frame


func _hold(actions: Array, seconds: float) -> void:
	_press(actions)
	await _wait(seconds)


func _check(kind: String, label: String, ok: bool, detail: String) -> void:
	if not ok:
		_failures += 1
	print("%s [%s] %s (%s)" % ["PASS" if ok else "FAIL", kind, label, detail])
