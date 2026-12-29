class_name DriveStats
extends Node
## Records distance, moving time and top speed of the vehicle being driven.

const SAVE_EVERY := 10.0     # seconds of driving

var game: Node              # the gameplay scene: has `vehicles` and `active`
var _last := Vector3.ZERO
var _last_index := -1
var _distance := 0.0
var _time := 0.0
var _top := 0.0


func _physics_process(delta: float) -> void:
	var index: int = game.active
	var v = game.vehicles[index]
	var pos: Vector3 = v.global_position
	if index != _last_index:
		flush()
		_last_index = index
		_last = pos
		return
	var step := Vector2(pos.x - _last.x, pos.z - _last.z).length()
	_last = pos
	var kmh: float = v.get_speed_kmh()
	# Standing still is not driving, and a jump of metres in one tick is a reset.
	if kmh < 2.0 or step > 3.0:
		return
	_distance += step
	_time += delta
	_top = maxf(_top, kmh)
	if _time >= SAVE_EVERY:
		flush()


func flush() -> void:
	if _last_index >= 0 and _time > 0.0:
		Profile.add_drive(VehicleCatalog.ids()[_last_index], _distance, _time, _top)
	_distance = 0.0
	_time = 0.0
	_top = 0.0


func _notification(what: int) -> void:
	# Android may kill a background app without further warning.
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_EXIT_TREE:
		flush()
