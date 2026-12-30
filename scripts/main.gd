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
var vehicles: Array = []
var active := 0
var quality := 0
var stats: DriveStats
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

	for i in vehicles.size():
		vehicles[i].damage.amount = SaveGame.data().vehicles[VehicleCatalog.ids()[i]].damage
		vehicles[i].damage.hit.connect(_on_damage)
		vehicles[i].tank.level = SaveGame.data().vehicles[VehicleCatalog.ids()[i]].fuel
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

	# Start in the vehicle chosen in the garage; the other stays parked.
	var chosen := Profile.selected_vehicle()
	_park(vehicles[1 - chosen])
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
			to_menu()
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_CLOSE_REQUEST:
			save_progress()


## Tells the motorcycle whether its tyres are on a road or on open ground.
func _read_bike_surface() -> void:
	var bike: Motorcycle = vehicles[1]
	var road := world.data.road_info(bike.global_position.x, bike.global_position.z)
	bike.on_road = road.dist <= road.half + 2.0
	bike.surface_grip = weather.grip()


## Puts the current drive into the save and writes it. Purchases, refuelling,
## repairs and missions must call this too when those systems are added.
func save_progress() -> void:
	if not _started:
		return
	_save_wait = AUTOSAVE_EVERY
	stats.flush()
	var d := SaveGame.data()
	var v: Node3D = vehicles[active]
	var id: String = VehicleCatalog.ids()[active]
	var at := v.global_position
	var turn := v.global_basis.get_rotation_quaternion()
	d.selected_vehicle = id
	for i in vehicles.size():
		d.vehicles[VehicleCatalog.ids()[i]].damage = vehicles[i].damage.amount
		d.vehicles[VehicleCatalog.ids()[i]].fuel = vehicles[i].tank.level
	d.settings.first_person = camera.first_person
	d.world.hour = day_night.hour
	d.world.weather = weather.kind
	if at.is_finite() and turn.is_finite():
		d.world.has_position = true
		d.world.vehicle = id
		d.world.position = [at.x, at.y, at.z]
		d.world.rotation = [turn.x, turn.y, turn.z, turn.w]
	SaveGame.commit()


## Temporary, until there are fuel stations: an empty vehicle is taken to the
## nearest road and filled up. Damage stays.
func _tow() -> void:
	var v = vehicles[active]
	if not v.tank.is_empty():
		return
	var spot := _nearest_road(v.global_position)
	var at: Vector3 = spot.position
	world.update(at)
	at.y = world.height_at(at.x, at.z) + (0.9 if v is Car else 0.15)
	v.set_controlled(false)
	v.global_transform = Transform3D(Basis(Vector3.UP, spot.yaw), at)
	if v is Car:
		v.linear_velocity = Vector3.ZERO
		v.angular_velocity = Vector3.ZERO
	v.tank.refill()
	v.set_controlled(true)
	v.hold_still = true
	camera.snap()
	hud.tow_offered = false
	hud.speedometer.set_fuel(1.0)
	save_progress()


## The closest point of any road, in its right-hand lane, facing along it.
func _nearest_road(from: Vector3) -> Dictionary:
	var best := INF
	var out := {"position": Vector3(2.5, 0.0, 100.0), "yaw": 0.0}
	for road in world.data.points:
		for i in road.size() - 1:
			var a: Vector3 = road[i]
			var away := Vector2(a.x - from.x, a.z - from.z).length_squared()
			if away < best:
				var along: Vector3 = road[i + 1] - a
				along.y = 0.0
				along = along.normalized()
				best = away
				out = {"position": a + along.cross(Vector3.UP) * 2.5, "yaw": atan2(-along.x, -along.z)}
	return out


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
	var same: bool = d.vehicle == VehicleCatalog.ids()[active]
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
	hud.speedometer.follow(v.get_speed_kmh(), delta)    # every frame, for smooth figures
	hud.speedometer.set_fuel(v.tank.level)
	hud.tow_offered = v.tank.is_empty() and v.get_speed_kmh() < 5.0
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
	vehicles[0].surface_grip = weather.grip()
	_read_bike_surface()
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


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		to_menu()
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
		"transmission_toggle":
			Profile.set_manual_gears(not Profile.manual_gears())
			_apply_transmission()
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
	var v = vehicles[active]
	v.set_controlled(true)
	v.set_first_person(camera.first_person)
	camera.fp_anchor = v.fp_marker
	camera.tp_anchor = v.tp_marker
	camera.look_node = v
	world.focus = v
	camera.snap()
	_refresh_lights()


func _refresh_lights() -> void:
	for i in vehicles.size():
		vehicles[i].set_headlights(i == active and day_night.is_night)


func _setup_input_map() -> void:
	_bind("throttle", [KEY_W, KEY_UP])
	_bind("brake", [KEY_S, KEY_DOWN])
	_bind("steer_left", [KEY_A, KEY_LEFT])
	_bind("steer_right", [KEY_D, KEY_RIGHT])
	_bind("handbrake", [KEY_SPACE])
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
