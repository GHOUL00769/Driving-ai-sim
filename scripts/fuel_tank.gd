class_name FuelTank
extends RefCounted
## One vehicle's fuel. Burn depends on idling, engine speed and the work the
## engine is doing, so hills, soft ground, hard acceleration and damage all
## cost more. Ranges are shortened from real life so that fuel matters in play.

signal ran_out

const SEDAN := {"litres": 45.0, "idle": 0.003, "revs": 0.015, "work": 0.0018}
const MOTORCYCLE := {"litres": 12.0, "idle": 0.0008, "revs": 0.004, "work": 0.0006}
const LOW := 0.15             # the gauge warns below this

var config: Dictionary
var level := 1.0              # 0..1 of a full tank


func _init(setup: Dictionary) -> void:
	config = setup


func is_empty() -> bool:
	return level <= 0.0


func litres() -> float:
	return level * config.litres


## Litres per second. `revs` is 0..1 of the redline and `power` the engine's
## acceleration (m/s2) times road speed (m/s).
func flow(revs: float, power: float, damage: float) -> float:
	return (config.idle + config.revs * revs + config.work * maxf(power, 0.0)) * (1.0 + 0.3 * damage)


func burn(delta: float, revs: float, power: float, damage: float) -> void:
	if is_empty():
		return
	level = maxf(level - flow(revs, power, damage) * delta / config.litres, 0.0)
	if is_empty():
		ran_out.emit()


func refill() -> void:
	level = 1.0
