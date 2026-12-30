class_name Car
extends VehicleBody3D
## Four-wheel car built entirely in code: rear-wheel drive, front steering,
## a five-speed gearbox, handbrake and a procedural engine sound.

const REVERSE_FORCE := 800.0    # force per driven wheel (N)
const REVERSE_SPEED := 7.0      # m/s
const BRAKE_FORCE := 40.0
const HANDBRAKE_FORCE := 40.0   # rear wheels only
const PARK_BRAKE := 8.0         # light brake when the car is not being driven
const MAX_STEER := 0.55         # radians at standstill
const ROLL_DRAG := 0.15         # m/s2
const AIR_DRAG := 0.00035       # times speed squared
const WHEELBASE := 2.7
const MAX_CORNERING := 14.0     # m/s2; limits the steering angle at speed
const GRIP_NORMAL := 10.5
const GRIP_HANDBRAKE := 2.5

var display_name := "Sedan"
var fp_marker: Marker3D
var tp_marker: Marker3D
var engine_sound: EngineSound
var gearbox := Transmission.new(Transmission.SEDAN)
var damage := VehicleDamage.new(VehicleDamage.CAR_FRAGILITY)
var _last_velocity := Vector3.ZERO
var tank := FuelTank.new(FuelTank.SEDAN)

var _controlled := false
var _model: CarModel
var headlight_count := 2
var surface_grip := 1.0      # set from the weather
## Set after loading a save: stay put, even on a slope, until a pedal is used.
var hold_still := false:
	set(value):
		hold_still = value
		_held_for = 0.0
		if value:
			damage.reset()
		else:
			freeze = false
var _held_for := 0.0
var _beam: MeshInstance3D
var _lights_on := false
var _headlights: Array[SpotLight3D] = []
var _rear_wheels: Array[VehicleWheel3D] = []
var _reversing := false
var _brake_was_down := false


func _ready() -> void:
	mass = 1200.0
	# The wheels are rays, so anything touching the body itself is a knock.
	contact_monitor = true
	max_contacts_reported = 8
	# Rolling and air resistance are applied below instead of Godot's damping.
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, -0.35, 0.0)
	_build_body()
	_build_wheels()
	_build_lights_and_markers()

	engine_sound = EngineSound.new()
	engine_sound.base_hz = 38.0
	engine_sound.enabled = false
	add_child(engine_sound)


## Impact speed: how much of the approach to a surface was taken away.
func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var worst := 0.0
	for i in state.get_contact_count():
		var normal := state.get_contact_local_normal(i)
		var approach := -_last_velocity.dot(normal)
		var stopped := (state.linear_velocity - _last_velocity).dot(normal)
		worst = maxf(worst, minf(approach, stopped))
	damage.impact(worst, true)
	_last_velocity = state.linear_velocity


func _physics_process(delta: float) -> void:
	damage.tick(delta)
	gearbox.damage = damage.amount
	gearbox.no_fuel = tank.is_empty()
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

	# The gearbox needs to know what the engine is working against.
	var road_speed := absf(forward_speed)
	var climb := 9.8 * -global_transform.basis.z.y
	var resistance := ROLL_DRAG + AIR_DRAG * speed * speed
	if (throttle < 0.05 or tank.is_empty()) and not _reversing:
		resistance += gearbox.engine_braking(road_speed)
	gearbox.reversing = _reversing
	gearbox.update(delta, road_speed, 0.0 if tank.is_empty() else throttle, resistance + climb)

	# VehicleBody3D pushes toward +Z for a positive force, and this car faces -Z,
	# so driving forward needs a negative force. Brakes only act at zero force.
	var drive := 0.0
	var accel := 0.0
	var braking := 0.0 if _controlled else PARK_BRAKE
	if hand > 0.0:
		pass
	elif _reversing:
		if not tank.is_empty():
			drive = REVERSE_FORCE * brake_in * clampf(REVERSE_SPEED + forward_speed, 0.0, 1.0)
	elif brake_down:
		braking = BRAKE_FORCE * brake_in * surface_grip * VehicleDamage.braking(damage.amount)
	else:
		accel = gearbox.drive(road_speed, throttle, resistance + climb)
		drive = -accel * mass / _rear_wheels.size()
	if hold_still:
		if _controlled and (throttle > 0.0 or brake_in > 0.0 or hand > 0.0):
			hold_still = false
		else:
			drive = 0.0
			braking = BRAKE_FORCE
			# Brakes alone still creep downhill: once the suspension has
			# settled, lock the body where it is.
			_held_for += delta
			if _held_for > 0.7 and linear_velocity.length() < 0.6:
				freeze = true
	if _controlled:
		tank.burn(delta, gearbox.rpm / gearbox.config.redline_rpm, accel * road_speed, damage.amount)
	engine_force = drive
	brake = braking
	if not freeze and speed > 0.5:
		# Above the top speed (downhill) the governor also holds the car back.
		var slow := resistance + maxf(speed - gearbox.top_speed(), 0.0) * 4.0
		apply_central_force(-linear_velocity / speed * slow * mass)

	for wheel in _rear_wheels:
		wheel.wheel_friction_slip = lerpf(GRIP_NORMAL * surface_grip * surface_grip, GRIP_HANDBRAKE, hand)
		if hand > 0.0:
			wheel.brake = HANDBRAKE_FORCE * hand

	var steer_limit := minf(MAX_STEER / (1.0 + speed * 0.05),
		atan(WHEELBASE * MAX_CORNERING / maxf(speed * speed, 1.0)))
	steer_limit *= VehicleDamage.steering(damage.amount)
	steering = lerpf(steering, steer_in * steer_limit, clampf(delta * 8.0, 0.0, 1.0))

	engine_sound.rpm = gearbox.rev_fraction()
	_model.steering_wheel.rotation.z = steering * 5.0
	_model.needle.rotation.z = lerpf(2.2, -2.2, clampf(speed / gearbox.top_speed(), 0.0, 1.0))
	engine_sound.enabled = _controlled and not tank.is_empty()


func set_controlled(on: bool) -> void:
	_controlled = on
	if not on:
		hold_still = false
		gearbox.reset()
	damage.reset()
	_last_velocity = Vector3.ZERO


func set_headlights(on: bool) -> void:
	_lights_on = on
	_beam.visible = on
	for i in _headlights.size():
		_headlights[i].visible = on and i < headlight_count
		# A single light sits in the middle and covers both lamps.
		_headlights[i].position.x = 0.0 if headlight_count == 1 else (-0.6 if i == 0 else 0.6)


func set_headlight_count(count: int) -> void:
	headlight_count = count
	set_headlights(_lights_on)


func get_speed_kmh() -> float:
	return linear_velocity.length() * 3.6


func set_first_person(on: bool) -> void:
	_model.set_first_person(on)


## Collision boxes drive the physics; the model is visual only.
func _build_body() -> void:
	_add_box(Vector3(0.0, 0.45, 0.0), Vector3(1.8, 0.6, 4.0))
	_add_box(Vector3(0.0, 1.02, -0.25), Vector3(1.6, 0.5, 2.0))
	_model = CarModel.new()
	add_child(_model)


## One wheel with tyre, rim and spokes; also used by the menu showroom.
static func wheel_mesh() -> ArrayMesh:
	var rubber := MeshKit.new()
	var dark := Color(0.05, 0.05, 0.055)
	var alloy := Color(0.75, 0.77, 0.80)
	rubber.tube(Vector3(-0.12, 0, 0), Vector3(0.12, 0, 0), 0.34, 0.34, 16, dark)
	for s in [-1.0, 1.0]:
		rubber.tube(Vector3(s * 0.10, 0, 0), Vector3(s * 0.125, 0, 0), 0.23, 0.23, 16, alloy.darkened(0.55))
		rubber.tube(Vector3(s * 0.10, 0, 0), Vector3(s * 0.15, 0, 0), 0.06, 0.05, 8, alloy)
		for i in 5:
			var a := TAU * i / 5.0
			rubber.tube(Vector3(s * 0.135, 0, 0), Vector3(s * 0.135, cos(a) * 0.22, sin(a) * 0.22), 0.035, 0.025, 4, alloy)
	return rubber.mesh(MeshKit.material(0.55, 0.2))


func _build_wheels() -> void:
	var mesh := wheel_mesh()
	_add_wheel(Vector3(-0.85, -0.25, -1.35), true, false, mesh)
	_add_wheel(Vector3(0.85, -0.25, -1.35), true, false, mesh)
	_add_wheel(Vector3(-0.85, -0.25, 1.35), false, true, mesh)
	_add_wheel(Vector3(0.85, -0.25, 1.35), false, true, mesh)


func _build_lights_and_markers() -> void:
	for x in [-0.6, 0.6]:
		var light := SpotLight3D.new()
		light.position = Vector3(x, -0.1, -2.25)
		light.rotation.x = -0.1
		light.spot_range = 70.0
		light.spot_angle = 28.0
		light.light_energy = 4.0
		light.shadow_enabled = false
		light.visible = false
		add_child(light)
		_headlights.append(light)

	_beam = MeshKit.headlight_beam(Vector2(9.0, 20.0))
	_beam.position = Vector3(0.0, -0.56, -12.0)
	add_child(_beam)

	fp_marker = Marker3D.new()
	fp_marker.position = Vector3(-0.38, 0.52, 0.14)
	add_child(fp_marker)
	tp_marker = Marker3D.new()
	tp_marker.position = Vector3(0.0, 1.35, 5.0)
	add_child(tp_marker)


func _add_box(pos: Vector3, size: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = pos
	add_child(cs)


func _add_wheel(pos: Vector3, steer: bool, drive: bool, mesh: Mesh) -> void:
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

	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	w.add_child(mi)

	if drive:
		_rear_wheels.append(w)
