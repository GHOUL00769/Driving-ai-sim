class_name Profile
extends RefCounted
## Menu-side access to the settings and driving statistics in SaveGame.

const SFX_BUS := "SFX"


static func set_setting(key: String, value: Variant) -> void:
	SaveGame.data().settings[key] = value
	SaveGame.commit()


static func manual_gears() -> bool:
	return SaveGame.data().settings.transmission == "manual"


static func set_manual_gears(on: bool) -> void:
	set_setting("transmission", "manual" if on else "automatic")


static func master_volume() -> float:
	return SaveGame.data().settings.master


static func sfx_volume() -> float:
	return SaveGame.data().settings.sfx


static func sensitivity() -> float:
	return SaveGame.data().settings.sensitivity


static func selected_vehicle() -> int:
	return maxi(VehicleCatalog.ids().find(SaveGame.data().selected_vehicle), 0)


static func select_vehicle(index: int) -> void:
	SaveGame.data().selected_vehicle = VehicleCatalog.ids()[index]
	SaveGame.commit()


## Creates the effects bus if needed and applies both volumes.
static func apply_audio() -> void:
	if AudioServer.get_bus_index(SFX_BUS) < 0:
		AudioServer.add_bus()
		var index := AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, SFX_BUS)
		AudioServer.set_bus_send(index, "Master")
	_set_bus("Master", master_volume())
	_set_bus(SFX_BUS, sfx_volume())


static func _set_bus(bus: String, volume: float) -> void:
	var index := AudioServer.get_bus_index(bus)
	AudioServer.set_bus_mute(index, volume <= 0.001)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(volume, 0.001)))


static func stats() -> Dictionary:
	var out := {}
	for id in VehicleCatalog.ids():
		var v: Dictionary = SaveGame.data().vehicles[id]
		out[id] = {"distance": v.distance, "time": v.time, "top": v.top}   # m, s moving, km/h
	return out


## Adds a stretch of driving to the totals. The caller decides when to save.
static func add_drive(id: String, distance: float, time: float, top: float) -> void:
	var v: Dictionary = SaveGame.data().vehicles[id]
	v.distance += distance
	v.time += time
	v.top = maxf(v.top, top)
