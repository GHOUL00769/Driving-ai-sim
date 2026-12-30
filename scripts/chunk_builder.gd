class_name ChunkBuilder
extends RefCounted
## Generates the data for one terrain chunk. Only reads WorldData, so it is safe
## to run on a worker thread. Nodes are created later on the main thread.

const SIZE := 200.0
const CELLS := 32
const ROAD_LIFT := 0.08
const COLLIDE_TREE_DIST := 22.0


const DETAIL := ["bush", "rock", "hay", "fence", "post"]


static func generate(data: WorldData, c: Vector2i, shapes: Dictionary) -> Dictionary:
	var out := {"coord": c, "instances": {}, "boxes": []}
	_terrain(data, c, out)
	_roads(data, c, out)
	_scenery(data, c, out)
	var origin := Vector3((c.x + 0.5) * SIZE, 0.0, (c.y + 0.5) * SIZE)
	out.origin = origin
	var groups := {"props": [], "detail": [], "buildings": []}
	for kind in out.instances:
		var group := "buildings" if kind.begins_with("tower") else ("detail" if DETAIL.has(kind) else "props")
		groups[group].append(kind)
	for group in groups:
		if not groups[group].is_empty():
			out[group] = _merge(out.instances, groups[group], shapes, origin)
	return out


## Bakes every instance of the given kinds into one mesh (one draw call).
static func _merge(instances: Dictionary, kinds: Array, shapes: Dictionary, origin: Vector3) -> Array:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for kind in kinds:
		var shape: Scenery.Shape = shapes[kind]
		for item in instances[kind]:
			var xf: Transform3D = item
			xf.origin -= origin
			var base := verts.size()
			verts.append_array(xf * shape.verts)
			normals.append_array(Transform3D(xf.basis.orthonormalized(), Vector3.ZERO) * shape.normals)
			colors.append_array(shape.colors)
			uvs.append_array(shape.uvs)
			var at := indices.size()
			indices.resize(at + shape.indices.size())
			for i in shape.indices.size():
				indices[at + i] = base + shape.indices[i]
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = verts
	a[Mesh.ARRAY_NORMAL] = normals
	a[Mesh.ARRAY_COLOR] = colors
	if uvs.size() == verts.size():
		a[Mesh.ARRAY_TEX_UV] = uvs
	a[Mesh.ARRAY_INDEX] = indices
	return a


static func _terrain(data: WorldData, c: Vector2i, out: Dictionary) -> void:
	var step := SIZE / CELLS
	var n := CELLS + 3                       # one extra ring for seamless normals
	var h := PackedFloat32Array()
	h.resize(n * n)
	for j in n:
		for i in n:
			h[j * n + i] = data.height_at(c.x * SIZE + (i - 1) * step, c.y * SIZE + (j - 1) * step)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	for j in range(1, n - 1):
		for i in range(1, n - 1):
			var x := c.x * SIZE + (i - 1) * step
			var z := c.y * SIZE + (j - 1) * step
			var y := h[j * n + i]
			var normal := Vector3(h[j * n + i - 1] - h[j * n + i + 1], 2.0 * step,
				h[(j - 1) * n + i] - h[(j + 1) * n + i]).normalized()
			verts.append(Vector3(x, y, z))
			normals.append(normal)
			colors.append(data.ground_color(x, z, y, 1.0 - normal.y))
	var indices := PackedInt32Array()
	var faces := PackedVector3Array()
	var row := CELLS + 1
	for j in CELLS:
		for i in CELLS:
			var a := j * row + i
			for k in [a, a + 1, a + row + 1, a, a + row + 1, a + row]:
				indices.append(k)
				faces.append(verts[k])
	out.terrain = [verts, normals, colors, indices]
	out.faces = faces


static func _roads(data: WorldData, c: Vector2i, out: Dictionary) -> void:
	var road := PackedVector3Array()
	var colors := PackedColorArray()
	var asphalt := Color(0.14, 0.14, 0.155)
	var paint := Color(0.93, 0.92, 0.82)
	var gravel := Color(0.43, 0.39, 0.33)
	var lo := Vector2(c) * SIZE
	for r in data.points.size():
		var pts: PackedVector3Array = data.points[r]
		var half: float = data.widths[r]
		for i in pts.size() - 1:
			var mid := (pts[i] + pts[i + 1]) * 0.5
			if mid.x < lo.x or mid.x >= lo.x + SIZE or mid.z < lo.y or mid.z >= lo.y + SIZE:
				continue
			var sa := _side(pts, i)
			var sb := _side(pts, i + 1)
			var lift := Vector3(0, ROAD_LIFT, 0)
			var town: bool = half > 4.7 or data.region(mid.x, mid.z) == "City"
			if not town:
				for off in PackedFloat32Array([half + 0.6, -(half + 0.6)]):
					_quad(road, pts[i] + lift * 0.5, pts[i + 1] + lift * 0.5, sa, sb, off, 0.6)
			while colors.size() < road.size():
				colors.append(gravel)
			_quad(road, pts[i] + lift, pts[i + 1] + lift, sa, sb, 0.0, half)
			var surface := road.size()
			lift.y += 0.025
			for off in PackedFloat32Array([half - 0.4, -(half - 0.4)]):
				_quad(road, pts[i] + lift, pts[i + 1] + lift, sa, sb, off, 0.11)
			var a := pts[i].lerp(pts[i + 1], 0.2) + lift
			var b := pts[i].lerp(pts[i + 1], 0.7) + lift
			_quad(road, a, b, sa, sb, 0.0, 0.11)
			while colors.size() < surface:
				colors.append(asphalt)
			while colors.size() < road.size():
				colors.append(paint)
	var uvs := PackedVector2Array()
	for v in road:
		uvs.append(Vector2(v.x, v.z) / 7.0)
	out.road_uvs = uvs
	out.road = road
	out.road_colors = colors


static func _side(pts: PackedVector3Array, i: int) -> Vector3:
	var t := pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]
	return Vector3(-t.z, 0.0, t.x).normalized()


static func _quad(to: PackedVector3Array, a: Vector3, b: Vector3, sa: Vector3, sb: Vector3, off: float, half: float) -> void:
	var a0 := a + sa * (off - half)
	var a1 := a + sa * (off + half)
	var b0 := b + sb * (off - half)
	var b1 := b + sb * (off + half)
	for v in [a0, b0, b1, a0, b1, a1]:
		to.append(v)


static func _put(out: Dictionary, kind: String, xf: Transform3D) -> void:
	if not out.instances.has(kind):
		out.instances[kind] = []
	out.instances[kind].append(xf)


## A flat quad with 0..1 UVs, lying along the road.
static func _glow(out: Dictionary, kind: String, at: Vector3, forward: Vector3, half_w: float, half_l: float) -> void:
	if not out.has(kind):
		out[kind] = [PackedVector3Array(), PackedVector2Array()]
	var right := Vector3(-forward.z, 0, forward.x).normalized() * half_w
	var f := forward * half_l
	var corners := [[at - right + f, Vector2(0, 0)], [at + right + f, Vector2(1, 0)],
		[at + right - f, Vector2(1, 1)], [at - right - f, Vector2(0, 1)]]
	var list: Array = out[kind]
	for i in PackedInt32Array([0, 1, 2, 0, 2, 3]):
		list[0].append(corners[i][0])
		list[1].append(corners[i][1])


static func _place(data: WorldData, x: float, z: float, yaw: float, scale: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * scale),
		Vector3(x, data.height_at(x, z), z))


static func _scenery(data: WorldData, c: Vector2i, out: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(c) + 5
	var lo := Vector2(c) * SIZE
	_buildings(data, lo, rng, out)

	# Vegetation on a jittered grid; type and density follow the region.
	for gj in 13:
		for gi in 13:
			var x := lo.x + (gi + rng.randf()) * SIZE / 13.0
			var z := lo.y + (gj + rng.randf()) * SIZE / 13.0
			var roll := rng.randf()
			var yaw := rng.randf() * TAU
			var s := rng.randf_range(0.75, 1.35)
			var info := data.road_info(x, z)
			var road_dist: float = info.dist
			if road_dist < info.half + 5.0 or Vector2(x, z).length() < WorldData.CITY_RADIUS \
					or data.station_at(x, z, 8.0) >= 0:
				continue
			var region := data.region(x, z)
			var y := data.height_at(x, z)
			if y < WorldData.WATER_Y + 1.0 or y > 225.0:
				continue
			var kind := ""
			if region == "Forest":
				kind = ("pine" if roll < 0.45 else ("birch" if roll < 0.52 else "oak")) if roll < 0.7 else ("bush" if roll < 0.8 else "")
			elif region == "Mountains":
				kind = "pine" if roll < (0.35 if y < 185.0 else 0.08) else ("rock" if roll > 0.9 else "")
			elif region == "Countryside" or region == "Lake":
				kind = ("oak" if roll < 0.03 else "birch") if roll < 0.045 else ("bush" if roll < 0.11 else ("hay" if roll > 0.975 else ""))
			else:
				kind = "oak" if roll < 0.07 else ""
			if kind == "":
				continue
			var xf := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s), Vector3(x, y, z))
			_put(out, kind, xf)
			if road_dist < COLLIDE_TREE_DIST and (kind == "pine" or kind == "oak" or kind == "birch" or kind == "rock"):
				out.boxes.append([Vector3(0.6, 3.0, 0.6) * s, Transform3D(Basis(), xf.origin + Vector3.UP * 1.5 * s)])

	_roadside(data, lo, out)


static func _buildings(data: WorldData, lo: Vector2, rng: RandomNumberGenerator, out: Dictionary) -> void:
	# World-aligned lots so neighbouring chunks never overlap.
	var lot := 25.0
	var sizes := PackedVector3Array([Vector3(16, 14, 14), Vector3(18, 26, 16), Vector3(14, 44, 14)])
	for j in 8:
		for i in 8:
			var x := lo.x + (i + 0.5) * lot
			var z := lo.y + (j + 0.5) * lot
			var p := Vector2(x, z)
			var info := data.road_info(x, z)
			var d: float = info.dist
			if p.length() < WorldData.CITY_RADIUS - 20.0:
				if d < 15.0 or rng.randf() < 0.12:
					continue
				var tall := clampf(1.0 - p.length() / 300.0 + rng.randf_range(-0.3, 0.4), 0.0, 0.99)
				var k := int(tall * 3.0)
				var y := data.height_at(x, z)
				_put(out, "tower%d" % k, Transform3D(Basis(), Vector3(x, y, z)))
				out.boxes.append([sizes[k], Transform3D(Basis(), Vector3(x, y + sizes[k].y * 0.5, z))])
				continue
			for centre in data.village_pos:
				if p.distance_to(centre) < 230.0 and d > 16.0 and d < 55.0 and rng.randf() < 0.55:
					var dir: Vector2 = info.dir
					var yaw := -dir.angle() + (PI if rng.randf() < 0.5 else 0.0)
					var xf := _place(data, x, z, yaw, rng.randf_range(0.9, 1.15))
					_put(out, "house" if rng.randf() < 0.6 else "cottage", xf)
					out.boxes.append([Vector3(8, 6, 7), Transform3D(Basis(Vector3.UP, yaw), xf.origin + Vector3.UP * 3.0)])


## Street lamps in settlements, fences along farm roads.
static func _roadside(data: WorldData, lo: Vector2, out: Dictionary) -> void:
	for r in data.points.size():
		var pts: PackedVector3Array = data.points[r]
		var half: float = data.widths[r]
		for i in pts.size() - 1:
			var p := pts[i]
			if p.x < lo.x or p.x >= lo.x + SIZE or p.z < lo.y or p.z >= lo.y + SIZE:
				continue
			var region := data.region(p.x, p.z)
			var side := _side(pts, i)
			var along := pts[i + 1] - p
			var town := region != "Countryside" and region != "Mountains" and region != "Forest" and region != "Lake"
			if town and i % 3 == 1:
				var flip := 1.0 if (i / 3) % 2 == 0 else -1.0
				var q := p + side * (half + 1.2) * flip
				if float(data.road_info(q.x, q.z).dist) > half + 0.8:
					_put(out, "lamp", Transform3D(Basis(Vector3.UP, atan2(side.z * flip, -side.x * flip)), q))
					out.boxes.append([Vector3(0.3, 6, 0.3), Transform3D(Basis(), q + Vector3.UP * 3.0)])
					var forward := along.normalized()
					var centre := p + side * (half - 2.6) * flip + Vector3.UP * (ROAD_LIFT + 0.08)
					_glow(out, "glow", centre, forward, 8.0, 9.0)
					_glow(out, "streak", centre - side * 0.8 * flip + Vector3.UP * 0.02, forward, 1.2, 12.0)
			elif data.station_at(p.x, p.z, 8.0) >= 0:
				continue                       # no fences or posts across a forecourt
			elif region == "Mountains" or region == "Forest" or region == "Lake":
				var yaw := atan2(along.x, along.z)
				for s in PackedFloat32Array([1.0, -1.0]):
					var edge := p + side * (half + 2.2) * s
					var below := p + side * (half + 16.0) * s
					if p.y - data.natural_height(below.x, below.z) > 5.0 and float(data.road_info(edge.x, edge.z).dist) > half + 1.5:
						_put(out, "rail", Transform3D(Basis(Vector3.UP, yaw), edge))
						out.boxes.append([Vector3(0.25, 0.9, 10.0), Transform3D(Basis(Vector3.UP, yaw), edge + Vector3.UP * 0.45)])
					elif i % 5 == 0 and float(data.road_info(edge.x, edge.z).dist) > half + 1.5:
						_put(out, "post", Transform3D(Basis(Vector3.UP, yaw), edge))
			elif region == "Countryside" and (i / 12) % 3 == 0:
				for s in PackedFloat32Array([1.0, -1.0]):
					var q: Vector3 = p + side * (half + 4.0) * s
					if float(data.road_info(q.x, q.z).dist) > half + 3.0:
						_put(out, "fence", Transform3D(Basis(Vector3.UP, atan2(along.x, along.z)), q))
