class_name SaveGame
extends RefCounted
## The one save file for the whole game.
##
## File layout: first line is the SHA-256 of the rest, the rest is JSON.
## A save is written to a temporary file, read back, and only then renamed into
## place; the save it replaces becomes the backup. Updates of the game merge an
## old save into the current defaults, so nothing is ever reset by new fields.
##
## To change the layout: add new keys to defaults() (old saves pick them up), and
## only if a key changes meaning raise VERSION and convert it in _upgrade().

const VERSION := 1
const PATH := "user://save.dat"
const BACKUP := "user://save.bak"
const TEMP := "user://save.tmp"
const CORRUPT := "user://save.corrupt"
# Files written by versions before the central save.
const OLD_SETTINGS := "user://settings.cfg"
const OLD_STATS := "user://stats.cfg"
const ORIGINALS := ["sedan", "motorcycle"]    # owned from the start

static var _data: Dictionary = {}
## Where the loaded data came from: new, primary, temporary, backup or migrated.
static var last_load := ""


## The live save data. Change it, then call commit().
static func data() -> Dictionary:
	if _data.is_empty():
		_load()
	return _data


## Fields that later stages will use hold their starting values until then.
static func defaults() -> Dictionary:
	var vehicles := {}
	for id in VehicleCatalog.ids():
		vehicles[id] = {"owned": id in ORIGINALS, "fuel": 1.0, "damage": 0.0, "mods": [], "settings": {},
			"distance": 0.0, "time": 0.0, "top": 0.0}
	return {
		"version": VERSION,
		"player": {"cash": 0, "level": 1, "xp": 0, "earned": 0, "spent": 0,
			"missions": {}, "achievements": [], "started": false, "trail": []},
		"selected_vehicle": "sedan",
		"vehicles": vehicles,
		"world": {"has_position": false, "vehicle": "sedan", "position": [0.0, 0.0, 0.0],
			"rotation": [0.0, 0.0, 0.0, 1.0], "hour": 10.0, "weather": 0},
		"settings": {"graphics": 0, "master": 1.0, "sfx": 1.0, "sensitivity": 1.0,
			"first_person": false, "controls": {}, "transmission": "automatic"},
	}


## Writes the data to disk. Returns false and leaves the old files if it fails.
static func commit() -> bool:
	var body := JSON.stringify(data(), "", false, true)
	var file := FileAccess.open(TEMP, FileAccess.WRITE)
	if file == null:
		push_warning("Could not write the save: %s" % error_string(FileAccess.get_open_error()))
		return false
	file.store_string(body.sha256_text() + "\n" + body)
	file.flush()
	var wrote := file.get_error() == OK
	file.close()
	if not wrote or _read(TEMP).is_empty():
		push_warning("The new save did not read back correctly; keeping the old one.")
		return false
	# Only a good save may replace the backup.
	if not _read(PATH).is_empty():
		DirAccess.rename_absolute(PATH, BACKUP)
	return DirAccess.rename_absolute(TEMP, PATH) == OK


## Forgets the data held in memory, as closing the app would.
static func unload() -> void:
	_data = {}
	last_load = ""


## Deletes every save file. Used by the automated tests only.
static func wipe() -> void:
	for path in [PATH, BACKUP, TEMP, CORRUPT, OLD_SETTINGS, OLD_STATS]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	unload()


## The parsed contents of a save file, or empty if it is missing or damaged.
static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var text := FileAccess.get_file_as_string(path)
	var split := text.find("\n")
	if split < 0:
		return {}
	var body := text.substr(split + 1)
	if body.sha256_text() != text.substr(0, split):
		return {}
	var json := JSON.new()
	if json.parse(body) != OK or not (json.data is Dictionary) or not json.data.has("version"):
		return {}
	return json.data


static func _load() -> void:
	# A complete temporary file is newer than the save: the app stopped between
	# writing it and renaming it.
	for entry in [[TEMP, "temporary"], [PATH, "primary"], [BACKUP, "backup"]]:
		var found := _read(entry[0])
		if not found.is_empty():
			_data = _sanitise(_merge(defaults(), _upgrade(found)))
			last_load = entry[1]
			if entry[1] != "primary":
				commit()
			return
	# Keep a damaged save for recovery instead of silently writing over it.
	for path in [PATH, BACKUP]:
		if FileAccess.file_exists(path):
			DirAccess.rename_absolute(path, CORRUPT)
			break
	_data = defaults()
	last_load = "new"
	if FileAccess.file_exists(OLD_SETTINGS) or FileAccess.file_exists(OLD_STATS):
		_import_old()
		last_load = "migrated"
		commit()


## Converts saves written by earlier layouts. There is only version 1 so far.
static func _upgrade(found: Dictionary) -> Dictionary:
	return found


## `loaded` over `base`: missing or wrongly typed values fall back to the
## default, and keys this version does not know are kept.
static func _merge(base: Dictionary, loaded: Dictionary) -> Dictionary:
	var out := base.duplicate(true)
	for key in loaded:
		var value: Variant = loaded[key]
		if not out.has(key):
			out[key] = value
		elif out[key] is Dictionary:
			if value is Dictionary:
				out[key] = _merge(out[key], value)
		elif typeof(out[key]) in [TYPE_INT, TYPE_FLOAT]:
			# JSON has only one number type.
			if typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(value):
				out[key] = int(value) if typeof(out[key]) == TYPE_INT else float(value)
		elif typeof(value) == typeof(out[key]):
			out[key] = value
	return out


static func _sanitise(d: Dictionary) -> Dictionary:
	for key in ["cash", "xp", "earned", "spent"]:
		d.player[key] = maxi(d.player[key], 0)
	d.player.level = maxi(d.player.level, 1)
	# JSON numbers come back as decimals; the visited squares are whole.
	d.player.trail = d.player.trail.filter(func(c: Variant) -> bool: return c is int or c is float) \
		.map(func(c: Variant) -> int: return int(c))
	for id in VehicleCatalog.ids():
		var v: Dictionary = d.vehicles[id]
		v.fuel = clampf(v.fuel, 0.0, 1.0)
		v.damage = clampf(v.damage, 0.0, 1.0)
		for key in ["distance", "time", "top"]:
			v[key] = maxf(v[key], 0.0)
	if not (d.selected_vehicle in VehicleCatalog.ids()):
		d.selected_vehicle = "sedan"
	d.settings.graphics = clampi(d.settings.graphics, 0, 2)
	d.settings.master = clampf(d.settings.master, 0.0, 1.0)
	d.settings.sfx = clampf(d.settings.sfx, 0.0, 1.0)
	d.settings.sensitivity = clampf(d.settings.sensitivity, 0.4, 2.0)
	if d.settings.transmission != "manual":
		d.settings.transmission = "automatic"
	d.world.hour = fposmod(d.world.hour, 24.0)
	return d


static func _import_old() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(OLD_SETTINGS) == OK:
		_data.settings.graphics = int(cfg.get_value("graphics", "level", 0))
		_data.settings.master = float(cfg.get_value("audio", "master", 1.0))
		_data.settings.sfx = float(cfg.get_value("audio", "sfx", 1.0))
		_data.settings.sensitivity = float(cfg.get_value("menu", "sensitivity", 1.0))
		var chosen := clampi(int(cfg.get_value("menu", "vehicle", 0)), 0, ORIGINALS.size() - 1)
		_data.selected_vehicle = ORIGINALS[chosen]
	var stats := ConfigFile.new()
	if stats.load(OLD_STATS) == OK:
		for id in ORIGINALS:
			for key in ["distance", "time", "top"]:
				_data.vehicles[id][key] = float(stats.get_value(id, key, 0.0))
	_data = _sanitise(_data)
