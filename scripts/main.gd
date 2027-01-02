extends Node3D
## Bootstraps the free-roam driving world. Everything is created in code so the
## project needs no hand-edited scene files.

var sun: DirectionalLight3D
var env: Environment
var world: WorldBuilder
var weather: WeatherSystem
var day_night: DayNightCycle
var camera: CameraRig
var hud: HUD
var vehicles: Array = []      # the sedan, the motorcycle, and the chosen model
var vehicle_ids: Array = []   # catalogue id of each
var turn_signal := 0          # -1 left, 1 right
var lights_choice := -1       # the driver's headlight switch; -1 = by daylight
var _blink := 0.0             # seconds into the flasher's cycle
var _turned := false          # steered the signalled way: cancel on the way back
var active := 0
var quality := 0
var stats: DriveStats
var service: ServicePanel
var earnings := DriveEarnings.new()
var _hud_wait := 0.0
var _save_wait := AUTOSAVE_EVERY
var _started := false

const AUTOSAVE_EVERY := 15.0     # seconds


func _ready() -> void:
	Engine.max_fps = 60
	_setup_input_map()
	Profile.apply_audio()

	env = Environment.new()
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	sun = DirectionalLight3D.new()
	sun.shadow_enabled = false  # only the HIGH preset turns shadows on
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 45.0
	add_child(sun)

	world = WorldBuilder.new()
	add_child(world)
	world.build()
	var saved: Dictionary = SaveGame.data().world
	var resume := _saved_position()
	world.update(resume if saved.has_position else Vector3(2.5, 0.0, 100.0))

	var car := Car.new()
	car.position = Vector3(2.5, 0.9, 100.0)    # right-hand lane, heading north
	add_child(car)
	vehicles.append(car)

	var bike := Motorcycle.new()
	bike.position = Vector3(2.5, 0.1, 108.0)
	add_child(bike)
	vehicles.append(bike)
	vehicle_ids = ["sedan", "motorcycle"]

	# Only the model chosen in the garage is loaded, to spare the phone's memory.
	var wanted: String = VehicleCatalog.ids()[Profile.selected_vehicle()]
	if not wanted in vehicle_ids:
		_add_pack_vehicle(wanted)

	for i in vehicles.size():
		vehicles[i].damage.amount = SaveGame.data().vehicles[vehicle_ids[i]].damage
		vehicles[i].damage.hit.connect(_on_damage)
		vehicles[i].tank.level = SaveGame.data().vehicles[vehicle_ids[i]].fuel
		vehicles[i].tank.ran_out.connect(func() -> void: save_progress.call_deferred())

	camera = CameraRig.new()
	camera.near = 0.2
	camera.far = 1800.0
	add_child(camera)
	camera.current = true

	weather = WeatherSystem.new()
	add_child(weather)
	weather.setup(env, world)

	day_night = DayNightCycle.new()
	add_child(day_night)
	day_night.lighting_changed.connect(world.set_lighting)
	day_night.sun_changed.connect(world.set_sun)
	day_night.setup(env, sun)
	day_night.night_changed.connect(_on_night_changed)

	var layer := CanvasLayer.new()
	add_child(layer)
	hud = HUD.new()
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(hud)
	hud.tapped.connect(_on_tap)
	service = ServicePanel.new()
	layer.add_child(service)
	service.repair_confirmed.connect(_repair)
	service.closed.connect(func() -> void: hud.blocked = false)

	# Start in the vehicle chosen in the garage; the others stay parked.
	var chosen: int = vehicle_ids.find(wanted)
	for i in vehicles.size():
		if i != chosen:
			_park(vehicles[i])
	camera.first_person = SaveGame.data().settings.first_person
	_activate(chosen)
	if saved.has_position:
		day_night.hour = saved.hour
		day_night.refresh()
		weather.restore(saved.weather)
		_place_saved(vehicles[chosen])
	stats = DriveStats.new()
	stats.game = self
	add_child(stats)
	_apply_quality(GraphicsSettings.load_level())
	_apply_transmission()
	_started = true



## Android's Back button (or Escape) returns to the main menu. Leaving the app
## saves at once: Android may kill it later without another word.
func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			_back()
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_CLOSE_REQUEST:
			save_progress()


func _add_pack_vehicle(id: String) -> void:
	var info := VehicleCatalog.info(VehicleCatalog.ids().find(id))
	var v: Node3D
	if VehicleCatalog.is_bike(id):
		var bike := Motorcycle.new()
		bike.pack = PackModel.new(id)
		bike.display_name = info.name
		bike.position = Vector3(2.5, 0.1, 116.0)
		v = bike
	else:
		var car := Car.new()
		car.pack = PackModel.new(id)
		car.display_name = info.name
		car.position = Vector3(2.5, 0.9, 124.0)
		v = car
	add_child(v)
	vehicles.append(v)
	vehicle_ids.append(id)


## Tells the vehicles about the road: grip, and for bikes, road or open ground.
func _read_surfaces() -> void:
	for v in vehicles:
		v.surface_grip = weather.grip()
		var road := world.data.road_info(v.global_position.x, v.global_position.z)
		v.on_road = road.dist <= road.half + 2.0


## Puts the current drive into the save and writes it. Purchases, refuelling,
## repairs and missions must call this too when those systems are added.
func save_progress() -> void:
	if not _started:
		return
	_save_wait = AUTOSAVE_EVERY
	stats.flush()
	var d := SaveGame.data()
	var v: Node3D = vehicles[active]
	var id: String = vehicle_ids[active]
	var at := v.global_position
	var turn := v.global_basis.get_rotation_quaternion()
	d.selected_vehicle = id
	for i in vehicles.size():
		d.vehicles[vehicle_ids[i]].damage = vehicles[i].damage.amount
		d.vehicles[vehicle_ids[i]].fuel = vehicles[i].tank.level
	d.settings.first_person = camera.first_person
	d.world.hour = day_night.hour
	d.world.weather = weather.kind
	if at.is_finite() and turn.is_finite():
		d.world.has_position = true
		d.world.vehicle = id
		d.world.position = [at.x, at.y, at.z]
		d.world.rotation = [turn.x, turn.y, turn.z, turn.w]
	SaveGame.commit()


## Shows REFUEL beside a pump, GARAGE inside the repair bay, or a tow when the
## tank is empty somewhere else.
func _offer_services(v: Node3D) -> void:
	var slow: bool = v.get_speed_kmh() < 5.0
	var zone := world.data.station_zone(v.global_position.x, v.global_position.z)
	var label := ""
	if slow and zone == "pump":
		label = _fuel_offer(v).label
	elif slow and zone == "bay":
		label = "GARAGE"
	hud.service = label
	hud.tow_offered = v.tank.is_empty() and slow and zone != "pump"


## What the pump sells this vehicle right now: {label, litres, cost}. Short of
## money it sells what can be paid for. With none at all and an almost empty
## tank it gives a little, so that no one is ever stranded.
func _fuel_offer(v: Node3D) -> Dictionary:
	var missing: float = v.tank.config.litres - v.tank.litres()
	if missing < 0.5:
		return {"label": "TANK FULL", "litres": 0.0, "cost": 0}
	var cash := Wallet.balance()
	var litres := missing
	if Wallet.fuel_cost(litres) > cash:
		litres = cash / Wallet.FUEL_PRICE
	if litres > 0.0:
		var cost := mini(Wallet.fuel_cost(litres), cash)
		return {"label": "REFUEL  %d L  ·  %s" % [ceili(litres), Wallet.text(cost)], "litres": litres, "cost": cost}
	if v.tank.level < 0.1:
		return {"label": "EMERGENCY FUEL · FREE", "litres": (0.15 - v.tank.level) * v.tank.config.litres, "cost": 0}
	return {"label": "NO CASH", "litres": 0.0, "cost": 0}


func _use_station() -> void:
	var v = vehicles[active]
	if v.get_speed_kmh() >= 5.0:
		return
	match world.data.station_zone(v.global_position.x, v.global_position.z):
		"pump":
			var offer := _fuel_offer(v)
			if offer.litres <= 0.0 or not Wallet.spend(offer.cost):
				return
			v.tank.level = minf(v.tank.level + offer.litres / v.tank.config.litres, 1.0)
			hud.speedometer.set_fuel(v.tank.level)
			hud.cash = Wallet.balance()
			save_progress()
		"bay":
			for action in HUD.HOLD_ACTIONS:
				Input.action_release(action)
			v.hold_still = true
			hud.blocked = true
			service.open(v.display_name, v.damage.amount, Wallet.repair_cost(v.damage.amount), Wallet.balance())


func _repair() -> void:
	var damage: VehicleDamage = vehicles[active].damage
	if not Wallet.spend(Wallet.repair_cost(damage.amount)):
		return
	damage.amount = 0.0
	hud.cash = Wallet.balance()
	_hud_wait = 0.0
	save_progress()


## Back closes the garage window first, and otherwise leaves for the menu.
func _back() -> void:
	if service.visible:
		service.cancel()
	else:
		to_menu()


## An empty vehicle is taken to the pumps of the nearest station.
func _tow() -> void:
	var v = vehicles[active]
	if not v.tank.is_empty():
		return
	var i := world.data.nearest_station(v.global_position.x, v.global_position.z)
	if i < 0:
		return
	var spot := world.data.from_station(i, -11.0, 7.0)
	var at := Vector3(spot.x, 0.0, spot.y)
	world.update(at)
	at.y = world.height_at(at.x, at.z) + (0.9 if v is Car else 0.15)
	var along := world.data.station_x[i]
	v.set_controlled(false)
	v.global_transform = Transform3D(Basis(Vector3.UP, atan2(-along.x, -along.y)), at)
	if v is Car:
		v.linear_velocity = Vector3.ZERO
		v.angular_velocity = Vector3.ZERO
	v.set_controlled(true)
	v.hold_still = true
	camera.snap()
	hud.tow_offered = false
	save_progress()


## "Fuel 1.2 km, left" once the tank is getting low.
func _station_hint(v: Node3D) -> String:
	if v.tank.level > 0.25:
		return ""
	var i := world.data.nearest_station(v.global_position.x, v.global_position.z)
	if i < 0:
		return ""
	var spot := world.data.from_station(i, 0.0, 10.0)
	var to := Vector3(spot.x, v.global_position.y, spot.y) - v.global_position
	if to.length() < 40.0:
		return ""
	var local: Vector3 = v.global_basis.inverse() * to
	var angle := atan2(local.x, -local.z)          # positive = right
	var way := "ahead" if absf(angle) < 0.8 else ("behind" if absf(angle) > 2.3 else ("right" if angle > 0.0 else "left"))
	var far := "%d m" % (roundi(to.length() / 50.0) * 50) if to.length() < 950.0 else "%.1f km" % (to.length() / 1000.0)
	return "Fuel station %s, %s" % [far, way]


## A crash is saved at once and shown in the information panel.
func _on_damage(_added: float) -> void:
	_hud_wait = 0.0
	save_progress.call_deferred()


## The saved position, kept inside the map whatever the file says.
func _saved_position() -> Vector3:
	var p: Array = SaveGame.data().world.position
	if p.size() != 3:
		return Vector3(2.5, 0.9, 100.0)
	var limit := WorldData.HALF - 50.0
	return Vector3(clampf(float(p[0]), -limit, limit), float(p[1]), clampf(float(p[2]), -limit, limit))


func _place_saved(v: Node3D) -> void:
	var d: Dictionary = SaveGame.data().world
	var at := _saved_position()
	var r: Array = d.rotation
	var turn := Quaternion.IDENTITY
	if r.size() == 4:
		turn = Quaternion(float(r[0]), float(r[1]), float(r[2]), float(r[3]))
	turn = turn.normalized() if turn.length_squared() > 0.01 else Quaternion.IDENTITY
	var basis := Basis(turn)
	var same: bool = d.vehicle == vehicle_ids[active]
	# A vehicle saved on its side, or a different one picked in the garage,
	# is stood upright on the ground facing the same way.
	if not same or basis.y.y < 0.5:
		var forward := -basis.z
		basis = Basis(Vector3.UP, atan2(-forward.x, -forward.z))
		at.y = world.height_at(at.x, at.z) + (0.9 if v is Car else 0.15)
	at.y = maxf(at.y, world.height_at(at.x, at.z) + (0.3 if v is Car else 0.0))
	v.global_transform = Transform3D(basis, at)
	v.hold_still = true
	camera.snap()


func to_menu() -> void:
	for action in HUD.HOLD_ACTIONS:
		Input.action_release(action)
	save_progress()
	get_tree().change_scene_to_file.call_deferred("res://scenes/MainMenu.tscn")


func _process(delta: float) -> void:
	_save_wait -= delta
	if _save_wait <= 0.0:
		save_progress()
	day_night.weather_mult = weather.light_multiplier()
	day_night.weather_darkness = weather.darkness()
	var v = vehicles[active]
	_offer_services(v)
	hud.speedometer.follow(v.get_speed_kmh(), delta)    # every frame, for smooth figures
	hud.speedometer.set_fuel(v.tank.level)
	_update_instruments(delta)
	if not hud.shows_gear(v.gearbox):
		hud.update_gear(v.gearbox)    # a shift is shown at once
	_hud_wait -= delta
	if _hud_wait > 0.0:
		return
	_hud_wait = 0.1
	# Safety net: put a vehicle back if it ever ends up under the ground.
	var ground := world.height_at(v.global_position.x, v.global_position.z)
	# The bike is checked more tightly: it must never ride inside a hillside.
	if v.global_position.y < ground - (3.0 if v is Car else 1.5):
		v.global_position.y = ground + 1.0
		v.damage.reset()
	_read_surfaces()
	# Morning mist over the forest and lake; thicker fog there on foggy days.
	var area := world.data.region(v.global_position.x, v.global_position.z)
	var damp := area == "Forest" or area == "Lake"
	var morning := clampf(1.0 - absf(day_night.hour - 6.8) / 2.2, 0.0, 1.0)
	weather.mist = (0.007 * morning + (0.007 if weather.kind == WeatherSystem.Kind.FOG else 0.0)) if damp else 0.0
	var label: String = v.display_name
	if v.damage.amount > 0.0:
		label += " %d%%" % v.damage.condition_percent()
	hud.update_info(
		label,
		weather.kind_name(),
		day_night.clock_text(),
		"1st person" if camera.first_person else "3rd person",
		world.data.region(v.global_position.x, v.global_position.z))
	hud.update_gear(v.gearbox)
	hud.hint = _station_hint(v)
	var road: Dictionary = world.data.road_info(v.global_position.x, v.global_position.z)
	earnings.feed(v.global_position, v.get_speed_kmh(), road.dist <= road.half + 1.0)
	hud.cash = Wallet.balance()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_back()
	if service.visible:
		return
	for action in HUD.TAP_ACTIONS:
		if event.is_action_pressed(action):
			_on_tap(action)


func _on_tap(action: String) -> void:
	match action:
		"camera_toggle":
			camera.first_person = not camera.first_person
			vehicles[active].set_first_person(camera.first_person)
		"weather_cycle":
			weather.cycle()
		"time_skip":
			day_night.next_preset()
		"quality_cycle":
			_apply_quality((quality + 1) % 3)
			GraphicsSettings.save_level(quality)
		"tow":
			_tow()
		"service":
			_use_station()
		"transmission_toggle":
			Profile.set_manual_gears(not Profile.manual_gears())
			_apply_transmission()
		"turn_left":
			_signal(-1)
		"turn_right":
			_signal(1)
		"lights":
			lights_choice = 0 if headlights_wanted() else 1
			_refresh_lights()
		"gear_up":
			if vehicles[active].gearbox.manual:
				vehicles[active].gearbox.shift_up()
				_hud_wait = 0.0
		"gear_down":
			if vehicles[active].gearbox.manual:
				vehicles[active].gearbox.shift_down(vehicles[active].get_speed_kmh() / 3.6)
				_hud_wait = 0.0
		"switch_vehicle":
			_switch_vehicle((active + 1) % vehicles.size())
			save_progress()


func headlights_wanted() -> bool:
	return day_night.is_night if lights_choice < 0 else lights_choice == 1


## What the warning lamps show, all read from the vehicle itself.
func lamp_state(v: Node3D) -> Dictionary:
	var lit := turn_signal != 0 and _blink < 0.4
	return {"low": v.tank.level <= FuelTank.LOW, "lights": v.headlights_on(),
		"left": lit and turn_signal < 0, "right": lit and turn_signal > 0,
		"handbrake": v.handbrake_on, "damage": v.damage.amount >= 0.25}


func _signal(way: int) -> void:
	turn_signal = 0 if turn_signal == way else way
	_blink = 0.0          # lights at once
	_turned = false


## Feeds the lamps and, from the driver's seat, the instruments.
func _update_instruments(delta: float) -> void:
	_blink = fmod(_blink + delta, 0.7)
	var v = vehicles[active]
	var steer := Input.get_action_strength("steer_right") - Input.get_action_strength("steer_left")
	if turn_signal != 0 and steer * turn_signal > 0.5:
		_turned = true
	elif _turned and absf(steer) < 0.1:
		turn_signal = 0
		_turned = false
	var lit := lamp_state(v)
	hud.show_lamps(lit.left, lit.right, lit.lights)
	if camera.first_person and v.cluster != null:
		v.cluster.show_state(hud.speedometer.shown, v.tank.level, v.gearbox.gear_label(), lit)


func _apply_transmission() -> void:
	var manual := Profile.manual_gears()
	for v in vehicles:
		v.gearbox.manual = manual
	hud.manual = manual
	_hud_wait = 0.0


func _apply_quality(level: int) -> void:
	quality = level
	get_viewport().scaling_3d_scale = GraphicsSettings.SCALE[level]
	world.set_detail_range(GraphicsSettings.DETAIL_RANGE[level])
	weather.set_particle_ratio(GraphicsSettings.PARTICLES[level])
	for v in vehicles:
		v.set_headlight_count(GraphicsSettings.HEADLIGHTS[level])
	camera.far = GraphicsSettings.VIEW[level]
	world.set_lite(level == 0)
	sun.shadow_enabled = GraphicsSettings.SHADOWS[level]
	hud.quality_name = GraphicsSettings.NAMES[level]
	_refresh_lights()


func _on_night_changed(_is_night: bool) -> void:
	lights_choice = -1
	_refresh_lights()


## Swaps vehicles where you are, so the other one is never left kilometres away.
func _switch_vehicle(index: int) -> void:
	var old = vehicles[active]
	var next = vehicles[index]
	var forward: Vector3 = -old.global_transform.basis.z
	var yaw := atan2(-forward.x, -forward.z)
	var pos: Vector3 = old.global_position
	pos.y = world.height_at(pos.x, pos.z) + (0.9 if next is Car else 0.15)
	_park(old)
	next.process_mode = Node.PROCESS_MODE_INHERIT
	next.visible = true
	next.global_transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	if next is Car:
		next.linear_velocity = Vector3.ZERO
		next.angular_velocity = Vector3.ZERO
	_activate(index)
	hud.speedometer.snap(next.get_speed_kmh())
	_hud_wait = 0.0


func _park(v: Node3D) -> void:
	v.set_controlled(false)
	v.set_headlights(false)
	v.visible = false
	v.process_mode = Node.PROCESS_MODE_DISABLED


func _activate(index: int) -> void:
	active = index
	turn_signal = 0
	var v = vehicles[active]
	v.set_controlled(true)
	v.set_first_person(camera.first_person)
	camera.fp_anchor = v.fp_marker
	camera.tp_anchor = v.tp_marker
	camera.look_node = v
	camera.near = 0.08 if v.pack != null else 0.2    # cockpits sit close to the eye
	world.focus = v
	camera.snap()
	_refresh_lights()


func _refresh_lights() -> void:
	for i in vehicles.size():
		vehicles[i].set_headlights(i == active and headlights_wanted())


func _setup_input_map() -> void:
	_bind("throttle", [KEY_W, KEY_UP])
	_bind("brake", [KEY_S, KEY_DOWN])
	_bind("steer_left", [KEY_A, KEY_LEFT])
	_bind("steer_right", [KEY_D, KEY_RIGHT])
	_bind("handbrake", [KEY_SPACE])
	_bind("turn_left", [KEY_Q])
	_bind("turn_right", [KEY_E])
	_bind("lights", [KEY_L])
	_bind("camera_toggle", [KEY_C])
	_bind("weather_cycle", [KEY_R])
	_bind("time_skip", [KEY_T])
	_bind("switch_vehicle", [KEY_V])
	_bind("quality_cycle", [KEY_G])
	_bind("gear_up", [KEY_E])
	_bind("gear_down", [KEY_Q])
	_bind("transmission_toggle", [KEY_M])


func _bind(action: String, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for key in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		InputMap.action_add_event(action, ev)
