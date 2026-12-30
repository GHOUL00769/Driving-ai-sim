extends SceneTree
## Fuel stations on the real map: where they stand, driving in, the pump and
## bay buttons, refuelling and the repair window.

var failures := 0
var game: Node3D
var hud: HUD
var data: WorldData


func _initialize() -> void:
	_run.call_deferred()


func _check(label: String, ok: bool, detail := "") -> void:
	print("%s [station] %s %s" % ["PASS" if ok else "FAIL", label, detail])
	if not ok:
		failures += 1


func _wait(seconds: float) -> void:
	for i in int(seconds * 60.0):
		await physics_frame
		await process_frame


func _tap(at: Vector2) -> void:
	for down in [true, false]:
		var event := InputEventScreenTouch.new()
		event.position = at
		event.pressed = down
		hud._input(event)
		await process_frame
	await _wait(0.3)


func _point(i: int, u: float, d: float, lift := 0.0) -> Vector3:
	var p := data.from_station(i, u, d)
	return Vector3(p.x, data.height_at(p.x, p.y) + lift, p.y)


## Stands the active vehicle at a station spot, heading along `heading` (u, d).
func _put(i: int, u: float, d: float, heading := Vector2(1, 0)) -> Node3D:
	var v: Node3D = game.vehicles[game.active]
	var at := _point(i, u, d, 0.9 if v is Car else 0.15)
	var dir := data.station_x[i] * heading.x + data.station_z[i] * heading.y
	game.world.update(at)
	v.set_controlled(false)
	v.global_transform = Transform3D(Basis(Vector3.UP, atan2(-dir.x, -dir.y)), at)
	if v is Car:
		v.linear_velocity = Vector3.ZERO
		v.angular_velocity = Vector3.ZERO
	v.set_controlled(true)
	game.camera.snap()
	await _wait(1.5)
	return v


## Drives through the listed (u, d) points with the real controls, then stops.
func _drive(i: int, route: Array) -> void:
	var v: Node3D = game.vehicles[game.active]
	var next := 0
	for frame in 2400:
		var here := data.to_station(i, v.global_position.x, v.global_position.z)
		var reach := 1.5 if next == route.size() - 1 else 3.0
		if here.distance_to(route[next]) < reach:
			next += 1
			if next == route.size():
				break
		var to := v.global_transform.affine_inverse() * _point(i, route[next].x, route[next].y)
		var turn := clampf(atan2(-to.x, -to.z) * 2.5, -1.0, 1.0)
		for pair in [["steer_left", maxf(turn, 0.0)], ["steer_right", maxf(-turn, 0.0)]]:
			if pair[1] > 0.02:
				Input.action_press(pair[0], pair[1])
			else:
				Input.action_release(pair[0])
		if v.get_speed_kmh() < 12.0:
			Input.action_press("throttle")
		else:
			Input.action_release("throttle")
		await physics_frame
	for action in ["throttle", "steer_left", "steer_right"]:
		Input.action_release(action)
	Input.action_press("handbrake")
	await _wait(2.0)
	Input.action_release("handbrake")
	await _wait(0.5)


func _run() -> void:
	SaveGame.wipe()
	root.size = Vector2i(1520, 720)
	game = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	await _wait(2.0)
	SaveGame.data().player.cash = 100000      # prices are tested in economy_test
	SaveGame.data().player.started = true
	hud = game.hud
	data = game.world.data
	var count := data.station_pos.size()
	_check("five stations are placed", count == 5 and game.world.stations.size() == 5, str(count))
	for i in count:
		var spot := data.station_pos[i]
		print("INFO station %d at (%.0f, %.0f) in %s" % [i, spot.x, spot.y, data.region(spot.x, spot.y)])
		var slope := 0.0
		var road_gap := INF
		var forest := false
		for u in range(-22, 23, 4):
			for d in range(1, 27, 3):
				var p := data.from_station(i, u, d)
				var info := data.road_info(p.x, p.y)
				slope = maxf(slope, absf(data.height_at(p.x, p.y) - float(info.y)))
				road_gap = minf(road_gap, float(info.dist) - data.station_half[i] - d)
				forest = forest or data.is_forest(p.x, p.y)
		_check("station %d is level with its road, clear of forest and other roads" % i,
			slope < 0.3 and road_gap > -2.0 and not forest, "step %.2f m, road %.1f" % [slope, road_gap])
		for other in i:
			_check("stations %d and %d are apart" % [other, i], spot.distance_to(data.station_pos[other]) > 500.0)

	# Nothing from the landscape stands on any forecourt, and the road is clear.
	for i in count:
		await _put(i, -11.0, 7.0)
		await _wait(3.0)
		var space := game.get_world_3d().direct_space_state
		var blocked := []
		for spot in [Vector2(-20, 6), Vector2(-11, 6.5), Vector2(-11, 13.5), Vector2(0, 8), Vector2(0, 18), Vector2(8, 8),
				Vector2(8, 17), Vector2(22, 8), Vector2(-21, 18), Vector2(0, -2), Vector2(-24, -2), Vector2(24, -2)]:
			var box := BoxShape3D.new()
			box.size = Vector3(2.0, 1.2, 2.0)
			var query := PhysicsShapeQueryParameters3D.new()
			query.shape = box
			query.transform = Transform3D(Basis(), _point(i, spot.x, spot.y, 1.2))
			query.exclude = [game.vehicles[0].get_rid(), game.vehicles[1].get_rid()]
			if not space.intersect_shape(query, 1).is_empty():
				blocked.append(spot)
		_check("station %d lanes and road are unobstructed" % i, blocked.is_empty(), str(blocked))

	for id in ["sedan", "motorcycle"]:
		if id == "motorcycle":
			game._on_tap("switch_vehicle")
			await _wait(1.0)
		for i in count:
			var v := await _put(i, -34.0, -2.0)
			v.tank.level = 0.3
			v.damage.amount = 0.0
			await _drive(i, [Vector2(-24, 3), Vector2(-18, 7), Vector2(-9, 7)])
			var zone := data.station_zone(v.global_position.x, v.global_position.z)
			_check("%s drives from the road to the pumps at station %d" % [id, i],
				zone == "pump" and v.damage.amount == 0.0 and hud.service.begins_with("REFUEL"),
				"zone '%s' at %s, button '%s'" % [zone, data.to_station(i, v.global_position.x, v.global_position.z), hud.service])

		var v: Node3D = game.vehicles[game.active]
		await _put(0, -9.0, 7.0)
		await _tap(hud._rects().service.get_center())
		_check("%s: REFUEL fills the tank" % id, v.tank.level > 0.99 and hud.service == "TANK FULL", hud.service)
		_check("%s: no garage button at the pumps" % id, hud.service != "GARAGE" and not game.service.visible)

		await _put(0, 7.7, 5.0, Vector2(0, 1))
		_check("%s: nothing offered on the forecourt" % id, hud.service == "" and not hud._rects().has("service"))
		await _drive(0, [Vector2(7.7, 10), Vector2(7.7, 17)])
		_check("%s drives into the repair bay" % id, hud.service == "GARAGE" and v.damage.amount == 0.0,
			"at %s, button '%s'" % [data.to_station(0, v.global_position.x, v.global_position.z), hud.service])
		await _tap(hud._rects().service.get_center())
		_check("%s: the garage window opens" % id, game.service.visible and hud.blocked)
		var card: Rect2 = game.service.card.get_global_rect()
		var screen := Rect2(Vector2.ZERO, hud.size)
		_check("%s: the window is centred and shades the whole screen" % id,
			card.get_center().distance_to(screen.get_center()) < 4.0 and screen.encloses(card)
			and game.service.shade.size == screen.size, "card %s, shade %s" % [card, game.service.shade.size])
		_check("%s: says no repair is needed" % id, game.service.texts.effects.text.begins_with("No repair")
			and game.service.buttons.repair.disabled)
		game.service.buttons.cancel.pressed.emit()
		_check("%s: CLOSE closes it" % id, not game.service.visible and not hud.blocked)

		v.damage.amount = 0.45
		await _tap(hud._rects().service.get_center())
		var window: ServicePanel = game.service
		_check("%s: the window shows the damage" % id, window.texts.condition.text == "Condition 55%"
			and window.texts.effects.text.contains("45%"), window.texts.condition.text)
		var gas: Vector2 = hud._rects().throttle.get_center()
		await _tap(gas)
		_check("%s: driving controls are off under the window" % id, not Input.is_action_pressed("throttle"))
		window.buttons.repair.pressed.emit()
		_check("%s: REPAIR asks first" % id, v.damage.amount == 0.45 and window.buttons.repair.text == "CONFIRM")
		window.buttons.cancel.pressed.emit()
		_check("%s: CANCEL keeps the damage" % id, v.damage.amount == 0.45 and window.visible)
		window.buttons.repair.pressed.emit()
		window.buttons.repair.pressed.emit()
		_check("%s: CONFIRM repairs and saves" % id, v.damage.amount == 0.0
			and SaveGame._read(SaveGame.PATH).vehicles[id].damage == 0.0 and window.buttons.repair.disabled)
		game._back()
		_check("%s: Back closes the window, not the game" % id, not window.visible and is_instance_valid(game))

	# The real Button widgets answer a touch.
	game.vehicles[game.active].damage.amount = 0.2
	await _tap(hud._rects().service.get_center())
	var button: Button = game.service.buttons.cancel
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = button.get_global_rect().get_center()
		event.pressed = down
		root.push_input(event)
		await process_frame
	_check("a press on CLOSE closes the window", not game.service.visible)

	var v: Node3D = game.vehicles[game.active]
	v.tank.level = 0.2
	await _put(0, -200.0, -2.0)
	_check("low fuel shows the way to a station", hud.hint.begins_with("Fuel station") and hud.hint.ends_with("ahead"),
		hud.hint)
	v.tank.level = 0.9
	await _wait(0.5)
	_check("no hint with plenty of fuel", hud.hint == "")
	game.free()
	SaveGame.wipe()
	print("RESULT failures=%d" % failures)
	quit(1 if failures > 0 else 0)
