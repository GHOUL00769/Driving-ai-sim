class_name Motorcycle
extends CharacterBody3D
## Arcade motorcycle: steering depends on speed, the body leans into turns,
## and it rides on the terrain collider.

const MAX_SPEED := 40.0
const DRIVE_ACCEL := 9.0
const BRAKE_DECEL := 22.0
const ROLL_DRAG := 1.2
const TURN_RATE := 1.7
const MAX_LEAN := 0.45
const GRAVITY := 9.8

var display_name := "Motorcycle"
var fp_marker: Marker3D
var tp_marker: Marker3D
var engine_sound: EngineSound

var _controlled := false
var _model: BikeModel
var _fwd_speed := 0.0
var _rpm := 0.0
var _lean: Node3D
var _headlight: SpotLight3D
var _beam: MeshInstance3D
var _real_light := true
var _lights_on := false


func _ready() -> void:
	floor_snap_length = 0.6   # stay on the road over crests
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
	var steer_in := 0.0
	if _controlled:
		throttle = Input.get_action_strength("throttle")
		brake_in = Input.get_action_strength("brake") + Input.get_action_strength("handbrake")
		steer_in = Input.get_action_strength("steer_left") - Input.get_action_strength("steer_right")
	brake_in = clampf(brake_in, 0.0, 1.0)

	var ratio := clampf(_fwd_speed / MAX_SPEED, 0.0, 1.0)
	var low_speed := clampf(_fwd_speed / 8.0, 0.0, 1.0)
	rotate_y(steer_in * TURN_RATE * low_speed * (1.0 - 0.4 * ratio) * delta)
	_lean.rotation.z = lerpf(_lean.rotation.z, steer_in * MAX_LEAN * low_speed, clampf(delta * 6.0, 0.0, 1.0))

	var limiter := clampf(1.0 - ratio, 0.0, 1.0)
	_fwd_speed += throttle * DRIVE_ACCEL * limiter * delta
	_fwd_speed = move_toward(_fwd_speed, 0.0, brake_in * BRAKE_DECEL * delta)
	_fwd_speed = move_toward(_fwd_speed, 0.0, ROLL_DRAG * delta)
	_fwd_speed = clampf(_fwd_speed, 0.0, MAX_SPEED)

	var forward := -global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	velocity.x = forward.x * _fwd_speed
	velocity.z = forward.z * _fwd_speed
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()

	var rpm_target := clampf(throttle * 0.6 + ratio * 0.4, 0.0, 1.0)
	_rpm = lerpf(_rpm, rpm_target, clampf(delta * 6.0, 0.0, 1.0))
	engine_sound.rpm = _rpm
	for wheel in _model.wheels:
		wheel.rotate_x(-_fwd_speed / 0.33 * delta)
	engine_sound.enabled = _controlled


func set_controlled(on: bool) -> void:
	_controlled = on


func set_headlights(on: bool) -> void:
	_lights_on = on
	_headlight.visible = on and _real_light
	_beam.visible = on


func set_headlight_count(count: int) -> void:
	_real_light = count > 0
	set_headlights(_lights_on)


func get_speed_kmh() -> float:
	return _fwd_speed * 3.6


func set_first_person(on: bool) -> void:
	_model.set_first_person(on)


func _build_visuals() -> void:
	_model = BikeModel.new()
	_lean.add_child(_model)
	var shadow := MeshKit.blob_shadow(Vector2(1.1, 2.4))
	shadow.position.y = 0.03
	add_child(shadow)
