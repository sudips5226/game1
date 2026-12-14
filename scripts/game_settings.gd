class_name GameSettings
extends RefCounted
## Player settings, saved on the phone between matches.

const PATH := "user://settings.cfg"

static var difficulty := 1
static var gyro_enabled := true
static var gyro_speed := 1.6          # 1.0 = turning the phone 90 degrees turns you 90 degrees
static var gyro_inverted := false
static var look_speed := 1.0          # multiplier for drag-to-look
static var layout := {}               # custom touch button positions, see ControlsLayout
static var map_id := "warehouse"
static var loadout: Array = ["rifle", "shotgun"]
static var fps := 60                  # frame rate cap: 30 (saves battery), 60, or 120 (ProMotion iPhones)
static var show_fps := false
static var shadows := true            # turning shadows off helps older iPhones
static var camera_shake := true

const FPS_CHOICES := [30, 60, 120]

## Movement and camera values the player can tune in Settings > Movement & camera.
const TUNING := {
	"run_speed": {"label": "Run speed", "default": 5.0, "min": 3.5, "max": 7.5, "step": 0.25, "fmt": "%.2f m/s"},
	"accel_time": {"label": "Speed-up time", "default": 0.22, "min": 0.0, "max": 0.6, "step": 0.04, "fmt": "%.2f s"},
	"stop_time": {"label": "Slow-down time", "default": 0.14, "min": 0.0, "max": 0.5, "step": 0.04, "fmt": "%.2f s"},
	"cam_distance": {"label": "Camera distance", "default": 3.0, "min": 1.6, "max": 5.0, "step": 0.2, "fmt": "%.1f m"},
	"cam_height": {"label": "Camera height", "default": 0.45, "min": 0.0, "max": 1.2, "step": 0.05, "fmt": "%.2f m"},
	"cam_side": {"label": "Camera to the side", "default": 0.7, "min": 0.2, "max": 1.3, "step": 0.05, "fmt": "%.2f m"},
	"fov": {"label": "Field of view", "default": 82.0, "min": 60.0, "max": 105.0, "step": 2.0, "fmt": "%d"},
}
static var tuning := {}


static func tune(id: String) -> float:
	return float(tuning.get(id, TUNING[id].default))


static func set_tune(id: String, value: float) -> void:
	var spec: Dictionary = TUNING[id]
	tuning[id] = clampf(snappedf(value, spec.step * 0.5), spec.min, spec.max)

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
	map_id = str(cfg.get_value("game", "map", map_id))
	if not Arena.MAPS.has(map_id):
		map_id = "warehouse"
	loadout = Weapons.sanitize(cfg.get_value("game", "loadout", loadout))
	fps = int(cfg.get_value("graphics", "fps", fps))
	if fps not in FPS_CHOICES:
		fps = 60
	show_fps = bool(cfg.get_value("graphics", "show_fps", show_fps))
	shadows = bool(cfg.get_value("graphics", "shadows", shadows))
	camera_shake = bool(cfg.get_value("graphics", "camera_shake", camera_shake))
	if cfg.has_section("tuning"):
		for id in cfg.get_section_keys("tuning"):
			if TUNING.has(id):
				set_tune(id, float(cfg.get_value("tuning", id)))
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
	cfg.set_value("game", "map", map_id)
	cfg.set_value("game", "loadout", loadout)
	cfg.set_value("graphics", "fps", fps)
	cfg.set_value("graphics", "show_fps", show_fps)
	cfg.set_value("graphics", "shadows", shadows)
	cfg.set_value("graphics", "camera_shake", camera_shake)
	for id in layout:
		cfg.set_value("layout", id, layout[id])
	for id in tuning:
		cfg.set_value("tuning", id, tuning[id])
	cfg.save(PATH)


## Frame rate cap. At 120 fps the game also simulates 120 steps a second so movement stays smooth.
static func apply_display() -> void:
	if DisplayServer.get_name() == "headless":
		return   # tests run as fast as they can
	Engine.max_fps = fps
	Engine.physics_ticks_per_second = 120 if fps >= 120 else 60
	Engine.max_physics_steps_per_frame = 8
