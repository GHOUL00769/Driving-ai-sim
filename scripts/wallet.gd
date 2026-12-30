class_name Wallet
extends RefCounted
## The player's cash, kept in the save. Every change goes through here, so the
## balance can never go below zero.

const START := 500            # given once, so that a new player can refuel
const FUEL_PRICE := 1.5       # per litre
const REPAIR_FULL := 600      # repairing a complete wreck
const REPAIR_MIN := 10


static func _account() -> Dictionary:
	var player: Dictionary = SaveGame.data().player
	if not player.started:
		player.started = true
		player.cash += START
	return player


static func balance() -> int:
	return _account().cash


static func earn(amount: int) -> void:
	if amount <= 0:
		return
	var player := _account()
	player.cash += amount
	player.earned += amount


## Takes the money only if all of it is there.
static func spend(amount: int) -> bool:
	var player := _account()
	if amount < 0 or amount > player.cash:
		return false
	player.cash -= amount
	player.spent += amount
	return true


static func fuel_cost(litres: float) -> int:
	return ceili(litres * FUEL_PRICE - 0.001)


static func repair_cost(damage: float) -> int:
	if damage <= 0.0:
		return 0
	return maxi(ceili(damage * REPAIR_FULL - 0.001), REPAIR_MIN)


## "$1,240"
static func text(amount: int) -> String:
	var digits := str(amount)
	var out := ""
	while digits.length() > 3:
		out = "," + digits.right(3) + out
		digits = digits.left(digits.length() - 3)
	return "$" + digits + out
