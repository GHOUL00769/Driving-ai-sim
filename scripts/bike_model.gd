class_name BikeModel
extends Node3D
## Visual model of the motorcycle and rider. Ground is y = 0, faces -Z.

const PAINT := Color(0.05, 0.28, 0.78)
const DARK := Color(0.06, 0.06, 0.07)
const METAL := Color(0.72, 0.74, 0.78)

var wheels: Array[Node3D] = []
var _rider: MeshInstance3D


func _ready() -> void:
	var paint := MeshKit.material(0.28, 0.25)
	var matte := MeshKit.material(0.8)
	for z in [-0.72, 0.70]:
		_wheel(Vector3(0, 0.33, z), matte)
	var k := MeshKit.new()
	k.ellipsoid(Vector3(0, 0.82, -0.16), Vector3(0.17, 0.15, 0.32), PAINT)            # tank
	k.ellipsoid(Vector3(0, 0.90, -0.62), Vector3(0.14, 0.14, 0.15), PAINT)            # headlamp cowl
	k.box(Vector3(0, 0.78, 0.55), Vector3(0.20, 0.13, 0.42), PAINT, Basis(Vector3.RIGHT, -0.22))  # tail
	k.box(Vector3(0, 0.69, -0.74), Vector3(0.17, 0.05, 0.40), PAINT)                   # front fender
	for s in [-1.0, 1.0]:
		k.box(Vector3(s * 0.15, 0.62, -0.20), Vector3(0.04, 0.22, 0.40), PAINT)       # side panels
	k.add_to(self, paint)

	var m := MeshKit.new()
	m.box(Vector3(0, 0.78, 0.22), Vector3(0.22, 0.09, 0.46), DARK)                     # seat
	m.box(Vector3(0, 0.44, -0.05), Vector3(0.24, 0.28, 0.36), Color(0.25, 0.26, 0.28)) # engine
	for i in 4:
		m.box(Vector3(0, 0.36 + i * 0.07, -0.05), Vector3(0.30, 0.02, 0.40), METAL.darkened(0.45))
	for s in [-1.0, 1.0]:
		m.tube(Vector3(s * 0.10, 0.33, -0.72), Vector3(s * 0.10, 0.98, -0.50), 0.025, 0.025, 6, METAL)
		m.tube(Vector3(s * 0.11, 0.34, 0.70), Vector3(s * 0.11, 0.52, 0.10), 0.03, 0.03, 5, DARK)
		m.tube(Vector3(s * 0.04, 1.00, -0.48), Vector3(s * 0.34, 1.02, -0.40), 0.018, 0.018, 6, METAL)
		m.tube(Vector3(s * 0.26, 1.015, -0.42), Vector3(s * 0.36, 1.02, -0.39), 0.028, 0.028, 6, DARK)
		m.tube(Vector3(s * 0.22, 1.02, -0.43), Vector3(s * 0.33, 1.16, -0.48), 0.008, 0.008, 4, DARK)
		m.box(Vector3(s * 0.34, 1.17, -0.48), Vector3(0.11, 0.06, 0.02), DARK)          # mirrors
	m.tube(Vector3(0.13, 0.34, -0.20), Vector3(0.17, 0.36, 0.55), 0.035, 0.035, 8, METAL.darkened(0.25))
	m.tube(Vector3(0.17, 0.36, 0.50), Vector3(0.18, 0.46, 0.95), 0.06, 0.07, 8, METAL)  # exhaust
	m.box(Vector3(0, 1.00, -0.47), Vector3(0.14, 0.03, 0.09), DARK)                     # instruments
	m.add_to(self, matte)

	var l := MeshKit.new()
	l.ellipsoid(Vector3(0, 0.88, -0.76), Vector3(0.075, 0.075, 0.035), Color(1.0, 0.96, 0.84), 8, 4)
	l.box(Vector3(0, 0.80, 0.78), Vector3(0.10, 0.06, 0.03), Color(0.9, 0.05, 0.04))
	l.add_to(self, MeshKit.material(0.4, 0.0, true))

	_rider = rider(self, matte)


## The rider, seated for this model's handlebars; other bikes borrow it.
static func rider(parent: Node3D, material: Material) -> MeshInstance3D:
	var r := MeshKit.new()
	var jacket := Color(0.16, 0.17, 0.20)
	var jeans := Color(0.13, 0.18, 0.30)
	r.ellipsoid(Vector3(0, 1.12, 0.06), Vector3(0.20, 0.30, 0.17), jacket)
	r.ellipsoid(Vector3(0, 1.50, -0.05), Vector3(0.15, 0.15, 0.17), Color(0.85, 0.85, 0.87))  # helmet
	r.box(Vector3(0, 1.50, -0.205), Vector3(0.22, 0.07, 0.03), DARK)                           # visor
	for s in [-1.0, 1.0]:
		r.tube(Vector3(s * 0.20, 1.28, 0.0), Vector3(s * 0.28, 1.12, -0.18), 0.065, 0.055, 6, jacket)
		r.tube(Vector3(s * 0.28, 1.12, -0.18), Vector3(s * 0.31, 1.02, -0.40), 0.052, 0.042, 6, jacket)
		r.tube(Vector3(s * 0.12, 0.88, 0.20), Vector3(s * 0.21, 0.80, -0.20), 0.085, 0.07, 6, jeans)
		r.tube(Vector3(s * 0.21, 0.80, -0.20), Vector3(s * 0.20, 0.38, -0.08), 0.065, 0.05, 6, jeans)
		r.box(Vector3(s * 0.20, 0.34, -0.12), Vector3(0.10, 0.08, 0.22), DARK)                 # boots
	return r.add_to(parent, material)


func set_first_person(on: bool) -> void:
	_rider.visible = not on


func _wheel(pos: Vector3, material: Material) -> void:
	var node := Node3D.new()
	node.position = pos
	add_child(node)
	var k := MeshKit.new()
	for i in 14:
		var a := TAU * i / 14.0
		var b := TAU * (i + 1) / 14.0
		k.tube(Vector3(0, cos(a), sin(a)) * 0.26, Vector3(0, cos(b), sin(b)) * 0.26, 0.07, 0.07, 6, DARK, false)
		k.tube(Vector3(0, cos(a), sin(a)) * 0.19, Vector3(0, cos(b), sin(b)) * 0.19, 0.022, 0.022, 4, METAL, false)
	for i in 6:
		var a := TAU * i / 6.0
		k.tube(Vector3.ZERO, Vector3(0, cos(a), sin(a)) * 0.19, 0.018, 0.012, 4, METAL, false)
	k.tube(Vector3(-0.07, 0, 0), Vector3(0.07, 0, 0), 0.05, 0.05, 8, METAL)
	k.add_to(node, material)
	wheels.append(node)
