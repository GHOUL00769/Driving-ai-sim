class_name VehicleDamage
extends RefCounted
## The condition of one vehicle. Damage comes only from impacts, and its size
## from how fast the vehicle's speed was taken away by what it hit. It never
## stops a vehicle from driving.

signal hit(added: float)

const SAFE_SPEED := 4.0       # m/s (14 km/h); slower knocks do nothing
const MAX_PER_HIT := 0.6
const CAR_FRAGILITY := 0.022  # damage per m/s above the safe speed
const BIKE_FRAGILITY := 0.030
const EPISODE := 0.2          # seconds; one crash can last several frames
const GRACE := 1.0            # after being placed somewhere, nothing counts

var amount := 0.0             # 0 = as new, 1 = wrecked
var fragility: float
var _pending := 0.0
var _left := 0.0
var _grace := GRACE


func _init(per_metre_second: float) -> void:
	fragility = per_metre_second


static func damage_for(impact: float, per_metre_second: float) -> float:
	return clampf((impact - SAFE_SPEED) * per_metre_second, 0.0, MAX_PER_HIT)


## Reports impact speed seen this frame. `add` sums the parts of one crash;
## otherwise the largest counts.
func impact(speed: float, add: bool) -> void:
	if _grace > 0.0 or speed < 0.5:
		return
	_pending = _pending + speed if add else maxf(_pending, speed)
	_left = EPISODE


func tick(delta: float) -> void:
	_grace = maxf(_grace - delta, 0.0)
	if _left <= 0.0:
		return
	_left -= delta
	if _left <= 0.0:
		var added := minf(damage_for(_pending, fragility), 1.0 - amount)
		_pending = 0.0
		if added > 0.0:
			amount += added
			hit.emit(added)


## Call after moving the vehicle by hand, so that it is not taken for a crash.
func reset() -> void:
	_pending = 0.0
	_left = 0.0
	_grace = GRACE


func condition_percent() -> int:
	return roundi((1.0 - amount) * 100.0)


## What the damage takes away, as multipliers.
static func power(damage: float) -> float:
	return 1.0 - 0.4 * damage


static func top_speed(damage: float) -> float:
	return 1.0 - 0.35 * damage


static func braking(damage: float) -> float:
	return 1.0 - 0.2 * damage


static func steering(damage: float) -> float:
	return 1.0 - 0.3 * damage
