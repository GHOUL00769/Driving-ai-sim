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


func _ready() -> void:
	Engine.max_fps = 60
	_setup_input_map()

	env = Environment.new()
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	sun = DirectionalLight3D.new()
	sun.shadow_enabled = false  # real-time shadows are too costly on low-end phones
	add_child(sun)

	world = WorldBuilder.new()
	add_child(world)
	world.build()

	var car := Car.new()
	car.position = Vector3(0.0, 1.5, WorldBuilder.RZ)
	car.rotation.y = PI * 0.5
	add_child(car)
	vehicles.append(car)

	var bike := Motorcycle.new()
	bike.position = Vector3(-WorldBuilder.RX, 0.05, 0.0)
	add_child(bike)
	vehicles.append(bike)

	camera = CameraRig.new()
	camera.far = 900.0
	add_child(camera)
	camera.current = true

	weather = WeatherSystem.new()
	add_child(weather)
	weather.setup(env, world.ground_material, world.road_material, camera)

	day_night = DayNightCycle.new()
	add_child(day_night)
	day_night.setup(env, sun)
	day_night.night_changed.connect(_on_night_changed)

	var layer := CanvasLayer.new()
	add_child(layer)
	hud = HUD.new()
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(hud)
	hud.tapped.connect(_on_tap)

	_switch_vehicle(0)


func _process(_delta: float) -> void:
	day_night.weather_mult = weather.light_multiplier()
	day_night.weather_darkness = weather.darkness()
	var v = vehicles[active]
	hud.update_info(
		v.get_speed_kmh(),
		v.display_name,
		weather.kind_name(),
		day_night.clock_text(),
		"1st person" if camera.first_person else "3rd person")


func _unhandled_input(event: InputEvent) -> void:
	for action in HUD.TAP_ACTIONS:
		if event.is_action_pressed(action):
			_on_tap(action)


func _on_tap(action: String) -> void:
	match action:
		"camera_toggle":
			camera.first_person = not camera.first_person
		"weather_cycle":
			weather.cycle()
		"time_skip":
			day_night.hour = fposmod(day_night.hour + 3.0, 24.0)
		"switch_vehicle":
			_switch_vehicle((active + 1) % vehicles.size())


func _on_night_changed(_is_night: bool) -> void:
	_refresh_lights()


func _switch_vehicle(index: int) -> void:
	active = index
	for i in vehicles.size():
		vehicles[i].set_controlled(i == active)
	var v = vehicles[active]
	camera.fp_anchor = v.fp_marker
	camera.tp_anchor = v.tp_marker
	camera.look_node = v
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


func _bind(action: String, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for key in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		InputMap.action_add_event(action, ev)
