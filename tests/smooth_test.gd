extends SceneTree
## Chase camera steadiness at speed with uneven frames, and the cost and
## correctness of crossing into a new area.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(label: String, ok: bool, detail: String) -> void:
	print("%s [smooth] %s (%s)" % ["PASS" if ok else "FAIL", label, detail])
	if not ok:
		failures += 1


func _run() -> void:
	var target := CharacterBody3D.new()
	var anchor := Marker3D.new()
	anchor.position = Vector3(0.0, 1.9, 3.0)
	var eye := Marker3D.new()
	target.add_child(anchor)
	target.add_child(eye)
	root.add_child(target)
	var cam := CameraRig.new()
	cam.fp_anchor = eye
	cam.tp_anchor = anchor
	cam.look_node = target
	root.add_child(cam)
	cam.set_process(false)
	await physics_frame
	cam._process(0.016)
	var near := INF
	var far := 0.0
	for i in 120:
		# 40 m/s with the uneven 1-or-2 physics steps per frame seen on phones.
		var steps := 2 if i % 3 == 0 else 1
		target.global_position.z -= 40.0 / 60.0 * steps
		cam._process([0.022, 0.035, 0.028][i % 3])
		if i > 60:
			var d := cam.global_position.distance_to(target.global_position)
			near = minf(near, d)
			far = maxf(far, d)
	_check("camera keeps a steady distance at speed", far - near < 0.05, "varies %.3f m" % (far - near))
	target.queue_free()
	cam.queue_free()

	SaveGame.wipe()
	var game: Node3D = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	for i in 120:
		await process_frame
	var world: WorldBuilder = game.world
	var n := int(WorldData.HALF * 2.0 / WorldBuilder.FAR_CELL) + 1
	for hole in [Rect2i(-2, -2, 5, 5), Rect2i(18, -1, 3, 3), Rect2i(-22, -22, 5, 5)]:
		world._hole = hole
		var t := Time.get_ticks_usec()
		world._index_far()
		var ms := (Time.get_ticks_usec() - t) / 1000.0
		var cells := Rect2i(hole.position * 2 + Vector2i(40, 40), hole.size * 2).intersection(Rect2i(0, 0, n - 1, n - 1))
		var want := ((n - 1) * (n - 1) - cells.get_area()) * 6
		var got: int = (world._far_arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size()
		_check("horizon hole %s" % hole, got == want, "%d indices, %.2f ms" % [got, ms])

	# Drive into the next chunk the way the game does: the outer ring is
	# already loaded, so no frame should have to build ground on the spot.
	world.focus = null
	var start: Vector3 = game.vehicles[0].global_position
	await _settle(world, start)
	var centre: Vector2i = world._centre
	var worst := await _settle(world, start + Vector3(ChunkBuilder.SIZE, 0, 0))
	print("INFO worst loading step on entering a new area: %.1f ms" % worst)
	_check("new area fully loaded", _complete(world) and world._parts.is_empty() and world._centre != centre,
		"%d chunks, %d parts waiting" % [world.chunks.size(), world._parts.size()])
	print("RESULT failures=%d" % failures)
	quit(1 if failures > 0 else 0)


func _complete(world: WorldBuilder) -> bool:
	for key in world._queue:
		if not world.chunks.has(key):
			return false
	return not world._queue.is_empty()


## Streams around `spot` until everything is in; returns the slowest step in ms.
func _settle(world: WorldBuilder, spot: Vector3) -> float:
	var worst := 0.0
	var deadline := Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < deadline:
		var t := Time.get_ticks_usec()
		world.update(spot)
		worst = maxf(worst, (Time.get_ticks_usec() - t) / 1000.0)
		await process_frame
		OS.delay_msec(5)
		if _complete(world) and world._parts.is_empty():
			break
	return worst
