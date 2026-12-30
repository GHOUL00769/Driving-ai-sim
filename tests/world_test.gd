extends SceneTree
## World checks: road network, streaming limits, and a long automated drive on
## the real terrain using the same input actions as the touch buttons.

const ACTIONS := ["throttle", "brake", "steer_left", "steer_right", "handbrake"]

var _failures := 0
var _world: WorldBuilder


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for a in ACTIONS:
		InputMap.add_action(a)
	_world = WorldBuilder.new()
	root.add_child(_world)
	var t := Time.get_ticks_msec()
	_world.build()
	print("INFO world data and horizon built in %d ms" % (Time.get_ticks_msec() - t))
	_check_roads()
	t = Time.get_ticks_msec()
	for i in 10:
		ChunkBuilder.generate(_world.data, Vector2i(-12 + i, 3), _world._scenery.shapes)
	print("INFO average chunk generation %d ms on this server" % ((Time.get_ticks_msec() - t) / 10))
	# West road, western climb, mountain pass, east hills road, east highway back.
	await _drive("car", _route([[4, false], [5, false], [6, false], [8, false], [0, true]]), 17.0)
	await _drive("motorcycle", _route([[2, false], [3, false]]), 20.0)
	await _check_weather_grip()
	await _check_buttons()
	print("RESULT failures=%d" % _failures)
	quit(1 if _failures > 0 else 0)


## The HUD buttons, on the real game scene, far from the start point.
func _check_weather_grip() -> void:
	# The same stop from the same speed must take longer on snow than when dry.
	var floor_body := StaticBody3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(2000, 2, 2000)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	floor_body.add_child(cs)
	floor_body.position = Vector3(0, 999, 0)
	root.add_child(floor_body)
	var distances := []
	for grip in [1.0, 0.55]:
		var car := Car.new()
		car.position = Vector3(0, 1000.8, 500)
		root.add_child(car)
		car.set_controlled(true)
		car.surface_grip = grip
		for i in 60:
			await physics_frame
		Input.action_press("throttle")
		while car.linear_velocity.length() < 15.0:
			await physics_frame
		Input.action_release("throttle")
		var from := car.global_position
		Input.action_press("brake")
		var frames := 0
		while car.linear_velocity.length() > 0.5 and frames < 900:
			frames += 1
			await physics_frame
		Input.action_release("brake")
		distances.append(car.global_position.distance_to(from))
		car.queue_free()
		await physics_frame
	floor_body.queue_free()
	_check("snow lengthens stopping distance", distances[1] > distances[0] * 1.25,
		"dry %.1f m, snow %.1f m" % [distances[0], distances[1]])


func _check_buttons() -> void:
	_world.queue_free()
	await process_frame
	SaveGame.wipe()
	var game: Node3D = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	for i in 30:
		await physics_frame
	var car: Node3D = game.vehicles[0]
	var bike: Node3D = game.vehicles[1]
	var h: float = game.world.height_at(-900.0, -2500.0)
	car.global_position = Vector3(-900.0, h + 0.8, -2500.0)
	for i in 60:
		await physics_frame
	game._on_tap("switch_vehicle")
	for i in 60:
		await physics_frame
	var apart := _flat(car.global_position, bike.global_position)
	_check("VEHICLE swaps in place", game.active == 1 and bike.visible and not car.visible and apart < 5.0,
		"%.1f m apart, bike y=%.1f ground=%.1f" % [apart, bike.global_position.y, h])
	game._on_tap("switch_vehicle")
	for i in 60:
		await physics_frame
	_check("VEHICLE swaps back", game.active == 0 and car.visible and car.global_position.y > h - 2.0,
		"car y=%.1f" % car.global_position.y)
	var kinds := []
	for i in 5:
		game._on_tap("weather_cycle")
		kinds.append(game.weather.kind_name())
		await process_frame
	_check("WEATHER cycles", kinds == ["Cloudy", "Rain", "Snow", "Fog", "Sunny"], str(kinds))
	var hours := []
	for i in 5:
		game._on_tap("time_skip")
		hours.append(game.day_night.hour)
	_check("TIME button visits every preset", hours.has(17.6) and hours.has(22.0) and hours.has(6.5), str(hours))
	var levels := []
	for i in 3:
		game._on_tap("quality_cycle")
		levels.append(game.quality)
		await process_frame
	_check("GRAPHICS button cycles and returns", levels == [1, 2, 0], str(levels))
	game._on_tap("camera_toggle")
	await process_frame
	await process_frame
	_check("CAMERA switches view", game.camera.first_person
		and game.camera.global_position.distance_to(car.global_position) < 2.0, "")
	game.queue_free()
	await process_frame


func _check(label: String, ok: bool, detail: String) -> void:
	if not ok:
		_failures += 1
	print("%s [world] %s (%s)" % ["PASS" if ok else "FAIL", label, detail])


func _check_roads() -> void:
	var data := _world.data
	var total := 0.0
	var worst_grade := 0.0
	var worst_gap := 0.0
	var gap_at := Vector3.ZERO
	for r in data.points.size():
		var pts: PackedVector3Array = data.points[r]
		for i in pts.size() - 1:
			var run := Vector2(pts[i + 1].x - pts[i].x, pts[i + 1].z - pts[i].z).length()
			total += run
			if run > 2.0:
				worst_grade = maxf(worst_grade, absf(pts[i + 1].y - pts[i].y) / run)
			# Ground must sit at road level across the whole width.
			var side := Vector3(-(pts[i + 1].z - pts[i].z), 0, pts[i + 1].x - pts[i].x).normalized()
			for off in [-3.5, 0.0, 3.5]:
				var p: Vector3 = pts[i] + side * off
				var gap := absf(data.height_at(p.x, p.z) - pts[i].y)
				if gap > worst_gap:
					worst_gap = gap
					gap_at = p
	_check("road length", total > 20000.0, "%.1f km" % (total / 1000.0))
	_check("road gradient drivable", worst_grade < 0.15, "steepest %.1f%%" % (worst_grade * 100.0))
	_check("ground matches road surface", worst_gap < 0.6, "worst %.2f m at %s" % [worst_gap, gap_at])

	# Every road must be reachable from every other.
	var seen := {0: true}
	var frontier := [0]
	while not frontier.is_empty():
		var a: int = frontier.pop_back()
		for b in data.points.size():
			if seen.has(b):
				continue
			for p in data.points[a]:
				if _near(data.points[b], p):
					seen[b] = true
					frontier.append(b)
					break
	_check("roads all connected", seen.size() == data.points.size(), "%d of %d" % [seen.size(), data.points.size()])


func _near(pts: PackedVector3Array, p: Vector3) -> bool:
	for q in pts:
		if q.distance_squared_to(p) < 4.0:
			return true
	return false


func _route(parts: Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	for part in parts:
		var pts: PackedVector3Array = _world.data.points[part[0]].duplicate()
		if part[1]:
			pts.reverse()
		out.append_array(pts)
	return out


func _drive(kind: String, route: PackedVector3Array, target: float) -> void:
	var v: Node3D = Car.new() if kind == "car" else Motorcycle.new()
	var start := route[1]
	var dir := (route[3] - start).normalized()
	v.position = start + Vector3.UP * (0.9 if kind == "car" else 0.15)
	v.rotation.y = atan2(-dir.x, -dir.z)
	_world.focus = v
	_world.update(v.position)
	root.add_child(v)
	v.set_controlled(true)
	var index := 1
	var frames := 0
	var stuck := 0
	var travelled := 0.0
	var last := v.position
	var max_chunks := 0
	var mem_early := 0
	var mem_late := 0
	var problem := ""
	while index < route.size() - 3 and problem == "":
		await physics_frame
		frames += 1
		var pos := v.global_position
		travelled += pos.distance_to(last)
		last = pos
		while index < route.size() - 2 and _flat(pos, route[index]) > _flat(pos, route[index + 1]) - 0.01:
			index += 1
		var aim := route[mini(index + 2, route.size() - 1)]
		var to := v.global_transform.affine_inverse() * aim
		var turn := clampf(atan2(-to.x, -to.z) * 2.5, -1.0, 1.0)     # positive = left
		var speed: float = (v.linear_velocity if v is VehicleBody3D else v.velocity).length()
		var goal := target * (1.0 - 0.55 * minf(absf(turn), 1.0))
		_axis("steer_left", maxf(turn, 0.0))
		_axis("steer_right", maxf(-turn, 0.0))
		_axis("throttle", 1.0 if speed < goal else 0.0)
		_axis("brake", 0.6 if speed > goal + 4.0 else 0.0)
		stuck = stuck + 1 if speed < 1.0 else 0
		max_chunks = maxi(max_chunks, _world.chunks.size())
		if frames == 60 * 60:
			mem_early = OS.get_static_memory_usage()
		if frames % 600 == 0:
			mem_late = OS.get_static_memory_usage()
		if _flat(pos, route[index]) > 25.0:
			problem = "left the road at %s" % pos
		elif pos.y < _world.height_at(pos.x, pos.z) - 2.0:
			problem = "fell through the ground at %s" % pos
		elif stuck > 360:
			problem = "stuck at %s" % pos
		elif frames > 60 * 1800:
			problem = "timed out at %s" % pos
	_check("%s drives the route" % kind, problem == "",
		"%.1f km in %.1f min game time %s" % [travelled / 1000.0, frames / 3600.0, problem])
	# Ordinary driving on the real map must never count as a crash.
	_check("%s takes no damage on the route" % kind, v.damage.amount == 0.0,
		"%d%% condition" % v.damage.condition_percent())
	_check("%s streaming stays bounded" % kind, max_chunks <= 49, "at most %d chunks loaded" % max_chunks)
	print("INFO memory after 1 min %.0f MB, near end %.0f MB" % [mem_early / 1048576.0, mem_late / 1048576.0])
	for a in ACTIONS:
		Input.action_release(a)
	v.free()


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _axis(action: String, strength: float) -> void:
	if strength > 0.01:
		Input.action_press(action, strength)
	else:
		Input.action_release(action)
