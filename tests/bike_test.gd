extends SceneTree
## Motorcycle on slopes, rough ground and in reverse, with its real physics:
## first on ramps of known angle, then on the mountains of the game's map.

const ACTIONS := ["throttle", "brake", "steer_left", "steer_right", "handbrake"]

var failures := 0
var bike: Motorcycle
var course: Node3D


func _initialize() -> void:
	_run.call_deferred()


func _check(label: String, ok: bool, detail := "") -> void:
	print("%s [bike] %s %s" % ["PASS" if ok else "FAIL", label, detail])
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


func _box(size: Vector3, at: Transform3D) -> void:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	body.transform = at
	course.add_child(body)


## A flat run-up ending at z = 0, then a slope of `degrees` going towards -Z.
func _ramp(degrees: float, run_up := 400.0) -> void:
	_clear()
	_box(Vector3(30.0, 2.0, run_up), Transform3D(Basis(), Vector3(0.0, -1.0, run_up * 0.5)))
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(degrees))
	var along := tilt * Vector3(0.0, 0.0, -1.0)
	_box(Vector3(30.0, 2.0, 700.0), Transform3D(tilt, along * 350.0 - tilt.y))


func _clear() -> void:
	_press([])
	if bike != null:
		bike.free()
		bike = null
	if course != null:
		course.free()
	course = Node3D.new()
	root.add_child(course)


func _spawn(at: Vector3, road := true, yaw := 0.0) -> void:
	_press([])
	if bike != null:
		bike.free()
	bike = Motorcycle.new()
	bike.on_road = road
	bike.position = at
	bike.rotation.y = yaw
	root.add_child(bike)
	bike.set_controlled(true)
	await _wait(0.5)


func _on_slope(degrees: float, along: float) -> Vector3:
	return Basis(Vector3.RIGHT, deg_to_rad(degrees)) * Vector3(0.0, 0.0, -along) + Vector3(0.0, 0.1, 0.0)


func _speed_after(degrees: float, road: bool, seconds: float) -> float:
	_ramp(degrees)
	await _spawn(_on_slope(degrees, 100.0), road)
	_press(["throttle"])
	await _wait(seconds)
	return bike.get_speed_kmh()


## Climbs from `run_up` metres before the foot of the slope; returns the height won.
func _climb(degrees: float, road: bool, run_up: float, seconds := 20.0) -> float:
	_ramp(degrees)
	await _spawn(Vector3(0.0, 0.1, run_up), road)
	_press(["throttle"])
	var best := 0.0
	for i in int(seconds * 60.0):
		await physics_frame
		best = maxf(best, bike.global_position.y)
	return best


func _run() -> void:
	for a in ACTIONS:
		InputMap.add_action(a)

	# Flat and gentle slopes on a road.
	var flat: float = await _speed_after(0.0, true, 4.0)
	var up: float = await _speed_after(10.0, true, 4.0)
	var down: float = await _speed_after(-10.0, true, 4.0)
	_check("uphill is slower and downhill faster", up < flat - 8.0 and down > flat + 8.0,
		"up %.0f, flat %.0f, down %.0f km/h" % [up, flat, down])
	_check("reads the slope", absf(rad_to_deg(bike.slope) + 10.0) < 1.5, "%.1f deg" % rad_to_deg(bike.slope))
	var rough: float = await _speed_after(0.0, false, 15.0)
	_check("open ground is slower than the road", rough > 40.0 and rough < 95.0, "%.0f km/h" % rough)

	# What can and cannot be climbed.
	var easy: float = await _climb(12.0, false, 20.0)
	_check("climbs a 12 degree hillside", easy > 15.0, "%.1f m up" % easy)
	var hard: float = await _climb(28.0, false, 1.0)
	_check("cannot climb 28 degrees from a standstill", hard < 3.0, "%.1f m up" % hard)
	var charged: float = await _climb(30.0, false, 300.0, 30.0)
	_check("a full-speed run at 30 degrees dies on the way up", charged > 3.0 and charged < 60.0,
		"%.1f m up" % charged)
	var wall: float = await _climb(55.0, true, 300.0, 15.0)
	_check("a 55 degree face stops it", wall < 8.0, "%.1f m up, %.0f km/h" % [wall, bike.get_speed_kmh()])
	_ramp(10.0)
	await _spawn(_on_slope(10.0, 100.0), false)
	bike.surface_grip = 0.55
	var from := bike.global_position.y
	_press(["throttle"])
	await _wait(5.0)
	var snow := bike.global_position.y - from
	_check("snow takes the grip off a 10 degree climb", snow < 1.0, "%.1f m up in 5 s" % snow)

	# Standing on slopes.
	_ramp(5.0)
	await _spawn(_on_slope(5.0, 100.0))
	from = bike.global_position.z
	await _wait(3.0)
	_check("stands still on a gentle slope", absf(bike.global_position.z - from) < 0.2)
	_ramp(20.0)
	await _spawn(_on_slope(20.0, 100.0), false)
	from = bike.global_position.y
	await _wait(2.0)
	_check("rolls back on a steep slope", bike.global_position.y < from - 0.5, "%.1f m" % (bike.global_position.y - from))
	await _spawn(_on_slope(20.0, 100.0), false)
	_press(["handbrake"])
	await _wait(0.2)
	from = bike.global_position.y
	await _wait(3.0)
	_check("the brake holds it on a steep slope", absf(bike.global_position.y - from) < 0.2)

	# Reverse.
	_ramp(0.0)
	await _spawn(Vector3(0.0, 0.1, 100.0))
	_press(["brake"])
	await _wait(3.0)
	var back := bike.global_position.z - 100.0
	_check("BRAKE from standstill reverses at walking pace", back > 3.0 and bike.get_speed_kmh() < 9.5,
		"%.1f m at %.1f km/h" % [back, bike.get_speed_kmh()])
	_press(["brake", "steer_left"])
	await _wait(2.0)
	_check("steers while reversing", absf(bike.rotation.y) > 0.4, "%.2f rad" % bike.rotation.y)
	_press([])
	await _wait(2.0)
	_check("releasing BRAKE stops it", bike.get_speed_kmh() < 0.5)
	from = bike.global_position.z
	bike.rotation.y = 0.0
	_press(["throttle"])
	await _wait(2.0)
	_check("GAS drives forward again", bike.global_position.z < from - 5.0)
	_press(["brake"])
	await _wait(4.0)
	_check("holding BRAKE stops without reversing", bike.get_speed_kmh() < 0.5)

	# Uneven ground: a bumpy triangle mesh, the same kind of collider as the map.
	_clear()
	_bumps()
	await _spawn(Vector3(0.0, _bump(0.0, 250.0) + 0.3, 250.0))
	_press(["throttle"])
	var lowest := 0.0
	var travelled := 0.0
	var last := bike.global_position
	for i in 900:
		await physics_frame
		var p := bike.global_position
		lowest = minf(lowest, p.y - _surface(p))
		travelled += p.distance_to(last)
		last = p
		if p.z < -250.0:
			break
	_check("never sinks into uneven ground", lowest > -0.3 and travelled > 150.0,
		"lowest %.2f m over %.0f m" % [lowest, travelled])
	_clear()

	await _mountain()
	print("RESULT failures=%d" % failures)
	quit(1 if failures > 0 else 0)


func _bump(x: float, z: float) -> float:
	return sin(z * 0.23) * 0.9 + sin(z * 0.61 + x * 0.3) * 0.35


func _bumps() -> void:
	var faces := PackedVector3Array()
	for i in 600:
		var z0 := 300.0 - i
		var z1 := z0 - 1.0
		var a := Vector3(-10.0, _bump(-10.0, z0), z0)
		var b := Vector3(10.0, _bump(10.0, z0), z0)
		var c := Vector3(10.0, _bump(10.0, z1), z1)
		var d := Vector3(-10.0, _bump(-10.0, z1), z1)
		faces.append_array([a, b, c, a, c, d])
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	var body := StaticBody3D.new()
	body.add_child(cs)
	course.add_child(body)


## Height of whatever is under a point, found from just above it.
func _surface(p: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 3.0, p + Vector3.DOWN * 5.0)
	q.exclude = [bike.get_rid()]
	var hit := bike.get_world_3d().direct_space_state.intersect_ray(q)
	return p.y if hit.is_empty() else float(hit.position.y)


## Charges the steepest off-road hillside found on the game's map.
func _mountain() -> void:
	SaveGame.wipe()
	var game: Node3D = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	await _wait(1.0)
	var world: WorldBuilder = game.world
	var best := {"rise": 0.0}
	for i in range(-36, 37):
		for j in range(-36, 37):
			var foot := Vector2(i, j) * 100.0
			if world.data.road_info(foot.x, foot.y).dist < 150.0:
				continue
			var low := world.height_at(foot.x, foot.y)
			for k in 8:
				var dir := Vector2.from_angle(k * TAU / 8.0)
				var rise := world.height_at(foot.x + dir.x * 120.0, foot.y + dir.y * 120.0) - low
				if rise > best.rise:
					best = {"rise": rise, "foot": foot, "dir": dir, "low": low}
	var foot: Vector2 = best.foot
	var dir: Vector2 = best.dir
	print("INFO steepest hillside rises %.0f m in 120 m at %s" % [best.rise, foot])
	game._on_tap("switch_vehicle")
	var v: Motorcycle = game.vehicles[1]
	var start := Vector3(foot.x, world.height_at(foot.x, foot.y) + 0.3, foot.y)
	v.global_transform = Transform3D(Basis(Vector3.UP, atan2(-dir.x, -dir.y)), start)
	world.update(start)
	game.camera.snap()
	await _wait(1.0)
	_press(["throttle"])
	var top := start.y
	var lowest := 0.0
	for i in 1200:
		await physics_frame
		var p := v.global_position
		top = maxf(top, p.y)
		var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 3.0, p + Vector3.DOWN * 6.0)
		q.exclude = [v.get_rid()]
		var hit := v.get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty() and hit.normal.y > 0.4:
			lowest = minf(lowest, p.y - hit.position.y)
	_press([])
	var won := top - start.y
	_check("cannot ride up the mountain", won < best.rise * 0.6, "won %.1f m of %.0f m" % [won, best.rise])
	_check("stays on top of the mountain's surface", lowest > -0.4, "lowest %.2f m" % lowest)
	await _big_hill(game)
	await _steep_road(game)
	game.free()
	SaveGame.wipe()


## Puts the game's motorcycle at `at` facing `dir` and waits for it to settle.
func _place(game: Node3D, at: Vector2, dir: Vector2) -> Motorcycle:
	_press([])
	var v: Motorcycle = game.vehicles[1]
	v.set_controlled(false)
	v.set_controlled(true)
	var pos := Vector3(at.x, game.world.height_at(at.x, at.y) + 0.4, at.y)
	v.global_transform = Transform3D(Basis(Vector3.UP, atan2(-dir.x, -dir.y)), pos)
	game.world.update(pos)
	game.camera.snap()
	await _wait(1.0)
	return v


## A long hillside that is steep but not a cliff, charged with a run-up.
func _big_hill(game: Node3D) -> void:
	var world: WorldBuilder = game.world
	var best := {}
	var error := INF
	for i in range(-36, 37):
		for j in range(-36, 37):
			var foot := Vector2(i, j) * 100.0
			if world.data.road_info(foot.x, foot.y).dist < 200.0:
				continue
			for k in 8:
				var dir := Vector2.from_angle(k * TAU / 8.0)
				var h := []
				for n in 5:      # evenly steep over 160 m: about 24 degrees
					var p := foot + dir * 40.0 * n
					h.append(world.height_at(p.x, p.y))
				var miss := 0.0
				for n in 4:
					miss += absf(h[n + 1] - h[n] - 18.0)
				if miss < error:
					error = miss
					best = {"foot": foot, "dir": dir, "rise": h[4] - h[0]}
	var dir: Vector2 = best.dir
	var v := await _place(game, best.foot - dir * 120.0, dir)
	var foot_y: float = world.height_at(best.foot.x, best.foot.y)
	_press(["throttle"])
	var top := 0.0
	var fastest := 0.0
	for i in 1800:
		await physics_frame
		top = maxf(top, v.global_position.y - foot_y)
		fastest = maxf(fastest, v.get_speed_kmh())
	_press([])
	_check("a charge at a long steep hill runs out of grip", top < best.rise * 0.75,
		"won %.0f m of %.0f m (top speed %.0f km/h)" % [top, best.rise, fastest])


## The steepest stretch of road on the map, ridden up and then down.
func _steep_road(game: Node3D) -> void:
	var data: WorldData = game.world.data
	var best := 0.0
	var low := Vector3.ZERO
	var high := Vector3.ZERO
	for road in data.points:
		for i in road.size() - 6:
			var a: Vector3 = road[i]
			var b: Vector3 = road[i + 5]
			var flat := Vector2(b.x - a.x, b.z - a.z).length()
			var grade := (b.y - a.y) / maxf(flat, 1.0)
			if absf(grade) > best and flat > 30.0:
				best = absf(grade)
				low = a if grade > 0.0 else b
				high = b if grade > 0.0 else a
	print("INFO steepest road grade %.1f%% near %s" % [best * 100.0, low])
	for pass_name in ["up", "down"]:
		var from := low if pass_name == "up" else high
		var to := high if pass_name == "up" else low
		var dir := Vector2(to.x - from.x, to.z - from.z).normalized()
		var v := await _place(game, Vector2(from.x, from.z), dir)
		var start := v.global_position
		_press(["throttle"])
		await _wait(2.0)
		var moved := Vector2(v.global_position.x - start.x, v.global_position.z - start.z).length()
		_check("rides %s the steepest road" % pass_name,
			moved > 10.0 and v.global_position.y > game.world.height_at(v.global_position.x, v.global_position.z) - 0.6,
			"%.0f m in 2 s, %.0f km/h, slope %.1f deg" % [moved, v.get_speed_kmh(), rad_to_deg(v.slope)])
	_press([])
