extends SceneTree
## Earning by driving, what does not earn, prices, and that the balance is kept
## and can never go negative.

var failures := 0
var game: Node3D
var hud: HUD


func _initialize() -> void:
	_run.call_deferred()


func _check(label: String, ok: bool, detail := "") -> void:
	print("%s [economy] %s %s" % ["PASS" if ok else "FAIL", label, detail])
	if not ok:
		failures += 1


func _wait(seconds: float) -> void:
	for i in int(seconds * 60.0):
		await physics_frame
		await process_frame


func _fresh() -> void:
	SaveGame.wipe()


## Feeds a path to the earnings meter in 3 m steps, as driving at speed would.
func _drive(meter: DriveEarnings, path: Callable, metres: float, kmh := 60.0, on_road := true) -> int:
	var paid := 0
	for i in int(metres / 3.0) + 1:
		paid += meter.feed(path.call(i * 3.0), kmh, on_road)
	return paid


func _meter_tests() -> void:
	_fresh()
	_check("a new player starts with $500", Wallet.balance() == 500)
	SaveGame.commit()
	SaveGame.unload()
	_check("and is given it only once", Wallet.balance() == 500, str(Wallet.balance()))
	_check("spending more than there is is refused", not Wallet.spend(501) and Wallet.balance() == 500)
	_check("negative amounts are refused", not Wallet.spend(-50))
	Wallet.earn(-50)
	_check("and cannot be earned either", Wallet.balance() == 500)
	_check("all of it can be spent", Wallet.spend(500) and Wallet.balance() == 0 and not Wallet.spend(1))

	var straight := func(s: float) -> Vector3: return Vector3(s, 0.0, 5.0)
	_fresh()
	var paid := _drive(DriveEarnings.new(), straight, 2000.0)
	_check("2 km of road pays about $30", paid >= 27 and paid <= 31, "$%d" % paid)
	_check("and is counted as earned", SaveGame.data().player.earned == paid)
	SaveGame.commit()
	SaveGame.unload()
	var again := _drive(DriveEarnings.new(), func(s: float) -> Vector3: return Vector3(2000.0 - s, 0.0, 5.0), 1500.0)
	_check("reopening does not let the same road pay again", again <= 1, "$%d" % again)
	_check("only a limited trail is kept", SaveGame.data().player.trail.size() <= DriveEarnings.REMEMBERED)

	for radius in [8.0, 30.0, 120.0]:
		_fresh()
		var meter := DriveEarnings.new()
		var circle := func(s: float) -> Vector3: return Vector3(cos(s / radius), 0.0, sin(s / radius)) * radius + Vector3(7.0, 0.0, 9.0)
		var lap: float = TAU * radius
		var first := _drive(meter, circle, lap)
		var more := 0
		for i in int((lap + 3000.0) / 3.0):
			more += meter.feed(circle.call(lap + i * 3.0), 60.0, true)
		_check("circling (%d m radius) earns nothing after the first lap" % int(radius), more <= 1,
			"first $%d, then $%d" % [first, more])
	_fresh()
	var shuttle := func(s: float) -> Vector3: return Vector3(pingpong(s, 200.0), 0.0, 5.0)
	paid = _drive(DriveEarnings.new(), shuttle, 4000.0)
	_check("driving back and forth pays for the stretch once", paid <= 4, "$%d in 4 km" % paid)
	_fresh()
	_check("off the road earns nothing", _drive(DriveEarnings.new(), straight, 1000.0, 60.0, false) == 0)
	_fresh()
	_check("crawling earns nothing", _drive(DriveEarnings.new(), straight, 1000.0, 10.0) == 0)
	_fresh()
	paid = _drive(DriveEarnings.new(), func(s: float) -> Vector3: return Vector3(s * 100.0, 0.0, 5.0), 1000.0)
	_check("being moved across the map earns nothing", paid == 0, "$%d" % paid)


func _open() -> void:
	game = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	await _wait(2.0)
	hud = game.hud


## Stands the car at the first station's pump or bay.
func _put(u: float, d: float) -> Node3D:
	var data: WorldData = game.world.data
	var p := data.from_station(0, u, d)
	var at := Vector3(p.x, 0.0, p.y)
	game.world.update(at)
	at.y = data.height_at(p.x, p.y) + 0.9
	var car: Node3D = game.vehicles[0]
	var along := data.station_x[0]
	car.set_controlled(false)
	car.global_transform = Transform3D(Basis(Vector3.UP, atan2(-along.x, -along.y)), at)
	car.linear_velocity = Vector3.ZERO
	car.set_controlled(true)
	await _wait(1.5)
	return car


func _run() -> void:
	_meter_tests()
	_fresh()
	root.size = Vector2i(1520, 720)
	await _open()
	_check("the screen shows the cash", hud.cash == 500, str(hud.cash))

	# Real driving pays.
	var car: Node3D = game.vehicles[0]
	Input.action_press("throttle")
	await _wait(7.0)
	Input.action_release("throttle")
	await _wait(0.5)
	_check("driving in the game earns", Wallet.balance() > 500 and hud.cash == Wallet.balance(),
		"$%d, car at %s" % [Wallet.balance(), car.global_position])

	car = await _put(-9.0, 7.0)
	SaveGame.data().player.cash = 1000
	car.tank.level = 0.4
	await _wait(0.3)
	# 27 L are missing, or a fraction more after idling, which the label rounds up.
	_check("the pump shows litres and price", hud.service in ["REFUEL  27 L  ·  $41", "REFUEL  28 L  ·  $41"], hud.service)
	game._on_tap("service")
	await _wait(0.3)
	_check("refuelling charges that price", car.tank.level > 0.999 and Wallet.balance() == 959, "$%d" % Wallet.balance())
	_check("the purchase is saved at once", SaveGame._read(SaveGame.PATH).player.cash == 959)
	game._on_tap("service")
	_check("a second press charges nothing", Wallet.balance() == 959)

	SaveGame.data().player.cash = 15
	car.tank.level = 0.4
	await _wait(0.3)
	game._on_tap("service")
	_check("short of money, it sells what can be paid for", Wallet.balance() == 0
		and absf(car.tank.level - (0.4 + 10.0 / 45.0)) < 0.005, "tank %.3f, $%d" % [car.tank.level, Wallet.balance()])
	await _wait(0.3)
	var level: float = car.tank.level
	game._on_tap("service")
	_check("with no money the pump refuses", hud.service == "NO CASH" and car.tank.level == level, hud.service)
	car.tank.level = 0.0
	await _wait(0.3)
	_check("no money and empty: a little free fuel", hud.service == "EMERGENCY FUEL · FREE", hud.service)
	game._on_tap("service")
	await _wait(0.3)
	_check("which fills to 15% and no more", absf(car.tank.level - 0.15) < 0.005 and Wallet.balance() == 0
		and hud.service == "NO CASH", "tank %.3f" % car.tank.level)

	car = await _put(7.7, 17.0)
	SaveGame.data().player.cash = 100
	car.damage.amount = 0.35
	game._on_tap("service")
	var window: ServicePanel = game.service
	_check("an unaffordable repair is blocked", window.visible and window.buttons.repair.disabled
		and window.texts.cost.text.contains("$210") and window.texts.cost.text.contains("Not enough"),
		window.texts.cost.text)
	window.repair()
	window.repair()
	game._repair()
	_check("and nothing is taken", car.damage.amount == 0.35 and Wallet.balance() == 100)
	window.cancel()
	SaveGame.data().player.cash = 300
	game._on_tap("service")
	window.buttons.repair.pressed.emit()
	_check("repair asks before paying", Wallet.balance() == 300 and window.texts.cost.text.contains("$210"),
		window.texts.cost.text)
	window.buttons.repair.pressed.emit()
	window.buttons.repair.pressed.emit()
	game._repair()
	_check("repair is charged exactly once", car.damage.amount == 0.0 and Wallet.balance() == 90, "$%d" % Wallet.balance())
	_check("costs are never zero for real damage", Wallet.repair_cost(0.001) == 10 and Wallet.repair_cost(1.0) == 600)
	window.cancel()
	var spent: int = SaveGame.data().player.spent
	game.free()
	SaveGame.unload()
	await _open()
	_check("cash and totals survive reopening", Wallet.balance() == 90 and SaveGame.data().player.spent == spent
		and hud.cash == 90, "$%d" % Wallet.balance())
	game.free()
	SaveGame.data().player.cash = -40
	SaveGame.commit()
	SaveGame.unload()
	_check("a negative balance in a file is not accepted", Wallet.balance() == 0)
	SaveGame.wipe()
	print("RESULT failures=%d" % failures)
	quit(1 if failures > 0 else 0)
