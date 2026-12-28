class_name Car
extends VehicleBody3D
## Four-wheel car built entirely in code: rear-wheel drive, front steering,
## a speed-limited engine, handbrake and a procedural engine sound.

const ENGINE_FORCE := 1600.0    # force per driven wheel (N)
const BRAKE_FORCE := 40.0
const HANDBRAKE_FORCE := 40.0   # rear wheels only
const PARK_BRAKE := 8.0         # light brake when the car is not being driven
const MAX_STEER := 0.55         # radians at standstill
const MAX_SPEED := 38.0         # m/s (about 137 km/h)
const GRIP_NORMAL := 10.5
const GRIP_HANDBRAKE := 2.5

var display_name := "Sedan"
var fp_marker: Marker3D
var tp_marker: Marker3D
var engine_sound: EngineSound

var _controlled := false
var headlight_count := 2
var _lights_on := false
var _headlights: Array[SpotLight3D] = []
var _rear_wheels: Array[VehicleWheel3D] = []
var _rpm := 0.0
var _reversing := false
var _brake_was_down := false


func _ready() -> void:
	mass = 1200.0
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, -0.35, 0.0)
	_build_body()
	_build_wheels()
	_build_lights_and_markers()

	engine_sound = EngineSound.new()
	engine_sound.base_hz = 38.0
	engine_sound.enabled = false
	add_child(engine_sound)


func _physics_process(delta: float) -> void:
	var throttle := 0.0
	var brake_in := 0.0
	var steer_in := 0.0
	var hand := 0.0
	if _controlled:
		throttle = Input.get_action_strength("throttle")
		brake_in = Input.get_action_strength("brake")
		steer_in = Input.get_action_strength("steer_left") - Input.get_action_strength("steer_right")
		hand = Input.get_action_strength("handbrake")

	var speed := linear_velocity.length()
	var forward_speed := linear_velocity.dot(-global_transform.basis.z)

	# BRAKE stops the car. To reverse, release it and press it again once stopped.
	var brake_down := brake_in > 0.0
	if brake_down and not _brake_was_down and forward_speed < 0.5:
		_reversing = true
	elif not brake_down:
		_reversing = false
	_brake_was_down = brake_down

	# VehicleBody3D pushes toward +Z for a positive force, and this car faces -Z,
	# so driving forward needs a negative force. Brakes only act at zero force.
	var drive := 0.0
	var braking := 0.0 if _controlled else PARK_BRAKE
	if hand > 0.0:
		pass
	elif _reversing:
		drive = ENGINE_FORCE * 0.5 * brake_in
	elif brake_down:
		braking = BRAKE_FORCE * brake_in
	else:
		var limiter := clampf(1.0 - speed / MAX_SPEED, 0.0, 1.0)
		drive = -ENGINE_FORCE * throttle * limiter
	engine_force = drive
	brake = braking

	for wheel in _rear_wheels:
		wheel.wheel_friction_slip = lerpf(GRIP_NORMAL, GRIP_HANDBRAKE, hand)
		if hand > 0.0:
			wheel.brake = HANDBRAKE_FORCE * hand

	var steer_limit := MAX_STEER / (1.0 + speed * 0.05)
	steering = lerpf(steering, steer_in * steer_limit, clampf(delta * 8.0, 0.0, 1.0))

	var rpm_target := clampf(throttle * 0.7 + speed / MAX_SPEED * 0.3, 0.0, 1.0)
	_rpm = lerpf(_rpm, rpm_target, clampf(delta * 6.0, 0.0, 1.0))
	engine_sound.rpm = _rpm
	engine_sound.enabled = _controlled


func set_controlled(on: bool) -> void:
	_controlled = on


func set_headlights(on: bool) -> void:
	_lights_on = on
	for i in _headlights.size():
		_headlights[i].visible = on and i < headlight_count
		# A single light sits in the middle and covers both lamps.
		_headlights[i].position.x = 0.0 if headlight_count == 1 else (-0.6 if i == 0 else 0.6)


func set_headlight_count(count: int) -> void:
	headlight_count = count
	set_headlights(_lights_on)


func get_speed_kmh() -> float:
	return linear_velocity.length() * 3.6


func _build_body() -> void:
	var paint := _material(Color(0.7, 0.1, 0.1), 0.3, 0.35)
	var glass := _material(Color(0.08, 0.1, 0.13), 0.0, 0.05)
	_add_box(Vector3(0.0, 0.45, 0.0), Vector3(1.8, 0.6, 4.0), paint)
	_add_box(Vector3(0.0, 1.02, -0.25), Vector3(1.6, 0.5, 2.0), glass)


func _build_wheels() -> void:
	var rubber := _material(Color(0.05, 0.05, 0.05), 0.0, 0.9)
	_add_wheel(Vector3(-0.85, -0.25, -1.35), true, false, rubber)
	_add_wheel(Vector3(0.85, -0.25, -1.35), true, false, rubber)
	_add_wheel(Vector3(-0.85, -0.25, 1.35), false, true, rubber)
	_add_wheel(Vector3(0.85, -0.25, 1.35), false, true, rubber)


func _build_lights_and_markers() -> void:
	for x in [-0.6, 0.6]:
		var light := SpotLight3D.new()
		light.position = Vector3(x, 0.5, -2.05)
		light.spot_range = 60.0
		light.spot_angle = 28.0
		light.light_energy = 3.0
		light.shadow_enabled = false
		light.visible = false
		add_child(light)
		_headlights.append(light)

	fp_marker = Marker3D.new()
	fp_marker.position = Vector3(-0.35, 1.0, -0.4)
	add_child(fp_marker)
	tp_marker = Marker3D.new()
	tp_marker.position = Vector3(0.0, 1.7, 4.2)
	add_child(tp_marker)


func _add_box(pos: Vector3, size: Vector3, mat: Material) -> void:
	var box := BoxMesh.new()
	box.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = box
	mi.material_override = mat
	mi.position = pos
	add_child(mi)

	var shape := BoxShape3D.new()
	shape.size = size
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = pos
	add_child(cs)


func _add_wheel(pos: Vector3, steer: bool, drive: bool, mat: Material) -> void:
	var w := VehicleWheel3D.new()
	w.position = pos
	w.wheel_radius = 0.34
	w.wheel_rest_length = 0.15
	w.suspension_travel = 0.3
	w.suspension_stiffness = 50.0
	w.damping_compression = 0.88
	w.damping_relaxation = 1.5
	w.suspension_max_force = 20000.0
	w.wheel_friction_slip = GRIP_NORMAL
	w.wheel_roll_influence = 0.5
	w.use_as_steering = steer
	w.use_as_traction = drive
	add_child(w)

	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.34
	cyl.bottom_radius = 0.34
	cyl.height = 0.24
	var mi := MeshInstance3D.new()
	mi.mesh = cyl
	mi.material_override = mat
	mi.rotation.z = PI * 0.5
	w.add_child(mi)

	if drive:
		_rear_wheels.append(w)


func _material(color: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metallic
	m.roughness = roughness
	return m
