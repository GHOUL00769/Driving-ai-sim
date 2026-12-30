class_name VehicleCatalog
extends RefCounted
## The vehicles that exist in the game, in the order main.gd creates them.
## The performance figures were measured with the game's own physics on flat
## ground; tests/measure.gd fails the build if they stop matching.

const VEHICLES := [
	{"id": "sedan", "name": "Sedan", "type": "Car · rear-wheel drive · 5 gears",
		"top_kmh": 120.0, "accel_s": 3.00, "brake_m": 7.53, "circle_m": 13.83},
	{"id": "motorcycle", "name": "Motorcycle", "type": "Motorcycle · leans into turns · 6 gears",
		"top_kmh": 120.0, "accel_s": 1.52, "brake_m": 2.55, "circle_m": 10.12},
]

# key, label, unit format, whether a smaller number is better
const METRICS := [
	["top_kmh", "Top speed", "%.0f km/h", false],
	["accel_s", "Acceleration 0–40 km/h", "%.1f s", true],
	["circle_m", "Handling: turning circle", "%.1f m", true],
	["brake_m", "Braking 40–0 km/h", "%.1f m", true],
]


static func count() -> int:
	return VEHICLES.size()


static func ids() -> Array:
	return VEHICLES.map(func(v: Dictionary) -> String: return v.id)


## 0..1 compared with the best vehicle in the garage, for the bar graphs.
static func score(index: int, key: String, lower_is_better: bool) -> float:
	var values := VEHICLES.map(func(v: Dictionary) -> float: return v[key])
	var mine: float = VEHICLES[index][key]
	if lower_is_better:
		return clampf(values.min() / maxf(mine, 0.001), 0.0, 1.0)
	return clampf(mine / maxf(values.max(), 0.001), 0.0, 1.0)


## A display-only copy of the in-game 3D model, standing on y = 0.
static func build_model(index: int) -> Node3D:
	var holder := Node3D.new()
	if VEHICLES[index].id == "sedan":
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
	else:
		holder.add_child(BikeModel.new())
		var shadow := MeshKit.blob_shadow(Vector2(1.1, 2.4))
		shadow.position.y = 0.03
		holder.add_child(shadow)
	return holder
