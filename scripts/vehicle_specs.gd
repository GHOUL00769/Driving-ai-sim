class_name VehicleSpecs
extends RefCounted
## How every vehicle drives and drinks, and which instrument panel it has. The
## original sedan and motorcycle keep exactly the numbers they always had.
##
## mass kg; top km/h; pull m/s2 in first gear; brake (1 = the sedan's, or the
## motorcycle's for two-wheelers); circle m, the turning circle aimed for;
## steer, how fast the steering answers; tank litres; burn (1 = the sedan's or
## motorcycle's thirst); reverse km/h; grip (1 = the original's); stiff, the
## suspension; offroad 0..1, how little rough ground holds it back.

const KEYS := ["kind", "mass", "top", "pull", "brake", "circle", "steer", "gears",
	"tank", "burn", "reverse", "grip", "stiff", "offroad"]

const SEDAN := ["car", 1200, 120, 5.2, 1.0, 13.8, 8.0, 5, 45, 1.0, 25, 1.0, 50, 1.0]
const MOTORCYCLE := ["moto", 190, 120, 9.0, 1.0, 10.1, 6.0, 6, 12, 1.0, 9, 1.0, 50, 0.4]

const TABLE := {
	#                          kind      mass  top  pull brake circle steer gr tank burn rev grip stiff off
	"1950s-roadster":         ["classic", 1050, 145, 4.9, 0.82, 11.5, 7.0, 4, 45, 1.15, 20, 0.92, 38, 0.25],
	"1960s-convertible":      ["classic", 1550, 155, 4.6, 0.75, 13.8, 5.5, 4, 70, 1.55, 21, 0.88, 32, 0.25],
	"1960s-microbus":         ["van",     1380, 105, 3.4, 0.70, 12.4, 5.0, 4, 40, 1.10, 18, 0.86, 34, 0.40],
	"1970s-coupe":            ["classic", 1290, 165, 5.4, 0.84, 12.8, 6.8, 4, 60, 1.35, 23, 0.94, 40, 0.25],
	"1970s-hatchback":        ["classic",  880, 140, 4.5, 0.86, 10.4, 7.6, 4, 38, 0.80, 24, 0.93, 42, 0.30],
	"1970s-pickup-truck":     ["classic", 1750, 130, 4.2, 0.72, 14.6, 5.0, 4, 75, 1.60, 20, 0.90, 44, 0.75],
	"1970s-sedan":            ["classic", 1420, 150, 4.4, 0.78, 13.4, 5.8, 4, 65, 1.40, 22, 0.90, 34, 0.30],
	"1980s-sports-car":       ["sport",   1220, 188, 7.0, 1.08, 11.6, 9.4, 5, 55, 1.35, 26, 1.06, 66, 0.15],
	"armored-truck":          ["truck",   6500,  95, 2.7, 0.55, 17.0, 4.0, 6, 150, 3.4, 12, 0.92, 78, 0.55],
	"car-transporter-light":  ["truck",  12500,  88, 2.35, 0.46, 39.0, 3.0, 8, 300, 4.6, 9, 0.90, 82, 0.20],
	"cargo_van_cream":        ["van",     1900, 135, 3.9, 0.82, 12.8, 5.8, 5, 70, 1.40, 21, 0.94, 52, 0.40],
	"cargo_van_olive":        ["van",     2050, 128, 3.7, 0.79, 12.9, 5.4, 6, 80, 1.48, 19, 0.95, 56, 0.50],
	"city-bus":               ["bus",    11000,  90, 2.25, 0.52, 24.0, 3.2, 6, 250, 4.0, 10, 0.90, 46, 0.20],
	"classic-car-light":      ["classic", 1330, 110, 3.6, 0.62, 13.0, 4.8, 3, 42, 1.30, 16, 0.82, 30, 0.35],
	"concrete-mixer-truck-light": ["truck", 13500, 82, 2.4, 0.47, 23.0, 3.1, 8, 220, 4.8, 9, 0.92, 84, 0.55],
	"convertible":            ["car",     1320, 172, 5.8, 1.02, 11.4, 8.6, 5, 55, 1.15, 25, 1.02, 58, 0.20],
	"coupe_crimson":          ["sport",   1250, 182, 6.4, 1.06, 11.2, 9.0, 6, 50, 1.20, 26, 1.05, 62, 0.18],
	"coupe_silver":           ["car",     1230, 168, 5.6, 1.00, 11.3, 8.4, 5, 52, 1.05, 25, 1.01, 55, 0.22],
	"dragster":               ["race",     950, 215, 10.5, 0.70, 30.0, 5.0, 4, 30, 3.5, 6, 1.20, 90, 0.05],
	"dune-buggy":             ["sport",    720, 135, 6.6, 0.95, 9.4, 9.6, 4, 30, 0.90, 24, 0.96, 34, 0.98],
	"electric-car":           ["car",     1650, 158, 6.2, 1.10, 11.0, 8.8, 1, 50, 0.70, 22, 1.02, 54, 0.25],
	"fire-truck":             ["truck",  10500, 105, 3.1, 0.62, 20.0, 3.6, 6, 200, 4.2, 11, 0.94, 80, 0.40],
	"food-truck-light":       ["van",     3400, 100, 2.9, 0.66, 16.0, 4.2, 5, 100, 2.1, 14, 0.90, 60, 0.30],
	"garbage-truck-light":    ["truck",  12000,  85, 2.3, 0.48, 21.0, 3.3, 7, 220, 4.5, 11, 0.91, 82, 0.40],
	"ice-cream-truck-light":  ["van",     2900, 102, 3.0, 0.68, 14.4, 4.4, 5, 80, 1.85, 15, 0.89, 55, 0.30],
	"lowrider":               ["classic", 1680, 142, 4.8, 0.74, 13.6, 6.2, 4, 68, 1.70, 18, 0.86, 26, 0.05],
	"monster-truck":          ["suv",     4500, 118, 5.0, 0.68, 14.8, 4.6, 4, 140, 3.8, 18, 1.04, 30, 1.00],
	"moped-light":            ["scooter",   80,  55, 4.0, 0.62, 7.6, 7.5, 1, 5, 0.35, 5, 0.86, 50, 0.35],
	"motorcycle-light":       ["moto",     155, 138, 10.2, 1.05, 9.6, 6.8, 6, 14, 0.90, 8, 1.03, 50, 0.45],
	"muscle-car":             ["sport",   1650, 192, 7.8, 0.92, 13.4, 7.0, 4, 75, 2.20, 24, 0.97, 50, 0.20],
	"muscle_gold":            ["sport",   1610, 196, 8.1, 0.94, 13.2, 7.2, 5, 72, 2.10, 24, 0.99, 54, 0.20],
	"muscle_teal":            ["sport",   1680, 186, 7.5, 0.90, 13.5, 6.8, 4, 78, 2.25, 23, 0.96, 46, 0.22],
	"off-road-4x4":           ["suv",     1850, 140, 4.6, 0.88, 11.8, 6.2, 5, 85, 1.65, 20, 1.00, 36, 0.97],
	"pickup_blue":            ["suv",     1980, 155, 4.7, 0.86, 13.4, 5.8, 5, 80, 1.55, 22, 0.97, 54, 0.75],
	"pickup_red":             ["suv",     2080, 150, 4.9, 0.84, 13.6, 5.6, 6, 90, 1.68, 21, 0.98, 58, 0.80],
	"police-car":             ["car",     1600, 185, 6.6, 1.15, 11.8, 8.8, 6, 70, 1.45, 28, 1.07, 62, 0.35],
	"race-car":               ["race",     780, 225, 9.6, 1.40, 13.0, 11.5, 6, 60, 2.60, 12, 1.22, 95, 0.02],
	"rally-car":              ["sport",   1180, 190, 7.6, 1.18, 10.6, 11.0, 6, 55, 1.60, 24, 1.10, 48, 0.85],
	"scooter":                ["scooter",  115,  85, 5.6, 0.80, 7.9, 7.8, 1, 7, 0.45, 5, 0.90, 50, 0.30],
	"sedan_classic":          ["car",     1340, 162, 4.8, 0.96, 12.4, 7.4, 5, 55, 1.08, 24, 1.00, 48, 0.30],
	"semi-truck":             ["truck",  15500,  90, 2.2, 0.43, 41.0, 2.8, 8, 400, 5.2, 8, 0.90, 86, 0.15],
	"sports-car":             ["sport",   1120, 200, 8.4, 1.25, 11.0, 10.6, 6, 58, 1.75, 25, 1.14, 74, 0.08],
	"suv":                    ["suv",     1780, 165, 4.8, 0.94, 12.4, 6.6, 6, 70, 1.40, 23, 1.00, 48, 0.65],
	"suv_green":              ["suv",     1860, 158, 4.6, 0.92, 12.2, 6.4, 5, 75, 1.48, 22, 1.01, 42, 0.80],
	"suv_tan":                ["suv",     1720, 170, 5.1, 0.97, 12.3, 7.0, 6, 66, 1.36, 24, 1.00, 52, 0.55],
	"tanker-truck-light":     ["truck",  14500,  84, 2.25, 0.44, 26.0, 2.9, 8, 300, 4.9, 9, 0.88, 84, 0.25],
	"taxi":                   ["car",     1450, 152, 4.5, 0.98, 10.8, 7.2, 5, 60, 0.95, 24, 0.99, 44, 0.30],
	"tuk-tuk":                ["scooter",  420,  65, 3.2, 0.68, 7.0, 6.5, 4, 11, 0.40, 10, 0.84, 46, 0.35],
}

# Engine character and cornering by kind: idle, launch and redline rpm, seconds
# per gear change, spread between first and top gear, cornering limit m/s2.
const KINDS := {
	"car": [850, 2500, 6500, 0.25, 3.9, 14.0], "classic": [900, 2200, 5500, 0.38, 3.4, 11.5],
	"sport": [1000, 3800, 7800, 0.16, 3.9, 16.5], "race": [2200, 6000, 11000, 0.08, 3.2, 20.0],
	"suv": [750, 2200, 5800, 0.30, 3.9, 11.0], "van": [750, 1900, 4800, 0.34, 3.7, 10.0],
	"truck": [600, 1300, 2600, 0.55, 3.5, 7.5], "bus": [600, 1200, 2500, 0.60, 3.2, 7.0],
	"moto": [1300, 4500, 11000, 0.12, 2.7, 14.0], "scooter": [1500, 3800, 8500, 0.18, 2.8, 9.0],
}


static func spec(id: String) -> Dictionary:
	var row: Array = SEDAN if id == "sedan" else (MOTORCYCLE if id == "motorcycle" else TABLE[id])
	var out := {"id": id}
	for i in KEYS.size():
		out[KEYS[i]] = row[i]
	return out


## The Transmission configuration. The originals keep their own.
static func gearbox(id: String) -> Dictionary:
	if id == "sedan":
		return Transmission.SEDAN
	if id == "motorcycle":
		return Transmission.MOTORCYCLE
	var s := spec(id)
	var kind: Array = KINDS[s.kind]
	var ratios := []
	var count: int = s.gears
	for i in count:
		ratios.append(3.5 * pow(1.0 / kind[4], float(i) / maxi(count - 1, 1)))
	# One fixed gear (electric, twist-and-go) pulls the same from rest to the top.
	return {"top_kmh": float(s.top), "redline_kmh": s.top * 1.05, "ratios": ratios,
		"idle_rpm": float(kind[0]), "launch_rpm": float(kind[1]), "redline_rpm": float(kind[2]),
		"accel_first": float(s.pull), "engine_brake": 1.5, "shift_time": kind[3]}


static func tank(id: String) -> Dictionary:
	var s := spec(id)
	var base: Dictionary = FuelTank.MOTORCYCLE if s.kind in ["moto", "scooter"] else FuelTank.SEDAN
	var k: float = s.burn
	return {"litres": float(s.tank), "idle": base.idle * k, "revs": base.revs * k, "work": base.work * k}
