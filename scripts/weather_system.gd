class_name WeatherSystem
extends Node3D
## Sunny, rain, snow and fog. Each state tunes fog, sun strength, ground tint,
## road grip and ambience. Changes are blended over time, not switched abruptly.

enum Kind { SUNNY, RAIN, SNOW, FOG }

signal changed(kind: int)

const KIND_NAMES := ["Sunny", "Rain", "Snow", "Fog"]
const FOG_DENSITY := [0.0006, 0.0028, 0.0035, 0.016]
const SUN_MULT := [1.0, 0.45, 0.6, 0.5]
const DARKNESS := [0.0, 0.45, 0.3, 0.3]
const AMBIENCE := [0.0, 0.8, 0.2, 0.1]

var kind: int = Kind.SUNNY
var follow: Node3D
var ground_snow := [0.0, 0.0, 1.0, 0.0]
var ground_dim := [1.0, 0.72, 1.0, 0.9]
var road_roughness := [0.85, 0.2, 0.9, 0.8]

var _env: Environment
var _world: WorldBuilder
var _snow_amount := 0.0
var _dim := 1.0
var _road: StandardMaterial3D
var _rain: GPUParticles3D
var _snow: GPUParticles3D
var _ambience: AmbienceSound
var _sun_mult := 1.0


func setup(env: Environment, world: WorldBuilder, road: StandardMaterial3D, follow_node: Node3D) -> void:
	_env = env
	_world = world
	_road = road
	follow = follow_node

	_rain = _make_rain()
	add_child(_rain)
	_snow = _make_snow()
	add_child(_snow)
	_ambience = AmbienceSound.new()
	add_child(_ambience)

	_env.fog_density = FOG_DENSITY[kind]
	_snow_amount = ground_snow[kind]
	_dim = ground_dim[kind]
	_world.set_ground(_snow_amount, _dim)
	_road.roughness = road_roughness[kind]
	_sun_mult = SUN_MULT[kind]
	_ambience.intensity = AMBIENCE[kind]
	_rain.emitting = kind == Kind.RAIN
	_snow.emitting = kind == Kind.SNOW


func _process(delta: float) -> void:
	if follow != null:
		_rain.global_position = follow.global_position + Vector3(0.0, 12.0, 0.0)
		_snow.global_position = follow.global_position + Vector3(0.0, 14.0, 0.0)

	var k := clampf(delta * 0.8, 0.0, 1.0)
	_env.fog_density = lerpf(_env.fog_density, FOG_DENSITY[kind], k)
	_snow_amount = lerpf(_snow_amount, ground_snow[kind], k)
	_dim = lerpf(_dim, ground_dim[kind], k)
	_world.set_ground(_snow_amount, _dim)
	_road.roughness = lerpf(_road.roughness, road_roughness[kind], k)
	_sun_mult = lerpf(_sun_mult, SUN_MULT[kind], k)
	_ambience.intensity = lerpf(_ambience.intensity, AMBIENCE[kind], k)


func set_particle_ratio(ratio: float) -> void:
	_rain.amount = int(600 * ratio)
	_snow.amount = int(400 * ratio)


func cycle() -> void:
	kind = (kind + 1) % KIND_NAMES.size()
	_rain.emitting = kind == Kind.RAIN
	_snow.emitting = kind == Kind.SNOW
	changed.emit(kind)


func kind_name() -> String:
	return KIND_NAMES[kind]


func light_multiplier() -> float:
	return _sun_mult


func darkness() -> float:
	return DARKNESS[kind]


func _make_rain() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 600
	p.lifetime = 1.0
	p.visibility_aabb = AABB(Vector3(-40.0, -20.0, -40.0), Vector3(80.0, 40.0, 80.0))

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(30.0, 0.5, 30.0)
	pm.direction = Vector3(0.0, -1.0, 0.0)
	pm.spread = 2.0
	pm.initial_velocity_min = 11.0
	pm.initial_velocity_max = 13.0
	pm.gravity = Vector3.ZERO
	p.process_material = pm

	var streak := BoxMesh.new()
	streak.size = Vector3(0.03, 0.5, 0.03)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.75, 0.8, 0.9, 0.45)
	streak.material = mat
	p.draw_pass_1 = streak
	return p


func _make_snow() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 400
	p.lifetime = 6.0
	p.visibility_aabb = AABB(Vector3(-40.0, -20.0, -40.0), Vector3(80.0, 40.0, 80.0))

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(30.0, 0.5, 30.0)
	pm.direction = Vector3(0.0, -1.0, 0.0)
	pm.spread = 25.0
	pm.initial_velocity_min = 1.2
	pm.initial_velocity_max = 2.0
	pm.gravity = Vector3.ZERO
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.6
	p.process_material = pm

	var flake := SphereMesh.new()
	flake.radius = 0.05
	flake.height = 0.1
	flake.radial_segments = 4
	flake.rings = 2
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.95, 0.97, 1.0)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flake.material = mat
	p.draw_pass_1 = flake
	return p
