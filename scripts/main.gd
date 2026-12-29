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
	world.update(Vector3(2.5, 0.0, 100.0))

	var car := Car.new()
	car.position = Vector3(2.5, 0.9, 100.0)    # right-hand lane, heading north
	add_child(car)
	vehicles.append(car)

	var bike := Motorcycle.new()
	bike.position = Vector3(2.5, 0.1, 108.0)
	add_child(bike)
	vehicles.append(bike)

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
	_activate(chosen)
	stats = DriveStats.new()
	stats.game = self
	add_child(stats)
	_apply_quality(GraphicsSettings.load_level())


## Android's Back button (or Escape) returns to the main menu.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		to_menu()


func to_menu() -> void:
	for action in HUD.HOLD_ACTIONS:
		Input.action_release(action)
	stats.flush()
	get_tree().change_scene_to_file.call_deferred("res://scenes/MainMenu.tscn")


func _process(delta: float) -> void:
	day_night.weather_mult = weather.light_multiplier()
	day_night.weather_darkness = weather.darkness()
	var v = vehicles[active]
	_hud_wait -= delta
	if _hud_wait > 0.0:
		return
	_hud_wait = 0.2
	# Safety net: put a vehicle back if it ever ends up under the ground.
	var ground := world.height_at(v.global_position.x, v.global_position.z)
	if v.global_position.y < ground - 3.0:
		v.global_position.y = ground + 1.0
	vehicles[0].surface_grip = weather.grip()
	# Morning mist over the forest and lake; thicker fog there on foggy days.
	var area := world.data.region(v.global_position.x, v.global_position.z)
	var damp := area == "Forest" or area == "Lake"
	var morning := clampf(1.0 - absf(day_night.hour - 6.8) / 2.2, 0.0, 1.0)
	weather.mist = (0.007 * morning + (0.007 if weather.kind == WeatherSystem.Kind.FOG else 0.0)) if damp else 0.0
	hud.update_info(
		v.get_speed_kmh(),
		v.display_name,
		weather.kind_name(),
		day_night.clock_text(),
		"1st person" if camera.first_person else "3rd person",
		world.data.region(v.global_position.x, v.global_position.z))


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
		"switch_vehicle":
			_switch_vehicle((active + 1) % vehicles.size())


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


func _bind(action: String, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for key in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		InputMap.action_add_event(action, ev)
