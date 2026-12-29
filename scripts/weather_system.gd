class_name WeatherSystem
extends Node3D
## Sunny, cloudy, rain, snow and fog. Each state tunes fog, sun strength, ground
## and road surface, grip and ambience. Changes are blended over time, not switched abruptly.

enum Kind { SUNNY, CLOUDY, RAIN, SNOW, FOG }

signal changed(kind: int)

const KIND_NAMES := ["Sunny", "Cloudy", "Rain", "Snow", "Fog"]
const FOG_DENSITY := [0.0006, 0.0011, 0.0028, 0.0035, 0.016]
const SUN_MULT := [1.0, 0.65, 0.45, 0.6, 0.5]
const DARKNESS := [0.0, 0.25, 0.45, 0.3, 0.3]
const AMBIENCE := [0.0, 0.05, 0.8, 0.2, 0.1]
const GRIP := [1.0, 1.0, 0.75, 0.55, 0.9]     # car tyre grip

var kind: int = Kind.SUNNY
var ground_snow := [0.0, 0.0, 0.0, 1.0, 0.0]
var ground_dim := [1.0, 0.93, 0.72, 1.0, 0.9]
var road_wet := [0.0, 0.0, 1.0, 0.15, 0.35]
var mist := 0.0               # extra local fog (forest and lake mornings)

var _env: Environment
var _world: WorldBuilder
var _snow_amount := 0.0
var _dim := 1.0
var _wet := 0.0
var _fog := 0.0
var _rain: MeshInstance3D
var _snow: MeshInstance3D
var _ambience: AmbienceSound
var _sun_mult := 1.0


func setup(env: Environment, world: WorldBuilder) -> void:
	_env = env
	_world = world

	_rain = _make_fall(700, Color(0.75, 0.8, 0.9, 0.45), 12.0, 0.0, Vector2(0.025, 0.55))
	add_child(_rain)
	_snow = _make_fall(600, Color(0.95, 0.97, 1.0, 0.9), 1.6, 0.6, Vector2(0.09, 0.09))
	add_child(_snow)
	_ambience = AmbienceSound.new()
	add_child(_ambience)

	_snap()


## Applies the current weather at once, without blending.
func _snap() -> void:
	_fog = FOG_DENSITY[kind]
	_env.fog_density = _fog
	_snow_amount = ground_snow[kind]
	_dim = ground_dim[kind]
	_world.set_ground(_snow_amount, _dim)
	_wet = road_wet[kind]
	_world.set_wet(_wet)
	_sun_mult = SUN_MULT[kind]
	_ambience.intensity = AMBIENCE[kind]
	_rain.visible = kind == Kind.RAIN
	_snow.visible = kind == Kind.SNOW


## Switches straight to a saved weather.
func restore(saved: int) -> void:
	kind = clampi(saved, 0, Kind.size() - 1)
	_snap()
	changed.emit(kind)


func _process(delta: float) -> void:
	var k := clampf(delta * 0.8, 0.0, 1.0)
	_fog = lerpf(_fog, FOG_DENSITY[kind] + mist, k)
	_env.fog_density = _fog
	_snow_amount = lerpf(_snow_amount, ground_snow[kind], k)
	_dim = lerpf(_dim, ground_dim[kind], k)
	_world.set_ground(_snow_amount, _dim)
	if absf(_wet - road_wet[kind]) > 0.005:
		_wet = lerpf(_wet, road_wet[kind], k)
		_world.set_wet(_wet)
	_sun_mult = lerpf(_sun_mult, SUN_MULT[kind], k)
	_ambience.intensity = lerpf(_ambience.intensity, AMBIENCE[kind], k)


func set_particle_ratio(ratio: float) -> void:
	_fill(_rain, ratio)
	_fill(_snow, ratio)


func cycle() -> void:
	kind = (kind + 1) % KIND_NAMES.size()
	_rain.visible = kind == Kind.RAIN
	_snow.visible = kind == Kind.SNOW
	changed.emit(kind)


func kind_name() -> String:
	return KIND_NAMES[kind]


func light_multiplier() -> float:
	return _sun_mult


func grip() -> float:
	return GRIP[kind]


func darkness() -> float:
	return DARKNESS[kind]


## `count` thin quads scattered in the wrapping box; the shader does the rest.
func _make_fall(count: int, tint: Color, speed: float, sway: float, drop: Vector2) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var material := ShaderMaterial.new()
	material.shader = preload("res://scripts/precipitation.gdshader")
	material.set_shader_parameter("tint", tint)
	material.set_shader_parameter("speed", speed)
	material.set_shader_parameter("sway", sway)
	material.set_shader_parameter("drop", drop)
	mi.material_override = material
	mi.custom_aabb = AABB(Vector3.ONE * -5000.0, Vector3.ONE * 10000.0)
	mi.set_meta("count", count)
	_fill(mi, 1.0)
	mi.visible = false
	return mi


func _fill(mi: MeshInstance3D, ratio: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	for n in int(int(mi.get_meta("count")) * ratio):
		var seed_pos := Vector3(rng.randf() * 40.0, rng.randf() * 14.0, rng.randf() * 40.0)
		for uv in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
			verts.append(seed_pos)
			uvs.append(uv)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mi.mesh = mesh
