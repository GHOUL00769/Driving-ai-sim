class_name DriveEarnings
extends RefCounted
## Pays for driving somewhere. The map is divided into small squares, and road
## driving pays only in a square that is not among the last few kilometres'
## worth visited, so circles and shuttling back and forth earn nothing. The list
## is saved, so reopening the game does not clear it.

const PER_METRE := 0.015      # $15 per kilometre
const CELL := 25.0
const REMEMBERED := 120       # squares, about 3 km of road
const CELL_LIMIT := 40.0      # metres one visit to a square can pay for
const MIN_KMH := 15.0
const JUMP := 50.0            # moved further than this at once: placed, not driven

var _last := Vector3.INF
var _cell := -1
var _fresh := false
var _paid := 0.0
var _part := 0.0              # money not yet a whole unit


## Call a few times a second. Returns what was earned.
func feed(pos: Vector3, kmh: float, on_road: bool) -> int:
	var moved := 0.0 if _last == Vector3.INF else Vector2(pos.x - _last.x, pos.z - _last.z).length()
	_last = pos
	if moved > JUMP:
		moved = 0.0
	var cell := (floori(pos.x / CELL) + 1000) * 10000 + floori(pos.z / CELL) + 1000
	if cell != _cell:
		var trail: Array = SaveGame.data().player.trail
		_cell = cell
		_fresh = not trail.has(cell)
		_paid = 0.0
		trail.erase(cell)
		trail.append(cell)
		while trail.size() > REMEMBERED:
			trail.pop_front()
	if not (_fresh and on_road and kmh >= MIN_KMH):
		return 0
	var metres := minf(moved, CELL_LIMIT - _paid)
	_paid += metres
	_part += metres * PER_METRE
	var whole := int(_part)
	_part -= whole
	Wallet.earn(whole)
	return whole
