class_name WorldData
extends RefCounted
## The map itself: road network, terrain height and regions. Pure data that is
## read-only after construction, so chunk generation can use it from threads.
## North is -Z. Distances are metres.

const HALF := 4000.0           # map spans -HALF..HALF
const STEP := 10.0             # road sample spacing
const BUCKET := 128.0          # spatial hash cell for road lookups
const MAX_BLEND := 90.0        # widest cutting/embankment beside a road
const CITY_RADIUS := 430.0
const LAKE_CENTER := Vector2(1200.0, 2420.0)
const LAKE_RADIUS := 380.0
const WATER_Y := -3.0

# Packed arrays: chunk threads read these, and nested const Arrays proved unsafe.
var village_names := PackedStringArray(["Eastfield", "Lakeside", "Pinewood", "Hillcrest"])
var village_pos := PackedVector2Array([Vector2(2200, 300), Vector2(500, 2200), Vector2(-2300, 900), Vector2(1900, -1500)])
var village_height := PackedFloat32Array([6.0, 2.0, 8.0, 40.0])

# Each road is a list of (x, height, z) points. Roads join where points are equal.
const ROADS := [
	# east highway
	[Vector3(300, 0, 0), Vector3(700, 3, 60), Vector3(1200, 8, -100), Vector3(1700, 10, 100), Vector3(2200, 6, 300)],
	# lake road
	[Vector3(2200, 6, 300), Vector3(2500, 9, 900), Vector3(2100, 7, 1600), Vector3(1300, 3, 2000), Vector3(500, 2, 2200)],
	# south road
	[Vector3(0, 0, 300), Vector3(-80, 4, 800), Vector3(200, 6, 1400), Vector3(500, 2, 2200)],
	# southern forest road
	[Vector3(500, 2, 2200), Vector3(-300, 6, 2500), Vector3(-1200, 14, 2300), Vector3(-2000, 12, 1800), Vector3(-2300, 8, 900)],
	# west road
	[Vector3(-300, 0, 0), Vector3(-800, 5, -100), Vector3(-1300, 12, 250), Vector3(-1800, 9, 500), Vector3(-2300, 8, 900)],
	# western climb
	[Vector3(-2300, 8, 900), Vector3(-2700, 22, 100), Vector3(-2500, 62, -800), Vector3(-2000, 106, -1500), Vector3(-1400, 145, -2000)],
	# mountain pass
	[Vector3(-1400, 145, -2000), Vector3(-900, 172, -2500), Vector3(-300, 186, -2300), Vector3(200, 165, -2800), Vector3(900, 130, -2600), Vector3(1500, 86, -2100), Vector3(1900, 40, -1500)],
	# north road
	[Vector3(0, 0, -300), Vector3(100, 9, -800), Vector3(-300, 46, -1300), Vector3(-900, 94, -1500), Vector3(-1400, 145, -2000)],
	# east hills road
	[Vector3(1900, 40, -1500), Vector3(2500, 28, -900), Vector3(2600, 14, -200), Vector3(2200, 6, 300)],
	# farm road
	[Vector3(1900, 40, -1500), Vector3(1300, 22, -1100), Vector3(1100, 12, -600), Vector3(1200, 8, -100)],
]

# Fuel stations. u runs along the road, d away from the road's edge.
const PAD_U := 24.0            # half the frontage
const PAD_DEPTH := 28.0
const PAD_FLAT := 7.0          # ground is level this far beyond the paving
const PAD_BLEND := 16.0
const PUMPS_U := [-14.0, -8.0]
const PUMP_D := 10.0
const PUMP_REACH := 4.5
const BAY_U := Vector2(4.5, 11.5)
const BAY_D := Vector2(13.0, 22.0)
# Road index and the point it should be near.
const STATION_SITES := [[0, Vector2(950, -20)], [2, Vector2(-40, 720)], [4, Vector2(-760, -90)],
	[1, Vector2(2350, 1250)], [8, Vector2(2560, -500)]]

var station_pos := PackedVector2Array()     # on the road's centre line
var station_x := PackedVector2Array()       # direction of u
var station_z := PackedVector2Array()       # direction of d
var station_half := PackedFloat32Array()
var station_y := PackedFloat32Array()

var points: Array = []          # per road: PackedVector3Array of samples
var widths: Array[float] = []   # half width per road
var _buckets := {}              # Vector2i -> PackedInt32Array of (road<<16 | sample)
var _hills := FastNoiseLite.new()
var _ridge := FastNoiseLite.new()
var _patch := FastNoiseLite.new()


func _init() -> void:
	_hills.seed = 1337
	_hills.frequency = 0.0022
	_hills.fractal_octaves = 3
	_ridge.seed = 7
	_ridge.frequency = 0.0016
	_ridge.fractal_octaves = 4
	_patch.seed = 99
	_patch.frequency = 0.004
	for r in ROADS:
		_add_road(_sample(r), 4.5)
	# City grid: its outer ends meet the four roads that leave town.
	for k in [-300.0, -150.0, 0.0, 150.0, 300.0]:
		_add_road(_sample([Vector3(k, 0, -300), Vector3(k, 0, 0), Vector3(k, 0, 300)]), 5.0)
		_add_road(_sample([Vector3(-300, 0, k), Vector3(0, 0, k), Vector3(300, 0, k)]), 5.0)
	for site in STATION_SITES:
		_find_station(site[0], site[1])


## The straight, level stretch of this road nearest `target` with open, dry
## ground beside it, away from towns, forest and other roads.
func _find_station(road: int, target: Vector2) -> void:
	var pts: PackedVector3Array = points[road]
	var half := widths[road]
	var best := INF
	var chosen := {}
	for i in range(4, pts.size() - 4):
		var p := pts[i]
		var away := Vector2(p.x, p.z).distance_to(target)
		if away >= best:
			continue
		var before := (p - pts[i - 4]) * Vector3(1, 0, 1)
		var after := (pts[i + 4] - p) * Vector3(1, 0, 1)
		if before.normalized().dot(after.normalized()) < 0.985 or absf(pts[i + 3].y - pts[i - 3].y) > 1.8:
			continue
		var along := Vector2(pts[i + 1].x - pts[i - 1].x, pts[i + 1].z - pts[i - 1].z).normalized()
		for side in [1.0, -1.0]:
			var depth: Vector2 = Vector2(-along.y, along.x) * side
			var axis := Vector2(depth.y, -depth.x)       # keeps the site unmirrored
			if _site_is_clear(Vector2(p.x, p.z), axis, depth, half, p.y):
				best = away
				chosen = {"at": Vector2(p.x, p.z), "x": axis, "z": depth, "y": p.y}
				break
	if not chosen.is_empty():
		station_pos.append(chosen.at)
		station_x.append(chosen.x)
		station_z.append(chosen.z)
		station_half.append(half)
		station_y.append(chosen.y)


func _site_is_clear(at: Vector2, axis: Vector2, depth: Vector2, half: float, road_y: float) -> bool:
	for u in [-PAD_U, -12.0, 0.0, 12.0, PAD_U]:
		for d in [5.0, 16.0, PAD_DEPTH]:
			var p: Vector2 = at + axis * u + depth * (half + d)
			var area := region(p.x, p.y)
			if (area != "Countryside" and area != "Lake") or is_forest(p.x, p.y):
				return false
			var h := natural_height(p.x, p.y)
			if h < WATER_Y + 1.5 or absf(h - road_y) > 9.0:
				return false
			# Only its own road nearby.
			if float(road_info(p.x, p.y).dist) < half + d - 2.0:
				return false
	return true


## A point in a station's own coordinates: (u, d).
func to_station(i: int, x: float, z: float) -> Vector2:
	var rel := Vector2(x, z) - station_pos[i]
	return Vector2(rel.dot(station_x[i]), rel.dot(station_z[i]) - station_half[i])


func from_station(i: int, u: float, d: float) -> Vector2:
	return station_pos[i] + station_x[i] * u + station_z[i] * (station_half[i] + d)


## The station whose paved lot holds this point (widened by `margin`), or -1.
func station_at(x: float, z: float, margin := 0.0) -> int:
	for i in station_pos.size():
		if station_pos[i].distance_squared_to(Vector2(x, z)) > 3600.0 + margin * 200.0:
			continue
		var at := to_station(i, x, z)
		if absf(at.x) <= PAD_U + margin and at.y >= -margin and at.y <= PAD_DEPTH + margin:
			return i
	return -1


## "pump" beside a fuel pump, "bay" inside the repair bay, otherwise "".
func station_zone(x: float, z: float) -> String:
	var i := station_at(x, z)
	if i < 0:
		return ""
	var at := to_station(i, x, z)
	for u in PUMPS_U:
		if at.distance_to(Vector2(u, PUMP_D)) <= PUMP_REACH:
			return "pump"
	if at.x >= BAY_U.x and at.x <= BAY_U.y and at.y >= BAY_D.x and at.y <= BAY_D.y:
		return "bay"
	return ""


## Index of the closest station, or -1 if there are none.
func nearest_station(x: float, z: float) -> int:
	var best := -1
	for i in station_pos.size():
		if best < 0 or station_pos[i].distance_to(Vector2(x, z)) < station_pos[best].distance_to(Vector2(x, z)):
			best = i
	return best


func _sample(ctrl: Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	var n := ctrl.size()
	for i in n - 1:
		var p1: Vector3 = ctrl[i]
		var p2: Vector3 = ctrl[i + 1]
		var p0: Vector3 = ctrl[i - 1] if i > 0 else p1 * 2.0 - p2
		var p3: Vector3 = ctrl[i + 2] if i + 2 < n else p2 * 2.0 - p1
		var count := int(ceil(p1.distance_to(p2) / STEP))
		for s in count:
			var t := float(s) / count
			var p := p1.cubic_interpolate(p2, p0, p3, t)
			p.y = lerpf(p1.y, p2.y, lerpf(t, smoothstep(0.0, 1.0, t), 0.5))
			out.append(p)
	out.append(ctrl[n - 1])
	return out


func _add_road(pts: PackedVector3Array, half_width: float) -> void:
	var r := points.size()
	points.append(pts)
	widths.append(half_width)
	var reach := MAX_BLEND + half_width + STEP
	for i in pts.size() - 1:
		var mid := (pts[i] + pts[i + 1]) * 0.5
		for bx in range(floori((mid.x - reach) / BUCKET), floori((mid.x + reach) / BUCKET) + 1):
			for bz in range(floori((mid.z - reach) / BUCKET), floori((mid.z + reach) / BUCKET) + 1):
				var key := Vector2i(bx, bz)
				var list: PackedInt32Array = _buckets.get(key, PackedInt32Array())
				list.append((r << 16) | i)
				_buckets[key] = list


## Nearest road within reach: {dist, y, half, dir}. dist is INF if none.
func road_info(x: float, z: float) -> Dictionary:
	var best := INF
	var y := 0.0
	var half := 0.0
	var dir := Vector2(1, 0)
	var p := Vector2(x, z)
	for code in _buckets.get(Vector2i(floori(x / BUCKET), floori(z / BUCKET)), PackedInt32Array()):
		var r: int = code >> 16
		var i: int = code & 0xffff
		var a: Vector3 = points[r][i]
		var b: Vector3 = points[r][i + 1]
		var a2 := Vector2(a.x, a.z)
		var ab := Vector2(b.x, b.z) - a2
		var t := clampf((p - a2).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
		var d := p.distance_to(a2 + ab * t)
		if d < best:
			best = d
			y = lerpf(a.y, b.y, t)
			half = widths[r]
			dir = ab.normalized()
	return {"dist": best, "y": y, "half": half, "dir": dir}


## Terrain before roads are cut into it.
func natural_height(x: float, z: float) -> float:
	var m := smoothstep(600.0, 2400.0, -z)                       # mountains to the north
	var h := 4.0 + _hills.get_noise_2d(x, z) * (16.0 + 30.0 * m)
	var ridge := 1.0 - absf(_ridge.get_noise_2d(x, z))
	h += m * (100.0 + ridge * ridge * 130.0)
	h += smoothstep(3200.0, 3900.0, maxf(absf(x), absf(z))) * 190.0  # rim hides the map edge
	var p := Vector2(x, z)
	h = lerpf(0.0, h, smoothstep(CITY_RADIUS, CITY_RADIUS + 260.0, p.length()))
	for i in village_pos.size():
		h = lerpf(village_height[i], h, smoothstep(170.0, 420.0, p.distance_to(village_pos[i])))
	var lake := p.distance_to(LAKE_CENTER)
	h = lerpf(-9.0, h, smoothstep(LAKE_RADIUS * 0.7, LAKE_RADIUS * 1.35, lake))
	return h


func height_at(x: float, z: float) -> float:
	var h := natural_height(x, z)
	var info := road_info(x, z)
	var d: float = info.dist
	if d == INF:
		return h
	var flat_to: float = info.half + 7.0
	var road_y: float = info.y
	var blend := clampf(20.0 + absf(h - road_y) * 1.6, 20.0, MAX_BLEND - 7.0)
	var out := lerpf(road_y, h, smoothstep(flat_to, flat_to + blend, d))
	# Station lots are levelled with their road.
	for i in station_pos.size():
		if station_pos[i].distance_squared_to(Vector2(x, z)) > 8100.0:
			continue
		var at := to_station(i, x, z)
		var beyond := Vector2(maxf(absf(at.x) - PAD_U - PAD_FLAT, 0.0),
			maxf(at.y - PAD_DEPTH - PAD_FLAT, maxf(-at.y, 0.0)))
		out = lerpf(road_y, out, smoothstep(0.0, PAD_BLEND, beyond.length()))
	return out


func region(x: float, z: float) -> String:
	var p := Vector2(x, z)
	for i in village_pos.size():
		if p.distance_to(village_pos[i]) < 260.0:
			return village_names[i]
	if p.length() < CITY_RADIUS + 60.0:
		return "City"
	if p.distance_to(LAKE_CENTER) < LAKE_RADIUS * 1.6:
		return "Lake"
	if -z > 1500.0:
		return "Mountains"
	if is_forest(x, z):
		return "Forest"
	return "Countryside"


func is_forest(x: float, z: float) -> bool:
	return x + _patch.get_noise_2d(x, z) * 500.0 < -1100.0 or _patch.get_noise_2d(z, x) > 0.42


## Ground colour: fields, forest floor, rock and snowline, shore.
func ground_color(x: float, z: float, h: float, slope: float) -> Color:
	var cell := Vector2i(floori((x + _hills.get_noise_2d(x, z) * 30.0) / 110.0), floori(z / 140.0))
	var k := absi(hash(cell)) % 5
	var c := Color(0.31, 0.47, 0.19)
	match k:
		1: c = Color(0.40, 0.52, 0.22)
		2: c = Color(0.66, 0.58, 0.27)
		3: c = Color(0.27, 0.42, 0.17)
		4: c = Color(0.56, 0.46, 0.29)
	if is_forest(x, z):
		c = Color(0.18, 0.30, 0.13)
	if x * x + z * z < CITY_RADIUS * CITY_RADIUS:
		c = Color(0.42, 0.42, 0.40)
	c = c.lerp(Color(0.34, 0.37, 0.24), smoothstep(45.0, 110.0, h))
	c = c.lerp(Color(0.42, 0.39, 0.36), maxf(smoothstep(130.0, 190.0, h), smoothstep(0.25, 0.6, slope)))
	c = c.lerp(Color(0.93, 0.95, 0.98), smoothstep(215.0, 250.0, h))
	c = c.lerp(Color(0.72, 0.66, 0.46), 1.0 - smoothstep(WATER_Y + 0.5, WATER_Y + 2.5, h))
	return c.darkened(0.08 * absf(_patch.get_noise_2d(x * 9.0, z * 9.0)))
