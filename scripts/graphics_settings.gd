class_name GraphicsSettings
extends RefCounted
## Low / Medium / High presets. The choice is remembered between launches.

const PATH := "user://settings.cfg"
const NAMES := ["LOW", "MEDIUM", "HIGH"]
const SCALE := [0.55, 0.75, 1.0]            # 3D resolution (the HUD stays sharp)
const DETAIL_RANGE := [140.0, 250.0, 380.0]   # bushes, rocks, fences, hay
const SHADOWS := [false, false, true]     # real-time sun shadows
const PARTICLES := [0.4, 0.7, 1.0]        # rain and snow amount
const HEADLIGHTS := [0, 1, 2]             # real spotlights; LOW uses only the beam quad
const VIEW := [1100.0, 1500.0, 1800.0]    # camera far plane


static func load_level() -> int:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return 0
	return clampi(int(cfg.get_value("graphics", "level", 0)), 0, 2)


static func save_level(level: int) -> void:
	var cfg := ConfigFile.new()
	cfg.load(PATH)       # keep the other settings stored in the same file
	cfg.set_value("graphics", "level", level)
	cfg.save(PATH)
