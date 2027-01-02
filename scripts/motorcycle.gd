class_name Motorcycle
extends CharacterBody3D
## Motorcycle: steering depends on speed, the body leans into turns, and two
## wheel rays read the ground so that slopes and grip decide what it can climb.

const HANDLING_SPEED := 40.0     # steering calms down toward this speed (m/s)
const BRAKE_DECEL := 22.0
const ROLL_DRAG := 1.2
const TURN_RATE := 1.7
const MAX_LEAN := 0.45
const GRAVITY := 9.8

const ROAD_GRIP := 1.0          # tyre friction coefficient, dry asphalt
const OFFROAD_GRIP := 0.55      # grass, earth and rock
const OFFROAD_DRAG := 2.0       # soft ground holds the wheels back...
const OFFROAD_DRAG_SQ := 0.004  # ...more the faster they go
const REVERSE_SPEED := 2.5      # pushed back with the feet
const REVERSE_ACCEL := 2.5
const HOLD_GRAVITY := 1.6       # the rider's feet hold it up to about 9 degrees
const HALF_WHEELBASE := 0.7

var display_name := "Motorcycle"
var pack: PackModel         # set before adding to the tree; null = the original
var _half_base := HALF_WHEELBASE
var _rider: MeshInstance3D
var _bar := 0.0
var _spin := 0.0
var handbrake_on := false
var spec: Dictionary         # VehicleSpecs; the original's numbers are the constants
var cluster: GaugeCluster
var _brake_decel := BRAKE_DECEL
var _turn_rate := TURN_RATE
var _max_lean := MAX_LEAN
var _bar_rate := 6.0
var _grip := 1.0
var _rough := 1.0            # share of the original's off-road drag
var _reverse_speed := REVERSE_SPEED
var fp_marker: Marker3D
var tp_marker: Marker3D
var engine_sound: EngineSound
var gearbox := Transmission.new(Transmission.MOTORCYCLE)
var damage := VehicleDamage.new(VehicleDamage.BIKE_FRAGILITY)
var _air_time := 0.0
var tank := FuelTank.new(FuelTank.MOTORCYCLE)
var _drive_accel := 0.0
var surface_grip := 1.0     # set from the weather
var on_road := true         # set by the game from the map
## Set after loading a save: stay put until a pedal is used.
var hold_still := false:
	set(value):
		hold_still = value
		if value:
			damage.reset()
var slope := 0.0            # radians along the heading, positive uphill
var grounded := false

var _reversing := false
var _brake_was_down := false

var _controlled := false
var _model: BikeModel
var _fwd_speed := 0.0
var _lean: Node3D
var _headlight: SpotLight3D
var _beam: MeshInstance3D
var _real_light := true
var _lights_on := false


func _ready() -> void:
	if pack != null:
		_apply_spec()
	floor_snap_length = 0.6   # stay on the road over crests
	floor_max_angle = deg_to_rad(42.0)   # anything steeper is a wall
	var col := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.2
	col.shape = capsule
	col.position = Vector3(0.0, 0.6, 0.0)
	add_child(col)

	_lean = Node3D.new()
	add_child(_lean)
	_build_visuals()

	_headlight = SpotLight3D.new()
	_headlight.position = Vector3(0.0, 0.7, -0.9)
	_headlight.spot_range = 60.0
	_headlight.spot_angle = 30.0
	_headlight.light_energy = 3.0
	_headlight.shadow_enabled = false
	_headlight.visible = false
	_headlight.rotation.x = -0.1
	_lean.add_child(_headlight)
	_beam = MeshKit.headlight_beam(Vector2(5.0, 16.0))
	_beam.position = Vector3(0.0, 0.14, -9.0)
	add_child(_beam)

	fp_marker = Marker3D.new()
	fp_marker.position = Vector3(0.0, 1.42, 0.14)
	fp_marker.rotation.x = -0.14   # look down enough to see the handlebars
	if pack != null:
		fp_marker.position = pack.eye
		fp_marker.rotation.x = -atan(0.17)
	add_child(fp_marker)
	tp_marker = Marker3D.new()
	tp_marker.position = Vector3(0.0, 1.9, 3.0)
	add_child(tp_marker)

	engine_sound = EngineSound.new()
	engine_sound.base_hz = 70.0
	engine_sound.enabled = false
	add_child(engine_sound)


func _physics_process(delta: float) -> void:
	var throttle := 0.0
	var brake_in := 0.0
	var hand := 0.0
	var steer_in := 0.0
	if _controlled:
		throttle = Input.get_action_strength("throttle")
		brake_in = Input.get_action_strength("brake")
		hand = Input.get_action_strength("handbrake")
		steer_in = Input.get_action_strength("steer_left") - Input.get_action_strength("steer_right")

	handbrake_on = hand > 0.0 or hold_still
	damage.tick(delta)
	gearbox.damage = damage.amount
	gearbox.no_fuel = tank.is_empty()
	if hold_still and (throttle > 0.0 or brake_in > 0.0 or hand > 0.0):
		hold_still = false
	# As in the car: BRAKE pressed again once stopped engages reverse.
	var brake_down := brake_in > 0.0
	if brake_down and not _brake_was_down and _fwd_speed < 0.5 and hand == 0.0:
		_reversing = true
	if throttle > 0.0 or hand > 0.0:
		_reversing = false
	_brake_was_down = brake_down

	var forward := -global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	_read_ground(forward)

	var ratio := clampf(_fwd_speed / HANDLING_SPEED, 0.0, 1.0)
	var turning := clampf(_fwd_speed / 8.0, -0.4, 1.0)    # reverses when backing up
	rotate_y(steer_in * _turn_rate * VehicleDamage.steering(damage.amount) * turning * (1.0 - 0.4 * ratio) * delta)
	_lean.rotation.z = lerpf(_lean.rotation.z, steer_in * _max_lean * maxf(turning, 0.0),
		clampf(delta * 6.0, 0.0, 1.0))
	_lean.rotation.x = lerpf(_lean.rotation.x, slope if grounded else 0.0, clampf(delta * 8.0, 0.0, 1.0))

	gearbox.reversing = _reversing
	_drive_accel = 0.0
	gearbox.update(delta, absf(_fwd_speed), 0.0 if tank.is_empty() else throttle, _drag() + GRAVITY * sin(slope))
	if hold_still:
		_fwd_speed = 0.0
	elif grounded:
		_apply_forces(delta, throttle, brake_in, hand)
	else:
		_fwd_speed = move_toward(_fwd_speed, 0.0, 0.3 * delta)   # in the air: only drag
	# A damaged bike loses speed down to its lower limit, not all at once.
	var limit := gearbox.config.top_kmh / 3.6 as float
	_fwd_speed = clampf(_fwd_speed, -limit, limit)
	if _fwd_speed > gearbox.top_speed():
		_fwd_speed = move_toward(_fwd_speed, gearbox.top_speed(), 4.0 * delta)

	velocity.x = forward.x * _fwd_speed
	velocity.z = forward.z * _fwd_speed
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= GRAVITY * delta
	var before := velocity
	var was_airborne := _air_time > 0.25
	move_and_slide()
	_feel_impacts(before, was_airborne)
	_air_time = 0.0 if is_on_floor() else _air_time + delta
	_stop_at_walls(forward)

	if _controlled:
		tank.burn(delta, gearbox.rpm / gearbox.config.redline_rpm, _drive_accel * absf(_fwd_speed), damage.amount)
	engine_sound.rpm = gearbox.rev_fraction()
	if pack == null:
		for wheel in _model.wheels:
			wheel.rotate_x(-_fwd_speed / 0.33 * delta)
	else:
		_bar = lerpf(_bar, steer_in * 0.3, clampf(delta * _bar_rate, 0.0, 1.0))
		pack.steer(0.0 if pack.handlebar == null else _bar)
		_spin = fposmod(_spin - _fwd_speed / 0.3 * delta, TAU)
		for w in pack.wheels:
			pack.roll(w, _spin, _bar if w.pos.z < 0.0 else 0.0)
	engine_sound.enabled = _controlled and not tank.is_empty()


## Walls and faces too steep to ride count by the speed into them; the ground
## only after a real drop.
func _feel_impacts(before: Vector3, was_airborne: bool) -> void:
	for i in get_slide_collision_count():
		var n := get_slide_collision(i).get_normal()
		if n.y < cos(floor_max_angle):
			damage.impact(-before.dot(n), false)
	if was_airborne and is_on_floor():
		damage.impact(-before.y, false)


## Finds the ground under both wheels and from that the slope being ridden.
func _read_ground(forward: Vector3) -> void:
	var space := get_world_3d().direct_space_state
	var hits := []
	for offset in [_half_base, -_half_base]:
		var at: Vector3 = global_position + forward * offset
		var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.0, at + Vector3.DOWN * 1.6)
		query.exclude = [get_rid()]
		var hit := space.intersect_ray(query)
		# Only ground counts, not the face or top edge of an obstacle far above.
		var usable: bool = not hit.is_empty() and hit.normal.y > 0.4 and hit.position.y - global_position.y < 0.8
		hits.append(hit.position.y if usable else null)
	grounded = is_on_floor()
	for y in hits:
		if y != null and global_position.y - y < 0.45:
			grounded = true
	if hits[0] != null and hits[1] != null:
		slope = clampf(atan2(hits[0] - hits[1], _half_base * 2.0), -1.0, 1.0)
	elif is_on_floor():
		var n := get_floor_normal()
		slope = clampf(atan2(-n.dot(forward), n.y), -1.0, 1.0)
	else:
		slope = 0.0


## Rolling resistance in m/s2; soft ground holds the wheels back much more.
func _drag() -> float:
	if on_road:
		return ROLL_DRAG
	return ROLL_DRAG + (OFFROAD_DRAG - ROLL_DRAG + OFFROAD_DRAG_SQ * _fwd_speed * _fwd_speed) * _rough


func _apply_forces(delta: float, throttle: float, brake_in: float, hand: float) -> void:
	var grip := (ROAD_GRIP if on_road else OFFROAD_GRIP) * surface_grip * _grip
	var traction := grip * GRAVITY * cos(slope)      # the most the tyres can push
	var downhill := -GRAVITY * sin(slope)            # gravity along the heading
	var drag := _drag()
	var load_ := drag - downhill
	if (throttle < 0.05 or tank.is_empty()) and not _reversing:
		drag += gearbox.engine_braking(absf(_fwd_speed))

	_fwd_speed += downhill * delta
	var stopping := hand
	if _reversing:
		if brake_in > 0.0 and _fwd_speed > -_reverse_speed:
			_fwd_speed -= minf(brake_in * REVERSE_ACCEL, traction) * delta
		elif brake_in == 0.0:
			stopping = maxf(stopping, 0.2)           # feet down: come to rest
	else:
		stopping = maxf(stopping, brake_in)
		var push := gearbox.drive(absf(_fwd_speed), throttle, load_)
		_drive_accel = minf(push, traction)
		_fwd_speed += _drive_accel * delta
	# Brakes scale with grip; on a dry road they are as strong as before.
	_fwd_speed = move_toward(_fwd_speed, 0.0, stopping * _brake_decel * minf(grip, 1.0) * VehicleDamage.braking(damage.amount) * delta)
	_fwd_speed = move_toward(_fwd_speed, 0.0, drag * delta)

	if throttle == 0.0 and not _reversing and absf(_fwd_speed) < 0.3 and absf(downhill) < HOLD_GRAVITY:
		_fwd_speed = 0.0


## Running into a wall or a face too steep to ride takes the speed away.
func _stop_at_walls(forward: Vector3) -> void:
	for i in get_slide_collision_count():
		var n := get_slide_collision(i).get_normal()
		if n.y < cos(floor_max_angle) and n.dot(forward) * signf(_fwd_speed) < -0.25:
			var real := get_real_velocity().dot(forward)
			_fwd_speed = clampf(real, minf(_fwd_speed, 0.0), maxf(_fwd_speed, 0.0))
			return


func set_controlled(on: bool) -> void:
	_controlled = on
	if not on:
		hold_still = false
		_reversing = false
		_fwd_speed = 0.0
		gearbox.reset()
	damage.reset()
	_air_time = 0.0


func headlights_on() -> bool:
	return _lights_on


func set_headlights(on: bool) -> void:
	_lights_on = on
	_headlight.visible = on and _real_light
	_beam.visible = on


func set_headlight_count(count: int) -> void:
	_real_light = count > 0
	set_headlights(_lights_on)


func get_speed_kmh() -> float:
	return absf(_fwd_speed) * 3.6


func set_first_person(on: bool) -> void:
	if pack == null:
		_model.set_first_person(on)
	else:
		pack.set_first_person(on)
		_rider.visible = not on
	if on and cluster == null:
		_build_cluster()
	if cluster != null:
		cluster.visible = on


func _build_cluster() -> void:
	if pack != null:
		cluster = pack.build_cluster(spec.kind, gearbox.config.top_kmh)
	else:
		cluster = GaugeCluster.new("moto", gearbox.config.top_kmh, 0.26)
		_model.add_child(cluster)
		cluster.face_toward(Vector3(0.0, 1.09, -0.49), Vector3(0.0, 1.42, 0.14))


func _apply_spec() -> void:
	spec = VehicleSpecs.spec(pack.id)
	gearbox = Transmission.new(VehicleSpecs.gearbox(pack.id))
	tank = FuelTank.new(VehicleSpecs.tank(pack.id))
	_brake_decel = BRAKE_DECEL * spec.brake
	_turn_rate = TURN_RATE * 10.12 / spec.circle    # the original's circle is 10.12 m
	_max_lean = MAX_LEAN if spec.kind == "moto" else 0.32
	_bar_rate = spec.steer
	_grip = spec.grip
	_rough = 1.4 - spec.offroad                     # the original: 0.4
	_reverse_speed = spec.reverse / 3.6


func _build_visuals() -> void:
	if pack == null:
		_model = BikeModel.new()
		_lean.add_child(_model)
	else:
		_lean.add_child(pack)
		var reach := 0.0
		for w in pack.wheels:
			reach = maxf(reach, absf(w.pos.z))
		_half_base = reach
		# The same rider, moved so that the hands meet these handlebars.
		_rider = BikeModel.rider(_lean, MeshKit.material(0.8))
		_rider.position = Vector3(0.0, pack.display.y - 0.05 - 1.02, pack.display.z - 0.08 + 0.40)
	var shadow := MeshKit.blob_shadow(Vector2(1.1, 2.4))
	shadow.position.y = 0.03
	add_child(shadow)
