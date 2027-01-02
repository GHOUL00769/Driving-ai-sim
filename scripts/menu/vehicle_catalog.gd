class_name VehicleCatalog
extends RefCounted
## The vehicles that exist in the game: the original two, then the processed
## models. The performance figures were measured with the game's own physics on
## flat ground; tests/measure.gd and tests/fleet_test.gd fail the build if they
## stop matching.

const VEHICLES := [
	{"id": "sedan", "name": "Sedan", "type": "Car · rear-wheel drive · 5 gears",
		"top_kmh": 120.0, "accel_s": 3.00, "brake_m": 7.53, "circle_m": 13.83},
	{"id": "motorcycle", "name": "Motorcycle", "type": "Motorcycle · leans into turns · 6 gears",
		"top_kmh": 120.0, "accel_s": 1.52, "brake_m": 2.55, "circle_m": 10.12},
]

# Refined, but not offered: pedals and a standing scooter need their own riding.
const NOT_SOLD := ["mountain-bike", "e-scooter"]

# Where the file name does not make a good vehicle name.
const NAMES := {
	"sedan_classic": "Touring Sedan", "motorcycle-light": "Street Motorcycle",
	"cargo_van_cream": "Cargo Van (cream)", "cargo_van_olive": "Cargo Van (olive)",
	"coupe_crimson": "Coupe (crimson)", "coupe_silver": "Coupe (silver)",
	"muscle_gold": "Muscle Car (gold)", "muscle_teal": "Muscle Car (teal)",
	"pickup_blue": "Pickup (blue)", "pickup_red": "Pickup (red)",
	"suv_green": "SUV (green)", "suv_tan": "SUV (tan)", "suv": "SUV",
	"off-road-4x4": "Off-road 4x4",
}

static var _all: Array = []


# key, label, unit format, whether a smaller number is better
const METRICS := [
	["top_kmh", "Top speed", "%.0f km/h", false],
	["accel_s", "Acceleration 0–40 km/h", "%.1f s", true],
	["circle_m", "Handling: turning circle", "%.1f m", true],
	["brake_m", "Braking 40–0 km/h", "%.1f m", true],
]


static func all() -> Array:
	if _all.is_empty():
		_all = VEHICLES.duplicate()
		for model in ModelData.MODELS:
			if model.id in NOT_SOLD:
				continue
			var bike: bool = model.category == "Motorcycle"
			var kind: String = "Car" if model.category == "Car (other body)" else model.category
			if model.category == "Other road vehicle":
				kind = "Road vehicle"
			# Figures come from the test; an unmeasured model borrows its class's.
			var base: Dictionary = VEHICLES[1 if bike else 0]
			var f: Array = FleetFigures.FIGURES.get(model.id,
				[base.top_kmh, base.accel_s, base.brake_m, base.circle_m])
			var spec := VehicleSpecs.spec(model.id)
			var box := "%d gears" % spec.gears if spec.gears > 1 else "single speed"
			_all.append({"id": model.id, "name": _name(model.id),
				"type": "%s · %s · %s kg" % [kind, box, _thousands(spec.mass)],
				"top_kmh": f[0], "accel_s": f[1], "brake_m": f[2], "circle_m": f[3]})
	return _all


static func _name(id: String) -> String:
	if NAMES.has(id):
		return NAMES[id]
	var words := Array(id.trim_suffix("-light").replace("_", "-").split("-"))
	return " ".join(words.map(func(w: String) -> String: return w.left(1).to_upper() + w.substr(1)))


static func _thousands(value: int) -> String:
	return Wallet.text(value).trim_prefix("$")


static func info(index: int) -> Dictionary:
	return all()[index]


## Whether this one is ridden (Motorcycle) rather than driven (Car).
static func is_bike(id: String) -> bool:
	if id == "motorcycle":
		return true
	for model in ModelData.MODELS:
		if model.id == id:
			return model.category == "Motorcycle"
	return false


static func count() -> int:
	return all().size()


static func ids() -> Array:
	return all().map(func(v: Dictionary) -> String: return v.id)


## 0..1 compared with the best vehicle in the garage, for the bar graphs.
static func score(index: int, key: String, lower_is_better: bool) -> float:
	var values := all().map(func(v: Dictionary) -> float: return v[key])
	var mine: float = all()[index][key]
	if lower_is_better:
		return clampf(values.min() / maxf(mine, 0.001), 0.0, 1.0)
	return clampf(mine / maxf(values.max(), 0.001), 0.0, 1.0)


## A display-only copy of the in-game 3D model, standing on y = 0. Long
## vehicles are shown smaller, so that they fit the showroom.
static func build_model(index: int) -> Node3D:
	var holder := Node3D.new()
	var id: String = all()[index].id
	var shadow_size := Vector2(1.1, 2.4)
	if id == "sedan":
		var body := CarModel.new()
		body.position.y = 0.69
		holder.add_child(body)
		var wheel := Car.wheel_mesh()
		for x in [-0.85, 0.85]:
			for z in [-1.35, 1.35]:
				var mi := MeshInstance3D.new()
				mi.mesh = wheel
				mi.position = Vector3(x, 0.34, z)
				holder.add_child(mi)
		holder.set_meta("size", Vector3(1.8, 1.5, 4.0))
		return holder
	if id == "motorcycle":
		holder.add_child(BikeModel.new())
		holder.set_meta("size", Vector3(0.8, 1.5, 2.0))
	else:
		var model := PackModel.new(id)
		var size := model.box.size
		var shrink := minf(1.0, 6.5 / size.z)
		model.scale = Vector3.ONE * shrink
		# Centred on the turntable.
		model.position.z = -model.box.get_center().z * shrink
		holder.add_child(model)
		holder.set_meta("size", size * shrink)
		shadow_size = Vector2(size.x + 0.3, size.z + 0.4) * shrink
	var shadow := MeshKit.blob_shadow(shadow_size)
	shadow.position.y = 0.03
	holder.add_child(shadow)
	return holder
