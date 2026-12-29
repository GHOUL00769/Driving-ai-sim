class_name Profile
extends RefCounted
## Everything remembered between launches apart from the graphics preset:
## audio volumes, showroom camera sensitivity, chosen vehicle, driving statistics.

const STATS_PATH := "user://stats.cfg"
const SFX_BUS := "SFX"


static func _load(path: String) -> ConfigFile:
	var cfg := ConfigFile.new()
	cfg.load(path)       # a missing file simply leaves it empty
	return cfg


static func get_value(section: String, key: String, fallback: Variant) -> Variant:
	return _load(GraphicsSettings.PATH).get_value(section, key, fallback)


static func set_value(section: String, key: String, value: Variant) -> void:
	var cfg := _load(GraphicsSettings.PATH)
	cfg.set_value(section, key, value)
	cfg.save(GraphicsSettings.PATH)


static func master_volume() -> float:
	return clampf(float(get_value("audio", "master", 1.0)), 0.0, 1.0)


static func sfx_volume() -> float:
	return clampf(float(get_value("audio", "sfx", 1.0)), 0.0, 1.0)


static func sensitivity() -> float:
	return clampf(float(get_value("menu", "sensitivity", 1.0)), 0.4, 2.0)


static func selected_vehicle() -> int:
	return clampi(int(get_value("menu", "vehicle", 0)), 0, VehicleCatalog.count() - 1)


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
	var cfg := _load(STATS_PATH)
	var out := {}
	for id in VehicleCatalog.ids():
		out[id] = {
			"distance": float(cfg.get_value(id, "distance", 0.0)),   # metres
			"time": float(cfg.get_value(id, "time", 0.0)),           # seconds moving
			"top": float(cfg.get_value(id, "top", 0.0)),             # km/h
		}
	return out


## Adds a stretch of driving to the saved totals.
static func add_drive(id: String, distance: float, time: float, top: float) -> void:
	var cfg := _load(STATS_PATH)
	cfg.set_value(id, "distance", float(cfg.get_value(id, "distance", 0.0)) + distance)
	cfg.set_value(id, "time", float(cfg.get_value(id, "time", 0.0)) + time)
	cfg.set_value(id, "top", maxf(float(cfg.get_value(id, "top", 0.0)), top))
	cfg.save(STATS_PATH)
