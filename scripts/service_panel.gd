class_name ServicePanel
extends Control
## The repair shop's window: condition, what the damage costs in performance,
## and repair with a confirmation step.

signal repair_confirmed
signal closed

var damage_amount := 0.0
var buttons := {}
var texts := {}
var card: PanelContainer
var shade: ColorRect
var _confirming := false
var _cost := 0
var _cash := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.02, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(centre)
	shade = dim
	card = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.03, 0.06, 0.12, 0.97)
	style.border_color = MenuStyle.BLUE
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(28)
	card.add_theme_stylebox_override("panel", style)
	centre.add_child(card)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 520.0
	column.add_theme_constant_override("separation", 12)
	card.add_child(column)
	column.add_child(MenuStyle.label("REPAIR GARAGE", 30, MenuStyle.TEXT, 3, 0.6))
	for entry in [["vehicle", 22, MenuStyle.BLUE], ["condition", 40, MenuStyle.TEXT], ["effects", 18, MenuStyle.DIM],
			["cost", 22, MenuStyle.TEXT]]:
		texts[entry[0]] = MenuStyle.label("", entry[1], entry[2])
		column.add_child(texts[entry[0]])
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	column.add_child(row)
	for entry in [["cancel", "CLOSE", false], ["repair", "REPAIR", true]]:
		var b := MenuStyle.button(entry[1], 26, entry[2])
		b.custom_minimum_size.y = 76.0
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
		buttons[entry[0]] = b
	buttons.cancel.pressed.connect(cancel)
	buttons.repair.pressed.connect(repair)
	visible = false


func open(vehicle_name: String, amount: float, cost: int, cash: int) -> void:
	texts.vehicle.text = vehicle_name
	_cost = cost
	_cash = cash
	damage_amount = amount
	_confirming = false
	visible = true
	_refresh()


## First press asks, the second repairs.
func repair() -> void:
	if damage_amount <= 0.0 or _cost > _cash:
		return
	if not _confirming:
		_confirming = true
		_refresh()
		return
	_confirming = false
	damage_amount = 0.0
	_cash -= _cost
	repair_confirmed.emit()
	_refresh()


## Backs out of the confirmation first, then closes.
func cancel() -> void:
	if _confirming:
		_confirming = false
		_refresh()
		return
	visible = false
	closed.emit()


func _refresh() -> void:
	texts.condition.text = "Condition %d%%" % roundi((1.0 - damage_amount) * 100.0)
	if damage_amount <= 0.0:
		texts.effects.text = "No repair needed."
		texts.cost.text = ""
	else:
		texts.effects.text = "Damage %d%%\nPower −%d%%   Top speed −%d%%\nBrakes −%d%%   Steering −%d%%" % [
			roundi(damage_amount * 100.0),
			roundi((1.0 - VehicleDamage.power(damage_amount)) * 100.0),
			roundi((1.0 - VehicleDamage.top_speed(damage_amount)) * 100.0),
			roundi((1.0 - VehicleDamage.braking(damage_amount)) * 100.0),
			roundi((1.0 - VehicleDamage.steering(damage_amount)) * 100.0)]
		var price := "Repair cost %s   ·   You have %s" % [Wallet.text(_cost), Wallet.text(_cash)]
		if _cost > _cash:
			price += "\nNot enough cash"
		elif _confirming:
			price = "Pay %s to repair completely?" % Wallet.text(_cost)
		texts.cost.text = price
	buttons.repair.disabled = damage_amount <= 0.0 or _cost > _cash
	buttons.repair.text = "CONFIRM" if _confirming else "REPAIR"
	buttons.cancel.text = "CANCEL" if _confirming else "CLOSE"
