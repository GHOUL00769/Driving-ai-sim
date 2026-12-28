class_name CarModel
extends Node3D
## Visual model of the sedan (no physics). Ground is at y = -0.69 and the car
## faces -Z. Glass is hidden in first person.

const PAINT := Color(0.72, 0.06, 0.07)
const TRIM := Color(0.06, 0.06, 0.07)
const CABIN := Color(0.13, 0.13, 0.15)

# z, half width, bottom, top  (front to back, with raised wheel arches)
const BODY := [[-2.18, 0.70, -0.36, -0.10], [-2.02, 0.86, -0.44, 0.00], [-1.75, 0.90, -0.44, 0.05],
	[-1.72, 0.91, 0.02, 0.06], [-1.35, 0.91, 0.04, 0.10], [-0.98, 0.91, 0.02, 0.13],
	[-0.95, 0.90, -0.46, 0.14], [0.95, 0.90, -0.46, 0.20], [0.98, 0.91, 0.02, 0.20],
	[1.35, 0.91, 0.04, 0.21], [1.72, 0.91, 0.02, 0.21], [1.75, 0.90, -0.42, 0.20],
	[2.05, 0.86, -0.42, 0.17], [2.18, 0.76, -0.30, 0.12]]

var steering_wheel: Node3D
var needle: Node3D
var _glass: MeshInstance3D


func _ready() -> void:
	var paint := MeshKit.material(0.28, 0.2)
	var matte := MeshKit.material(0.85)
	var lamps := MeshKit.material(0.4, 0.0, true)
	_build_body(paint)
	_build_trim(matte, lamps)
	_build_interior(matte, lamps)
	var shadow := MeshKit.blob_shadow(Vector2(2.6, 5.0))
	shadow.position.y = -0.66
	add_child(shadow)


func set_first_person(on: bool) -> void:
	_glass.visible = not on


func _build_body(paint: Material) -> void:
	var k := MeshKit.new()
	for i in BODY.size() - 1:
		var a: Array = BODY[i]
		var b: Array = BODY[i + 1]
		var inside := Vector3(0, (a[2] + a[3]) * 0.5, (a[0] + b[0]) * 0.5)
		# Each side: lower flank, shoulder chamfer, then the top panel.
		for s in [-1.0, 1.0]:
			var la := Vector3(s * a[1] * 0.96, a[2], a[0])
			var ma := Vector3(s * a[1], a[3] - 0.10, a[0])
			var ha := Vector3(s * (a[1] - 0.10), a[3], a[0])
			var lb := Vector3(s * b[1] * 0.96, b[2], b[0])
			var mb := Vector3(s * b[1], b[3] - 0.10, b[0])
			var hb := Vector3(s * (b[1] - 0.10), b[3], b[0])
			k.quad(la, lb, mb, ma, PAINT, inside)
			k.quad(ma, mb, hb, ha, PAINT.lightened(0.06), inside)
		# The cabin floor region stays open so the interior is visible.
		if not is_equal_approx(a[0], -0.95):
			k.quad(Vector3(-a[1] + 0.10, a[3], a[0]), Vector3(a[1] - 0.10, a[3], a[0]),
				Vector3(b[1] - 0.10, b[3], b[0]), Vector3(-b[1] + 0.10, b[3], b[0]), PAINT, inside)
	for end in [BODY[0], BODY[BODY.size() - 1]]:
		k.quad(Vector3(-end[1], end[2], end[0]), Vector3(end[1], end[2], end[0]),
			Vector3(end[1] - 0.10, end[3], end[0]), Vector3(-end[1] + 0.10, end[3], end[0]), PAINT, Vector3.ZERO)
	# Roof and pillars.
	k.box(Vector3(0, 0.75, 0.22), Vector3(1.34, 0.07, 1.05), PAINT)
	for s in [-1.0, 1.0]:
		k.tube(Vector3(s * 0.80, 0.14, -0.92), Vector3(s * 0.66, 0.74, -0.30), 0.04, 0.035, 4, PAINT)
		k.tube(Vector3(s * 0.82, 0.19, 0.22), Vector3(s * 0.67, 0.74, 0.22), 0.045, 0.035, 4, TRIM)
		k.tube(Vector3(s * 0.79, 0.20, 1.28), Vector3(s * 0.65, 0.74, 0.74), 0.09, 0.05, 4, PAINT)
		k.box(Vector3(s * 0.98, 0.20, -0.82), Vector3(0.18, 0.12, 0.10), PAINT)     # mirrors
		k.box(Vector3(s * 0.90, -0.06, -0.10), Vector3(0.03, 0.04, 0.20), Color(0.8, 0.8, 0.82))
		k.box(Vector3(s * 0.90, -0.06, 0.70), Vector3(0.03, 0.04, 0.20), Color(0.8, 0.8, 0.82))
	k.add_to(self, paint)

	var g := MeshKit.new()
	var tint := Color(0.16, 0.24, 0.32, 0.55)
	var c := Vector3(0, 0.4, 0.2)
	g.quad(Vector3(-0.78, 0.15, -0.90), Vector3(0.78, 0.15, -0.90), Vector3(0.65, 0.73, -0.30), Vector3(-0.65, 0.73, -0.30), tint, c)
	g.quad(Vector3(-0.77, 0.21, 1.24), Vector3(0.77, 0.21, 1.24), Vector3(0.64, 0.73, 0.74), Vector3(-0.64, 0.73, 0.74), tint, c)
	for s in [-1.0, 1.0]:
		g.quad(Vector3(s * 0.81, 0.17, -0.82), Vector3(s * 0.82, 0.20, 1.18), Vector3(s * 0.66, 0.73, 0.73), Vector3(s * 0.66, 0.73, -0.28), tint, c)
	var glass := MeshKit.material(0.05, 0.3)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_glass = g.add_to(self, glass)


func _build_trim(matte: Material, lamps: Material) -> void:
	var k := MeshKit.new()
	k.box(Vector3(0, -0.30, -2.17), Vector3(1.1, 0.16, 0.08), TRIM)       # grille
	k.box(Vector3(0, -0.40, -2.14), Vector3(1.66, 0.10, 0.14), TRIM)      # front splitter
	k.box(Vector3(0, -0.34, 2.16), Vector3(1.66, 0.18, 0.12), TRIM)       # rear bumper
	k.box(Vector3(0, -0.02, 2.20), Vector3(0.46, 0.14, 0.02), Color(0.92, 0.92, 0.88))  # plate
	for s in [-1.0, 1.0]:
		k.tube(Vector3(s * 0.55, -0.36, 2.10), Vector3(s * 0.55, -0.36, 2.26), 0.055, 0.055, 6, Color(0.6, 0.6, 0.62))
		k.box(Vector3(s * 0.88, -0.45, 0.0), Vector3(0.08, 0.08, 1.9), TRIM)
	k.add_to(self, matte)
	var l := MeshKit.new()
	for s in [-1.0, 1.0]:
		l.box(Vector3(s * 0.58, -0.14, -2.165), Vector3(0.36, 0.11, 0.05), Color(1.0, 0.97, 0.86))
		l.box(Vector3(s * 0.62, 0.05, 2.185), Vector3(0.34, 0.09, 0.04), Color(0.9, 0.05, 0.04))
		l.box(Vector3(s * 0.83, -0.12, -2.02), Vector3(0.10, 0.07, 0.10), Color(1.0, 0.6, 0.1))
	l.add_to(self, lamps)


func _build_interior(matte: Material, lamps: Material) -> void:
	var k := MeshKit.new()
	k.box(Vector3(0, -0.40, 0.15), Vector3(1.66, 0.06, 2.0), TRIM)                 # floor
	k.box(Vector3(0, 0.04, -0.76), Vector3(1.62, 0.18, 0.34), CABIN)               # dashboard
	k.box(Vector3(-0.38, 0.16, -0.70), Vector3(0.40, 0.09, 0.16), CABIN.darkened(0.3))  # cluster hood
	k.box(Vector3(0.06, 0.02, -0.57), Vector3(0.30, 0.18, 0.04), Color(0.05, 0.08, 0.12))  # screen
	k.box(Vector3(0, -0.18, -0.30), Vector3(0.24, 0.22, 0.80), CABIN)              # console
	k.tube(Vector3(0, -0.08, -0.20), Vector3(0, 0.08, -0.22), 0.02, 0.035, 6, Color(0.7, 0.7, 0.72))
	for s in [-1.0, 1.0]:
		k.box(Vector3(s * 0.42, -0.24, 0.30), Vector3(0.52, 0.16, 0.55), CABIN)
		k.box(Vector3(s * 0.42, 0.04, 0.58), Vector3(0.52, 0.62, 0.14), CABIN, Basis(Vector3.RIGHT, 0.18))
		k.box(Vector3(s * 0.42, 0.42, 0.66), Vector3(0.24, 0.16, 0.10), CABIN)
		k.box(Vector3(s * 0.83, -0.06, 0.10), Vector3(0.06, 0.40, 1.9), CABIN)       # door cards
	k.box(Vector3(0, -0.12, 0.98), Vector3(1.60, 0.40, 0.30), CABIN)               # rear bench
	k.box(Vector3(0, 0.71, 0.22), Vector3(1.28, 0.02, 1.0), Color(0.55, 0.54, 0.52))  # headliner
	k.add_to(self, matte)

	steering_wheel = Node3D.new()
	steering_wheel.position = Vector3(-0.38, 0.09, -0.50)
	steering_wheel.rotation.x = -0.35
	add_child(steering_wheel)
	var w := MeshKit.new()
	for i in 16:
		var a := TAU * i / 16.0
		var b := TAU * (i + 1) / 16.0
		w.tube(Vector3(cos(a), sin(a), 0) * 0.17, Vector3(cos(b), sin(b), 0) * 0.17, 0.018, 0.018, 5, TRIM, false)
	w.box(Vector3.ZERO, Vector3(0.32, 0.03, 0.02), TRIM)
	w.box(Vector3(0, -0.08, 0), Vector3(0.03, 0.16, 0.02), TRIM)
	w.box(Vector3.ZERO, Vector3(0.09, 0.07, 0.04), CABIN)
	w.add_to(steering_wheel, matte)

	needle = Node3D.new()
	needle.position = Vector3(-0.38, 0.14, -0.615)
	add_child(needle)
	var n := MeshKit.new()
	n.box(Vector3(0, 0.03, 0), Vector3(0.008, 0.07, 0.005), Color(1.0, 0.35, 0.1))
	n.add_to(needle, lamps)
