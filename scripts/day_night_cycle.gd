class_name DayNightCycle
extends Node
## Moves the sun across the sky, tints sky, fog and ambient light, and reports
## when it becomes night so vehicles can switch on headlights.

signal night_changed(is_night: bool)
signal lighting_changed(sky_light: Color, night: float)
signal sun_changed(direction: Vector3, sun: Color, ambient: Color)

const DAY_TOP := Color(0.25, 0.5, 0.92)
const DAY_HORIZON := Color(0.72, 0.82, 0.92)
const NIGHT_TOP := Color(0.01, 0.02, 0.06)
const NIGHT_HORIZON := Color(0.05, 0.06, 0.1)
const DAY_AMBIENT := Color(0.55, 0.6, 0.66)
const NIGHT_AMBIENT := Color(0.34, 0.41, 0.62)
const TIMES := [6.5, 10.0, 14.0, 17.6, 22.0]    # dawn, morning, day, sunset, night
const OVERCAST := Color(0.5, 0.52, 0.55)

var hour := 10.0
var hours_per_second := 0.05     # 0.05 h/s = one full day every 8 minutes; 0 pauses
var weather_mult := 1.0          # set by main from WeatherSystem
var weather_darkness := 0.0      # set by main from WeatherSystem
var is_night := false

var _env: Environment
var _sun: DirectionalLight3D
var _sky: ShaderMaterial
var _last := Color(-1, -1, -1)
var _wait := 0.0


func setup(env: Environment, sun: DirectionalLight3D) -> void:
	_env = env
	_sun = sun
	_sky = ShaderMaterial.new()
	_sky.shader = preload("res://scripts/sky.gdshader")
	_sky.set_shader_parameter("noise", Textures.noise(256, -0.1, 1.1, 0.012, 5))
	var sky := Sky.new()
	sky.sky_material = _sky
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	env.sky = sky
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.fog_enabled = true
	env.fog_sky_affect = 0.15
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_apply()


func _process(delta: float) -> void:
	hour = fposmod(hour + delta * hours_per_second, 24.0)
	_wait -= delta
	if _wait <= 0.0:
		refresh()


## Re-lights the scene now. Doing this every frame rebuilds the sky and is slow.
func refresh() -> void:
	_wait = 0.25
	_apply()


func next_preset() -> void:
	var next: float = TIMES[0]
	for t in TIMES:
		if t > hour + 0.05:
			next = t
			break
	hour = next
	refresh()


func clock_text() -> String:
	var h := int(hour)
	var m := int((hour - h) * 60.0)
	return "%02d:%02d" % [h, m]


func _apply() -> void:
	# Sun pitch: -90 degrees points straight down at noon, 0 at 06:00, +90 at midnight.
	var theta := -(hour - 6.0) * 15.0
	var elev := -sin(deg_to_rad(theta))   # sun height, -1..1
	var daylight := smoothstep(-0.12, 0.2, elev)

	# After sunset the same light becomes a dim blue moon on the opposite side.
	var moon := elev < -0.04
	_sun.rotation_degrees = Vector3(theta + (180.0 if moon else 0.0), 35.0, 0.0)
	if moon:
		_sun.light_energy = 0.22 * smoothstep(0.04, 0.3, -elev) * weather_mult
		_sun.light_color = Color(0.55, 0.65, 1.0)
	else:
		_sun.light_energy = clampf(elev * 2.5 + 0.1, 0.0, 1.4) * weather_mult
		_sun.light_color = Color(1.0, 0.5, 0.24).lerp(Color(1.0, 0.97, 0.9), clampf(elev * 2.2, 0.0, 1.0))

	var top := NIGHT_TOP.lerp(DAY_TOP, daylight).lerp(OVERCAST, weather_darkness * 0.6)
	var horizon := NIGHT_HORIZON.lerp(DAY_HORIZON, daylight).lerp(OVERCAST, weather_darkness * 0.5)
	# Warm band on the horizon around sunrise and sunset.
	var dusk := clampf(1.0 - absf(elev - 0.08) / 0.3, 0.0, 1.0) * (1.0 - weather_darkness * 1.5)
	horizon = horizon.lerp(Color(1.0, 0.52, 0.24), dusk * 0.85)
	top = top.lerp(Color(0.34, 0.28, 0.55), dusk * 0.6)

	var clouds := clampf(0.35 + weather_darkness * 1.3, 0.0, 1.0)
	var key := Color(top.r + horizon.r, top.g + horizon.g + clouds, top.b + horizon.b)
	if absf(key.r - _last.r) + absf(key.g - _last.g) + absf(key.b - _last.b) > 0.01:
		_last = key
		_sky.set_shader_parameter("top_color", top)
		_sky.set_shader_parameter("horizon_color", horizon)
		_sky.set_shader_parameter("clouds", clouds)
		_sky.set_shader_parameter("daylight", daylight)
	_env.fog_light_color = horizon
	_env.ambient_light_color = NIGHT_AMBIENT.lerp(DAY_AMBIENT, daylight)
	_env.ambient_light_energy = 1.0

	# Matched to what the per-pixel renderer produces: sun over PI, ambient as is.
	var energy := _sun.light_energy / PI
	var direct := _sun.light_color.srgb_to_linear()
	sun_changed.emit(_sun.global_transform.basis.z, Color(direct.r * energy, direct.g * energy, direct.b * energy),
		_env.ambient_light_color)
	lighting_changed.emit(horizon, 1.0 - smoothstep(-0.05, 0.18, elev))

	var night_now := elev < 0.08
	if night_now != is_night:
		is_night = night_now
		night_changed.emit(is_night)
