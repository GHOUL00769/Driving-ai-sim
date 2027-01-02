class_name PackModel
extends Node3D
## One of the processed vehicle models. Ground is y = 0 and it faces -Z. Finds
## the wheels and steering parts, turns them, and swaps in the first-person
## file that vehicles with painted windows have.

const NEARER := 0.82        # how far from eye to pod the panel sits
const STEER_TURNS := 5.0    # steering wheel angle per radian at the road wheels

var id := ""
var info: Dictionary        # the entry in ModelData.MODELS
var box := AABB()           # everything, in model space
var wheels: Array = []      # {node, pos, radius, rest}
var eye := Vector3.ZERO
var handlebar: Node3D
var display := Vector3.ZERO    # the gear display: just ahead of the hands

var _scene: Node3D
var _first: Node3D
var _steering: Array = []   # [node, rest basis] of steering wheels
var _hidden: Array[Node3D] = []    # painted body and windows, off in first person
var _bar_rest: Transform3D
var _bar_pivot := Vector3.ZERO
var _bar_axis := Vector3.UP


static func path(ident: String, first_person := false) -> String:
	return "res://assets/vehicles/%s%s.glb" % [ident, "_fp" if first_person else ""]


func _init(ident: String) -> void:
	id = ident
	for entry in ModelData.MODELS:
		if entry.id == ident:
			info = entry
	eye = Vector3(info.eye[0], info.eye[1], info.eye[2])
	if id == "1970s-pickup-truck":
		eye.z = -0.10    # the fitted eye sat just behind the cab's rear window
	_scene = (load(path(id)) as PackedScene).instantiate()
	add_child(_scene)
	_scan(_scene, Transform3D.IDENTITY, false)
	if handlebar != null and not wheels.is_empty():
		var front: Dictionary = wheels[0]
		for w in wheels:
			if w.pos.z < front.pos.z:
				front = w
		_bar_axis = (_bar_pivot - front.pos).normalized()
	_centre()


## Some models have their origin off to one side (an open hatch or awning
## counted as width), so the vehicle is centred between its wheels instead.
func _centre() -> void:
	var off := 0.0
	for w in wheels:
		off += w.pos.x / wheels.size()
	if absf(off) < 0.02:
		return
	_scene.position.x = -off
	box.position.x -= off
	eye.x -= off
	display.x -= off
	for w in wheels:
		w.pos.x -= off


func _scan(node: Node, parent: Transform3D, in_wheel: bool) -> void:
	var here := parent
	var wheel := in_wheel
	if node is Node3D:
		here = parent * (node as Node3D).transform
		var lower := String(node.name).to_lower()
		if "gear_display" in lower:
			display = here.origin
		var steering := "steering" in lower or "handlebar" in lower
		if node is MeshInstance3D:
			var bounds: AABB = here * (node as MeshInstance3D).get_aabb()
			box = bounds if box.size == Vector3.ZERO else box.merge(bounds)
			if "body" in lower or "window" in lower:
				_hidden.append(node)
		if not in_wheel and "wheel" in lower and not steering and node is MeshInstance3D:
			var size: Vector3 = (node as MeshInstance3D).get_aabb().size
			wheels.append({"node": node, "pos": here.origin, "rest": (node as Node3D).transform,
				"radius": maxf(size.y, size.z) * 0.5})
			wheel = true
		elif _is_steering_wheel(node):
			if not node.get_parent() is VehicleWheel3D:
				_steering.append([node, (node as Node3D).basis])
		elif steering and not "column" in lower and handlebar == null and node is MeshInstance3D:
			handlebar = node
			_bar_rest = (node as Node3D).transform
			_bar_pivot = here.origin
	for child in node.get_children():
		_scan(child, here, wheel)


## `angle` is the road wheels' steering angle, positive to the left.
func steer(angle: float) -> void:
	for entry in _steering:
		entry[0].basis = entry[1] * Basis(Vector3.BACK, angle * STEER_TURNS)
	if handlebar != null:
		handlebar.transform.basis = Basis(_bar_axis, angle) * _bar_rest.basis


## Spins a wheel that no physics wheel carries, steering it if `turn` is set.
## On a handlebar vehicle a steered wheel turns about the fork, with the bars.
func roll(wheel: Dictionary, spin: float, turn: float) -> void:
	var rest: Transform3D = wheel.rest
	var basis := Basis(Vector3.RIGHT, spin) * rest.basis
	var origin: Vector3 = rest.origin
	if turn != 0.0:
		var about := Basis(_bar_axis if handlebar != null else Vector3.UP, turn)
		basis = about * basis
		if handlebar != null:
			origin = _bar_pivot + about * (origin - _bar_pivot)
	wheel.node.transform = Transform3D(basis, origin)


## Replaces the modelled, motionless instrument pod with a live one in the same
## place. Call after set_first_person(true), when a cockpit file is loaded.
func build_cluster(kind: String, top_kmh: float) -> GaugeCluster:
	var pods := find_children("*Instrument_Cluster*", "MeshInstance3D", true, false)
	var pod: MeshInstance3D = pods.back()
	for part in ["*Instrument_Cluster*", "*Needle_*", "*Gear_Display*"]:
		for node in find_children(part, "MeshInstance3D", true, false):
			node.visible = false
	var parent: Node3D = pod.get_parent()
	var bounds: AABB = pod.transform * pod.get_aabb()
	var seat: Vector3 = parent.global_transform.affine_inverse() * (global_transform * eye)
	var centre := bounds.get_center()
	var width := maxf(bounds.size.x * 1.12, centre.distance_to(seat) * GaugeCluster.MIN_SPREAD)
	# Drawn a little nearer than the pod, and that much smaller, so it looks the
	# same from the seat but no part of the dashboard can cut into it.
	var cluster := GaugeCluster.new(kind, top_kmh, width * NEARER)
	parent.add_child(cluster)
	# Just proud of the old pod's face, on the side the driver sits.
	var spot := centre + (seat - centre).normalized() * bounds.size.x * 0.11
	cluster.face_toward(seat.lerp(spot, NEARER), seat)
	if not _steering.is_empty():
		GaugeCluster.clear_wheel(steering_wheels(), find_children("*Steering_Column*", "Node3D", true, false),
			self, eye, cluster)
	return cluster


func steering_wheels() -> Array:
	return _steering.map(func(entry: Array) -> Node3D: return entry[0])


func set_first_person(on: bool) -> void:
	if not info.fp:
		return
	if on and _first == null:
		_first = (load(path(id, true)) as PackedScene).instantiate()
		_first.position = _scene.position
		add_child(_first)
		var count := _steering.size()
		_collect_steering(_first)
		if _steering.size() > count:
			steer(0.0)
	if _first != null:
		_first.visible = on
	for node in _hidden:
		node.visible = not on


## Godot's importer reads a "_wheel" ending as a hint: "x_steering_wheel" arrives
## as a VehicleWheel3D called "x_steering", with the mesh as its child.
static func _is_steering_wheel(node: Node) -> bool:
	var lower := String(node.name).to_lower()
	return "steeringwheel" in lower or "steering_wheel" in lower or lower.ends_with("_steering")


func _collect_steering(node: Node) -> void:
	if node is Node3D and _is_steering_wheel(node) and not node.get_parent() is VehicleWheel3D:
		_steering.append([node, (node as Node3D).basis])
	for child in node.get_children():
		_collect_steering(child)
