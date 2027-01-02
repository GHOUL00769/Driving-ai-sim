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
const GROUND := -0.69          # road level below the body's origin

var display_name := "Sedan"
var pack: PackModel          # set before adding to the tree; null = the sedan
var _wheelbase := WHEELBASE
var _middle := 0.0           # z halfway between the axles
var _front := -2.25          # z of the nose, for the lights
var _lamp_x := 0.6
var _loose: Array = []       # {wheel, steers, spin}: visual wheels without physics
var on_road := true          # set by the game from the map
var handbrake_on := false
var spec: Dictionary         # VehicleSpecs; the sedan's numbers are the constants
var cluster: GaugeCluster
var _reverse_force := REVERSE_FORCE
var _reverse_speed := REVERSE_SPEED
var _brake_force := BRAKE_FORCE
var _handbrake_force := HANDBRAKE_FORCE
var _park_brake := PARK_BRAKE
var _max_steer := MAX_STEER
var _cornering := MAX_CORNERING
var _steer_rate := 8.0
var _grip := 1.0
var _offroad := 1.0          # 1 = rough ground costs nothing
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
	if pack != null:
		_apply_spec()
	# The wheels are rays, so anything touching the body itself is a knock.
	contact_monitor = true
	max_contacts_reported = 8
	# Rolling and air resistance are applied below instead of Godot's damping.
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	if pack != null:
		_build_pack()
	else:
		_build_body()
		_build_wheels()
	center_of_mass = Vector3(0.0, -0.35, _middle)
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

	handbrake_on = hand > 0.0 or hold_still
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
	var surface := surface_grip
	if not on_road:
		resistance += (1.0 - _offroad) * 1.8
		surface *= 1.0 - (1.0 - _offroad) * 0.35
	if (throttle < 0.05 or tank.is_empty()) and not _reversing:
		resistance += gearbox.engine_braking(road_speed)
	gearbox.reversing = _reversing
	gearbox.update(delta, road_speed, 0.0 if tank.is_empty() else throttle, resistance + climb)

	# VehicleBody3D pushes toward +Z for a positive force, and this car faces -Z,
	# so driving forward needs a negative force. Brakes only act at zero force.
	var drive := 0.0
	var accel := 0.0
	var braking := 0.0 if _controlled else _park_brake
	if hand > 0.0:
		pass
	elif _reversing:
		if not tank.is_empty():
			drive = _reverse_force * brake_in * clampf(_reverse_speed + forward_speed, 0.0, 1.0)
	elif brake_down:
		braking = _brake_force * brake_in * surface * VehicleDamage.braking(damage.amount)
	else:
		accel = gearbox.drive(road_speed, throttle, resistance + climb)
		drive = -accel * mass / _rear_wheels.size()
	if hold_still:
		if _controlled and (throttle > 0.0 or brake_in > 0.0 or hand > 0.0):
			hold_still = false
		else:
			drive = 0.0
			braking = _brake_force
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
		wheel.wheel_friction_slip = lerpf(GRIP_NORMAL * _grip * surface * surface, GRIP_HANDBRAKE, hand)
		if hand > 0.0:
			wheel.brake = _handbrake_force * hand

	var steer_limit := minf(_max_steer / (1.0 + speed * 0.05),
		atan(_wheelbase * _cornering / maxf(speed * speed, 1.0)))
	steer_limit *= VehicleDamage.steering(damage.amount)
	steering = lerpf(steering, steer_in * steer_limit, clampf(delta * _steer_rate, 0.0, 1.0))

	engine_sound.rpm = gearbox.rev_fraction()
	if pack == null:
		_model.steering_wheel.rotation.z = steering * 5.0
		_model.needle.rotation.z = lerpf(2.2, -2.2, clampf(speed / gearbox.top_speed(), 0.0, 1.0))
	else:
		pack.steer(steering)
		for entry in _loose:
			entry.spin = fposmod(entry.spin - forward_speed / entry.wheel.radius * delta, TAU)
			pack.roll(entry.wheel, entry.spin, steering if entry.steers else 0.0)
	engine_sound.enabled = _controlled and not tank.is_empty()


func set_controlled(on: bool) -> void:
	_controlled = on
	if not on:
		hold_still = false
		gearbox.reset()
	damage.reset()
	_last_velocity = Vector3.ZERO


func headlights_on() -> bool:
	return _lights_on


func set_headlights(on: bool) -> void:
	_lights_on = on
	_beam.visible = on
	for i in _headlights.size():
		_headlights[i].visible = on and i < headlight_count
		# A single light sits in the middle and covers both lamps.
		_headlights[i].position.x = 0.0 if headlight_count == 1 else (-_lamp_x if i == 0 else _lamp_x)


func set_headlight_count(count: int) -> void:
	headlight_count = count
	set_headlights(_lights_on)


func get_speed_kmh() -> float:
	return linear_velocity.length() * 3.6


func set_first_person(on: bool) -> void:
	if pack != null:
		pack.set_first_person(on)
	else:
		_model.set_first_person(on)
	if on and cluster == null:
		_build_cluster()
	if cluster != null:
		cluster.visible = on


func _build_cluster() -> void:
	if pack != null:
		cluster = pack.build_cluster(spec.kind, gearbox.config.top_kmh)
	else:
		cluster = GaugeCluster.new("car", gearbox.config.top_kmh, 0.27)
		_model.add_child(cluster)
		cluster.face_toward(Vector3(-0.38, 0.16, -0.60), Vector3(-0.38, 0.52, 0.14))
		GaugeCluster.clear_wheel([_model.steering_wheel], [], self, fp_marker.position, cluster)
		_model.needle.visible = false


## This vehicle's own engine, tank, brakes, steering and weight.
func _apply_spec() -> void:
	spec = VehicleSpecs.spec(pack.id)
	gearbox = Transmission.new(VehicleSpecs.gearbox(pack.id))
	tank = FuelTank.new(VehicleSpecs.tank(pack.id))
	mass = spec.mass
	var weight: float = mass / 1200.0
	_brake_force = BRAKE_FORCE * weight * spec.brake
	_handbrake_force = HANDBRAKE_FORCE * weight * minf(spec.brake, 1.0)
	_park_brake = PARK_BRAKE * weight
	_reverse_force = REVERSE_FORCE * weight
	_reverse_speed = spec.reverse / 3.6
	_steer_rate = spec.steer
	_grip = spec.grip
	_offroad = spec.offroad
	_cornering = VehicleSpecs.KINDS[spec.kind][5]


## A processed model: boxes, axles and visual wheels taken from its own shape.
## It keeps the sedan's engine, gearbox, brakes, suspension and grip.
func _build_pack() -> void:
	pack.position.y = GROUND
	add_child(pack)
	var size := pack.box.size
	var centre := pack.box.get_center()
	var width := clampf(size.x * 0.88, 0.9, 2.4)
	var top := pack.box.end.y + GROUND
	_add_box(Vector3(0.0, 0.45, centre.z), Vector3(width, 0.6, size.z * 0.94))
	if top > 0.85:
		_add_box(Vector3(0.0, (0.75 + top) * 0.5, centre.z), Vector3(width * 0.9, top - 0.75, size.z * 0.7))
	_front = pack.box.position.z
	_lamp_x = width * 0.33
	var shadow := MeshKit.blob_shadow(Vector2(size.x + 0.6, size.z + 0.8))
	shadow.position = Vector3(0.0, GROUND + 0.03, centre.z)
	add_child(shadow)

	var front_z := INF
	var rear_z := -INF
	for w in pack.wheels:
		front_z = minf(front_z, w.pos.z)
		rear_z = maxf(rear_z, w.pos.z)
	_wheelbase = rear_z - front_z
	_middle = (front_z + rear_z) * 0.5
	var carried := []
	for axle in [[front_z, true], [rear_z, false]]:
		var here: Array = pack.wheels.filter(func(w: Dictionary) -> bool: return absf(w.pos.z - axle[0]) < 0.2)
		var radius := 0.0
		for w in here:
			radius = maxf(radius, w.radius)
		for side in [-1.0, 1.0]:
			# The outermost wheel on this side is the one the physics carries.
			var found = null
			for w in here:
				if w.pos.x * side > 0.05 and (found == null or w.pos.x * side > found.pos.x * side):
					found = w
			var x: float = found.pos.x if found != null else side * 0.3
			# At rest the spring is pressed in by g / 4k; place the wheel to suit.
			var spot := Vector3(x, GROUND + radius + _rest() - 9.8 / (4.0 * spec.stiff), axle[0])
			var node := _physics_wheel(spot, radius, axle[1], not axle[1])
			if found != null:
				var mesh: Node3D = found.node
				mesh.get_parent().remove_child(mesh)
				mesh.transform = Transform3D(found.rest.basis, Vector3.ZERO)
				node.add_child(mesh)
				carried.append(mesh)
	# The steering lock that gives this vehicle its turning circle at 25 km/h.
	_max_steer = clampf(atan(_wheelbase / (spec.circle * 0.5)) * 1.35, 0.3, 0.95)
	for w in pack.wheels:
		if not carried.has(w.node):
			_loose.append({"wheel": w, "steers": absf(w.pos.z - front_z) < 0.2, "spin": 0.0})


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
	for x in [-_lamp_x, _lamp_x]:
		var light := SpotLight3D.new()
		light.position = Vector3(x, -0.1, _front - 0.07)
		light.rotation.x = -0.1
		light.spot_range = 70.0
		light.spot_angle = 28.0
		light.light_energy = 4.0
		light.shadow_enabled = false
		light.visible = false
		add_child(light)
		_headlights.append(light)

	_beam = MeshKit.headlight_beam(Vector2(9.0, 20.0))
	_beam.position = Vector3(0.0, -0.56, _front - 9.8)
	add_child(_beam)

	fp_marker = Marker3D.new()
	fp_marker.position = Vector3(-0.38, 0.52, 0.14)
	add_child(fp_marker)
	tp_marker = Marker3D.new()
	tp_marker.position = Vector3(0.0, 1.35, 5.0)
	add_child(tp_marker)
	if pack != null:
		fp_marker.position = pack.eye + Vector3(0.0, GROUND, 0.0)
		fp_marker.rotation.x = -atan(0.17)    # as the cockpits were fitted
		tp_marker.position = Vector3(0.0, maxf(1.35, pack.box.end.y + GROUND + 0.9),
			maxf(5.0, pack.box.size.z * 0.9 + 2.0))


## Suspension length: longer for the big-travel off-roaders.
func _rest() -> float:
	return 0.22 if pack != null and spec.offroad >= 0.9 else 0.15


func _add_box(pos: Vector3, size: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = pos
	add_child(cs)


func _add_wheel(pos: Vector3, steer: bool, drive: bool, mesh: Mesh) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	_physics_wheel(pos, 0.34, steer, drive).add_child(mi)


func _physics_wheel(pos: Vector3, radius: float, steer: bool, drive: bool) -> VehicleWheel3D:
	var w := VehicleWheel3D.new()
	w.position = pos
	w.wheel_radius = radius
	var stiffness: float = 50.0 if pack == null else float(spec.stiff)
	var soft := stiffness <= 36.0
	w.wheel_rest_length = _rest()
	w.suspension_travel = _rest() * 2.0
	w.suspension_stiffness = stiffness
	w.damping_compression = 0.6 if soft else 0.88
	w.damping_relaxation = 0.95 if soft else 1.5
	w.suspension_max_force = maxf(20000.0, mass * 20000.0 / 1200.0)
	w.wheel_friction_slip = GRIP_NORMAL * _grip
	# Tall vehicles are given less body roll, so that they do not topple.
	w.wheel_roll_influence = 0.25 if pack != null and pack.box.size.y > 2.2 else 0.5
	w.use_as_steering = steer
	w.use_as_traction = drive
	add_child(w)
	if drive:
		_rear_wheels.append(w)
	return w
