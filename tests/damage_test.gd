extends SceneTree
## Crash damage with the real vehicle physics: what counts, what does not, what
## damage takes away, and that it is kept.

const ACTIONS := ["throttle", "brake", "steer_left", "steer_right", "handbrake"]

var failures := 0
var course: Node3D
var v: Node3D


func _initialize() -> void:
	_run.call_deferred()


func _check(label: String, ok: bool, detail := "") -> void:
	print("%s [damage] %s %s" % ["PASS" if ok else "FAIL", label, detail])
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


func _box(size: Vector3, at: Vector3) -> void:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	body.position = at
	course.add_child(body)


func _clear() -> void:
	_press([])
	if v != null:
		v.free()
		v = null
	if course != null:
		course.free()
	course = Node3D.new()
	root.add_child(course)
	_box(Vector3(400.0, 2.0, 4000.0), Vector3(0.0, -1.0, 0.0))


func _spawn(id: String, at := Vector3.ZERO, amount := 0.0) -> void:
	_clear()
	v = Car.new() if id == "sedan" else Motorcycle.new()
	v.position = at + Vector3(0.0, 0.9 if id == "sedan" else 0.05, 0.0)
	root.add_child(v)
	v.set_controlled(true)
	v.damage.amount = amount
	await _wait(1.5)


func _set_speed(kmh: float) -> void:
	if v is Car:
		v.linear_velocity = -v.global_basis.z * kmh / 3.6
	else:
		v._fwd_speed = kmh / 3.6


## Drives into a wall a short way ahead at the given speed; returns the damage.
func _crash(id: String, kmh: float, start_damage := 0.0) -> float:
	await _spawn(id, Vector3.ZERO, start_damage)
	_box(Vector3(40.0, 6.0, 2.0), Vector3(0.0, 3.0, -7.0))
	await _wait(0.2)
	_set_speed(kmh)
	await _wait(1.5)
	return v.damage.amount - start_damage


func _speed_after(id: String, amount: float, seconds: float) -> float:
	await _spawn(id, Vector3(0.0, 0.0, 1900.0), amount)
	_press(["throttle"])
	await _wait(seconds)
	return v.get_speed_kmh()


func _turned(id: String, amount: float) -> float:
	await _spawn(id, Vector3.ZERO, amount)
	_press(["throttle"])
	await _wait(2.0)
	_press(["throttle", "steer_left"])
	await _wait(1.0)
	var f := -v.global_basis.z
	return atan2(-f.x, -f.z)


func _run() -> void:
	for a in ACTIONS:
		InputMap.add_action(a)

	for id in ["sedan", "motorcycle"]:
		var tiny := await _crash(id, 10.0)
		_check("%s: a 10 km/h knock does nothing" % id, tiny == 0.0, "%.3f" % tiny)
		var taken := []
		for kmh in [30.0, 60.0, 115.0]:
			taken.append(await _crash(id, kmh))
		_check("%s: harder hits do more damage" % id,
			taken[0] > 0.02 and taken[1] > taken[0] + 0.1 and taken[2] > taken[1],
			"30/60/115 km/h: %.0f%%, %.0f%%, %.0f%%" % [taken[0] * 100, taken[1] * 100, taken[2] * 100])
		_check("%s: one hit never wrecks it" % id, taken[2] <= VehicleDamage.MAX_PER_HIT + 0.001)
		await _wait(1.0)
		var after: float = v.damage.amount
		_press(["throttle"])
		await _wait(3.0)
		_check("%s: leaning on the wall adds nothing" % id, v.damage.amount == after,
			"%.3f then %.3f" % [after, v.damage.amount])

		# Scraping along a wall is not a head-on crash.
		await _spawn(id, Vector3(0.0, 0.0, 200.0))
		_box(Vector3(2.0, 6.0, 800.0), Vector3(-3.0, 3.0, 0.0))
		v.rotation.y = deg_to_rad(6.0)
		await _wait(0.5)
		_set_speed(60.0)
		_press(["throttle"])
		await _wait(3.0)
		_check("%s: a glancing scrape does little" % id, v.damage.amount < 0.08,
			"%.0f%%, x=%.1f" % [v.damage.amount * 100, v.global_position.x])

		# Hard driving on open ground.
		await _spawn(id, Vector3(0.0, 0.0, 1500.0))
		for step in [[["throttle"], 8.0], [["brake"], 4.0], [["throttle"], 4.0], [["throttle", "steer_left"], 3.0],
				[["handbrake"], 3.0], [["brake"], 2.0]]:
			_press(step[0])
			await _wait(step[1])
		_check("%s: driving and braking hard is not damage" % id, v.damage.amount == 0.0, "%.3f" % v.damage.amount)

		# Falls.
		for drop in [[0.5, false], [6.0, true]]:
			await _spawn(id)
			v.global_position.y += drop[0]
			await _wait(2.5)
			_check("%s: a %.1f m drop %s" % [id, drop[0], "damages it" if drop[1] else "does nothing"],
				(v.damage.amount > 0.0) == drop[1], "%.0f%%" % (v.damage.amount * 100))

		# What damage takes away. It must still drive.
		var fresh := await _speed_after(id, 0.0, 4.0)
		var worn := await _speed_after(id, 0.6, 4.0)
		_check("%s: damage slows acceleration" % id, worn < fresh * 0.85 and worn > 10.0,
			"%.0f km/h new, %.0f damaged after 4 s" % [fresh, worn])
		var top := await _speed_after(id, 1.0, 45.0)
		_check("%s: a wreck still drives, with a lower top speed" % id, top > 60.0 and top < 80.0, "%.0f km/h" % top)
		var straight := await _turned(id, 0.0)
		var sloppy := await _turned(id, 1.0)
		_check("%s: damage dulls the steering" % id, sloppy > 0.1 and sloppy < straight * 0.95,
			"%.2f rad new, %.2f wrecked" % [straight, sloppy])
	_clear()
	course.free()

	await _in_game()
	print("RESULT failures=%d" % failures)
	quit(1 if failures > 0 else 0)


func _in_game() -> void:
	SaveGame.wipe()
	var game: Node3D = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	await _wait(2.0)
	_check("both vehicles start as new", game.vehicles[0].damage.amount == 0.0 and game.vehicles[1].damage.amount == 0.0)
	var car: Node3D = game.vehicles[0]
	car.damage.impact(14.0, false)
	await _wait(0.6)
	var hurt: float = car.damage.amount
	var on_disk: Dictionary = SaveGame._read(SaveGame.PATH)
	_check("a crash is written to the save at once", hurt > 0.1 and absf(on_disk.vehicles.sedan.damage - hurt) < 0.001,
		"%.2f" % hurt)
	_check("the information panel shows the condition", game.hud._status.contains("%d%%" % car.damage.condition_percent()),
		game.hud._status)
	game._on_tap("switch_vehicle")
	await _wait(1.5)
	_check("the motorcycle is not damaged by the car's crash or by switching", game.vehicles[1].damage.amount == 0.0)
	game._on_tap("switch_vehicle")
	await _wait(1.5)
	_check("switching back keeps the car's damage and adds none", car.damage.amount == hurt,
		"%.3f" % car.damage.amount)
	game.free()
	SaveGame.unload()
	game = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	await _wait(2.0)
	_check("damage is still there after reopening", absf(game.vehicles[0].damage.amount - hurt) < 0.001
		and game.vehicles[1].damage.amount == 0.0, "%.3f" % game.vehicles[0].damage.amount)
	game.free()
	SaveGame.wipe()
