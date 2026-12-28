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
var _fwd_speed := 0.0
var _rpm := 0.0
var _lean: Node3D
var _headlight: SpotLight3D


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
	_lean.add_child(_headlight)

	fp_marker = Marker3D.new()
	fp_marker.position = Vector3(0.0, 1.35, 0.0)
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
	engine_sound.enabled = _controlled


func set_controlled(on: bool) -> void:
	_controlled = on


func set_headlights(on: bool) -> void:
	_headlight.visible = on


func get_speed_kmh() -> float:
	return _fwd_speed * 3.6


func _build_visuals() -> void:
	var paint := _material(Color(0.1, 0.3, 0.8), 0.4, 0.3)
	var dark := _material(Color(0.07, 0.07, 0.08), 0.0, 0.8)
	var chrome := _material(Color(0.75, 0.77, 0.8), 0.9, 0.2)
	var skin := _material(Color(0.15, 0.15, 0.17), 0.0, 0.6)

	_add_mesh(_box(Vector3(0.3, 0.3, 0.9)), Vector3(0.0, 0.6, 0.0), paint)
	_add_mesh(_box(Vector3(0.25, 0.12, 0.5)), Vector3(0.0, 0.5, 0.35), dark)
	_add_mesh(_box(Vector3(0.3, 0.3, 0.4)), Vector3(0.0, 0.3, 0.0), dark)
	_add_mesh(_wheel_mesh(), Vector3(0.0, 0.33, -0.7), dark, Vector3(0.0, 0.0, PI * 0.5))
	_add_mesh(_wheel_mesh(), Vector3(0.0, 0.33, 0.7), dark, Vector3(0.0, 0.0, PI * 0.5))
	_add_mesh(_box(Vector3(0.5, 0.04, 0.04)), Vector3(0.0, 1.0, -0.45), chrome)

	var rider := CapsuleMesh.new()
	rider.radius = 0.22
	rider.height = 0.9
	_add_mesh(rider, Vector3(0.0, 1.0, 0.2), skin, Vector3(-0.3, 0.0, 0.0))


func _add_mesh(mesh: Mesh, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	_lean.add_child(mi)


func _box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


func _wheel_mesh() -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = 0.33
	c.bottom_radius = 0.33
	c.height = 0.16
	return c


func _material(color: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metallic
	m.roughness = roughness
	return m
