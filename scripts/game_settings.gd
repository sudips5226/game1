class_name GameSettings
extends RefCounted
## Player settings, saved on the phone between matches.

const PATH := "user://settings.cfg"

static var difficulty := 1
static var gyro_enabled := true
static var gyro_speed := 1.6          # 1.0 = turning the phone 90 degrees turns you 90 degrees
static var gyro_inverted := false
static var look_speed := 1.0          # multiplier for drag-to-look
static var auto_fire := true
static var face_movement := false     # false = PUBG style (body follows the camera), true = Free Fire style
static var layout := {}               # custom touch button positions, see ControlsLayout

static var _loaded := false


static func load_settings() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	difficulty = clampi(int(cfg.get_value("game", "difficulty", difficulty)), 0, 2)
	gyro_enabled = bool(cfg.get_value("controls", "gyro_enabled", gyro_enabled))
	gyro_speed = clampf(float(cfg.get_value("controls", "gyro_speed", gyro_speed)), 0.4, 4.0)
	gyro_inverted = bool(cfg.get_value("controls", "gyro_inverted", gyro_inverted))
	look_speed = clampf(float(cfg.get_value("controls", "look_speed", look_speed)), 0.3, 3.0)
	auto_fire = bool(cfg.get_value("controls", "auto_fire", auto_fire))
	face_movement = bool(cfg.get_value("controls", "face_movement", face_movement))
	if cfg.has_section("layout"):
		for id in cfg.get_section_keys("layout"):
			var v = cfg.get_value("layout", id)
			if v is Array and v.size() == 3 and ControlsLayout.DEFAULTS.has(id):
				layout[id] = v


static func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("game", "difficulty", difficulty)
	cfg.set_value("controls", "gyro_enabled", gyro_enabled)
	cfg.set_value("controls", "gyro_speed", gyro_speed)
	cfg.set_value("controls", "gyro_inverted", gyro_inverted)
	cfg.set_value("controls", "look_speed", look_speed)
	cfg.set_value("controls", "auto_fire", auto_fire)
	cfg.set_value("controls", "face_movement", face_movement)
	for id in layout:
		cfg.set_value("layout", id, layout[id])
	cfg.save(PATH)
