class_name Showroom
extends Node3D
## The 3D showroom behind the menu: a turntable with the real vehicle model,
## a mirrored copy under a glossy floor as a cheap reflection, blue light strips
## and an orbiting camera. No shadows, probes or post effects.

const BLUE := Color(0.1, 0.55, 1.0)
const IDLE_SPIN := 0.25       # radians per second
const IDLE_AFTER := 3.0       # seconds without touching
# name, camera yaw, camera pitch, distance scale
const VIEWS := [["Showcase", 0.65, 0.22, 1.0], ["Side", 1.5708, 0.10, 1.0], ["Front", 0.0, 0.12, 0.85],
	["Rear", 3.1416, 0.20, 0.9], ["Top", 0.65, 1.05, 1.1]]

var camera: Camera3D
var index := -1
var sensitivity := 1.0
var turntable: Node3D
var yaw := 0.65
var pitch := 0.22
var zoom := 1.0
var shift := 0.0              # moves the vehicle left on screen (metres at the target)

var _view := 0
var _idle := IDLE_AFTER
var _model: Node3D
var _mirror: Node3D
var _mirror_table: Node3D
var _distance := 7.0
var _height := 0.6
var _shift_now := 0.0
var _zoom_now := 1.0
var _view_tween: Tween
var _swap_tween: Tween


func _ready() -> void:
	_build_environment()
	_build_room()
	turntable = Node3D.new()
	add_child(turntable)
	_mirror_table = Node3D.new()
	_mirror_table.scale = Vector3(1.0, -1.0, 1.0)
	add_child(_mirror_table)
	camera = Camera3D.new()
	camera.fov = 40.0
	camera.near = 0.3
	camera.far = 60.0
	add_child(camera)
	camera.current = true


func view_name() -> String:
	return VIEWS[_view][0]


## Shows another vehicle; the old one shrinks away and the new one rises in.
func show_vehicle(next: int) -> void:
	if next == index:
		return
	var first := index < 0
	index = next
	if _swap_tween != null:
		_swap_tween.kill()
	for old in turntable.get_children() + _mirror_table.get_children():
		old.queue_free()
	_model = VehicleCatalog.build_model(next)
	_mirror = VehicleCatalog.build_model(next)
	turntable.add_child(_model)
	_mirror_table.add_child(_mirror)
	if next < 2:
		_distance = 8.4 if next == 0 else 5.0
		_height = 0.6 if next == 0 else 0.72
	else:
		var size: Vector3 = _model.get_meta("size")
		_distance = clampf(maxf(size.z, size.y * 1.6) * 1.7 + 1.6, 5.0, 12.5)
		_height = clampf(size.y * 0.45, 0.6, 1.6)
	if first:
		return
	_swap_tween = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	for node in [_model, _mirror]:
		node.scale = Vector3.ONE * 0.6
		node.rotation.y = -1.2
		_swap_tween.tween_property(node, "scale", Vector3.ONE, 0.45)
		_swap_tween.tween_property(node, "rotation:y", 0.0, 0.45)


## A finger drag in pixels: sideways turns the vehicle, up and down tilts the camera.
func drag(relative: Vector2) -> void:
	_stop_view_tween()
	_idle = 0.0
	turntable.rotation.y += relative.x * 0.008 * sensitivity
	pitch = clampf(pitch + relative.y * 0.004 * sensitivity, 0.02, 1.2)


func pinch(factor: float) -> void:
	_idle = 0.0
	zoom = clampf(zoom / factor, 0.7, 1.5)


func next_view() -> void:
	_stop_view_tween()
	_view = (_view + 1) % VIEWS.size()
	_idle = 0.0
	var v: Array = VIEWS[_view]
	var turn := turntable.rotation.y
	_view_tween = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_view_tween.tween_property(self, "yaw", yaw + wrapf(v[1] - yaw, -PI, PI), 0.8)
	_view_tween.tween_property(self, "pitch", v[2], 0.8)
	_view_tween.tween_property(self, "zoom", v[3], 0.8)
	_view_tween.tween_property(turntable, "rotation:y", turn - wrapf(turn, -PI, PI), 0.8)


func _stop_view_tween() -> void:
	if _view_tween != null:
		_view_tween.kill()


func _process(delta: float) -> void:
	_idle += delta
	if _idle > IDLE_AFTER:
		# Ease into the spin so it never starts with a jolt.
		turntable.rotation.y += IDLE_SPIN * clampf((_idle - IDLE_AFTER) * 0.6, 0.0, 1.0) * delta
	_mirror_table.rotation.y = turntable.rotation.y
	var k := 1.0 - exp(-6.0 * delta)
	_shift_now = lerpf(_shift_now, shift, k)
	_zoom_now = lerpf(_zoom_now, zoom * _distance, k) if _zoom_now > 1.5 else zoom * _distance
	var target := Vector3(0.0, _height, 0.0)
	var offset := Vector3(sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch)) * _zoom_now
	camera.position = target + offset
	camera.look_at(target, Vector3.UP)
	camera.position += camera.basis.x * _shift_now * _zoom_now / 8.4


func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.012, 0.018, 0.035)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.30, 0.36, 0.52)
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation = Vector3(-0.85, 0.7, 0.0)
	key.light_energy = 1.3
	key.light_color = Color(1.0, 0.96, 0.92)
	add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation = Vector3(-0.3, -2.4, 0.0)
	rim.light_energy = 0.9
	rim.light_color = Color(0.3, 0.6, 1.0)
	add_child(rim)


func _build_room() -> void:
	var walls := MeshKit.new()
	var glow := MeshKit.new()
	var sides := 16
	for i in sides:
		var a := TAU * i / sides
		var b := TAU * (i + 1) / sides
		var p := Vector3(cos(a), 0, sin(a)) * 16.0
		var q := Vector3(cos(b), 0, sin(b)) * 16.0
		var up := Vector3(0, 7.0, 0)
		var shade := Color(0.035, 0.05, 0.09) if i % 2 == 0 else Color(0.02, 0.03, 0.055)
		walls.quad(p, q, q + up, p + up, shade, Vector3(p.x * 2.0, 3.0, p.z * 2.0))
		# Vertical light bar at each corner, and a thin line round the room.
		glow.box(p * 0.985 + Vector3(0, 2.8, 0), Vector3(0.09, 3.6, 0.09), BLUE)
		var mid := (p + q) * 0.5 * 0.985
		glow.box(mid + Vector3(0, 0.9, 0), Vector3((q - p).length() * 0.9, 0.04, 0.04), BLUE.darkened(0.35),
			Basis(Vector3.UP, atan2(-(q - p).z, (q - p).x)))
	# Ceiling light panels.
	for x in [-3.0, 0.0, 3.0]:
		glow.box(Vector3(x, 6.6, 0.0), Vector3(0.5, 0.04, 6.0), Color(0.85, 0.92, 1.0))
	walls.add_to(self, MeshKit.material(0.9))
	glow.add_to(self, MeshKit.material(1.0, 0.0, true))

	# Glossy floor: slightly see-through, so the mirrored vehicle shows in it.
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(34.0, 34.0)
	var gloss := StandardMaterial3D.new()
	gloss.albedo_color = Color(0.015, 0.022, 0.04, 0.84)
	gloss.roughness = 0.35
	gloss.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gloss.render_priority = -1
	floor_mesh.material = gloss
	var floor_node := MeshInstance3D.new()
	floor_node.mesh = floor_mesh
	add_child(floor_node)

	# Turntable rings with a soft halo, drawn additively.
	var ring := MeshKit.new()
	_ring(ring, 3.05, 3.11, 0.004, Color(BLUE, 1.0))
	_ring(ring, 3.11, 3.55, 0.003, Color(BLUE, 0.35), 0.0)
	_ring(ring, 2.65, 3.05, 0.003, Color(BLUE, 0.0), 0.28)
	_ring(ring, 4.6, 4.63, 0.004, Color(BLUE, 0.45))
	var add := StandardMaterial3D.new()
	add.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	add.vertex_color_use_as_albedo = true
	add.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	add.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	add.cull_mode = BaseMaterial3D.CULL_DISABLED
	ring.add_to(self, add)


## Flat ring whose alpha runs from the colour's own at `r0` to `outer_alpha`.
func _ring(k: MeshKit, r0: float, r1: float, y: float, color: Color, outer_alpha := -1.0) -> void:
	var far := Color(color, color.a if outer_alpha < 0.0 else outer_alpha)
	for i in 48:
		var a := Vector3(cos(TAU * i / 48.0), 0, sin(TAU * i / 48.0))
		var b := Vector3(cos(TAU * (i + 1) / 48.0), 0, sin(TAU * (i + 1) / 48.0))
		var up := Vector3(0, y, 0)
		for corner in [[a * r0, color], [a * r1, far], [b * r1, far], [a * r0, color], [b * r1, far], [b * r0, color]]:
			k.verts.append(corner[0] + up)
			k.normals.append(Vector3.UP)
			k.colors.append(corner[1])
