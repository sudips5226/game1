class_name ControlsLayout
extends RefCounted
## Where the touch buttons sit. Defaults are designed on a 1280 x 720 screen; buttons on the right
## stick to the right edge and buttons at the bottom stick to the bottom, so they land in the
## same place under your thumbs on wider or taller screens.
## Players can drag and resize buttons in Settings > Edit buttons; those changes are saved as
## fractions of the screen in GameSettings.layout.

const BASE := Vector2(1280, 720)

const DEFAULTS := {
	"fire": {"pos": Vector2(1110, 530), "r": 74.0, "label": "FIRE"},
	"fire_left": {"pos": Vector2(150, 330), "r": 44.0, "label": "FIRE"},
	"reload": {"pos": Vector2(950, 625), "r": 46.0, "label": "R"},
	"auto": {"pos": Vector2(950, 470), "r": 40.0, "label": "AUTO"},
	"jump": {"pos": Vector2(1210, 395), "r": 40.0, "label": "JUMP"},
	"crouch": {"pos": Vector2(1215, 655), "r": 40.0, "label": "CROUCH"},
	"lean_left": {"pos": Vector2(965, 330), "r": 36.0, "label": "PEEK L"},
	"lean_right": {"pos": Vector2(1065, 330), "r": 36.0, "label": "PEEK R"},
}

const MIN_SCALE := 0.6
const MAX_SCALE := 1.8


## id -> {"pos": Vector2, "r": float, "label": String} for the current screen size.
static func buttons(size: Vector2) -> Dictionary:
	var out := {}
	for id in DEFAULTS:
		var d: Dictionary = DEFAULTS[id]
		var pos := default_position(id, size)
		var r: float = d.r
		if GameSettings.layout.has(id):
			var c: Array = GameSettings.layout[id]
			pos = Vector2(c[0] * size.x, c[1] * size.y)
			r *= float(c[2])
		out[id] = {"pos": pos, "r": r, "label": d.label}
	return out


static func default_position(id: String, size: Vector2) -> Vector2:
	var p: Vector2 = DEFAULTS[id].pos
	var x := p.x if p.x < BASE.x / 2 else size.x - (BASE.x - p.x)
	var y := p.y if p.y < BASE.y / 2 else size.y - (BASE.y - p.y)
	return Vector2(x, y)


## Saves a custom position and size for one button.
static func set_custom(id: String, pos: Vector2, scale: float, size: Vector2) -> void:
	GameSettings.layout[id] = [pos.x / size.x, pos.y / size.y, clampf(scale, MIN_SCALE, MAX_SCALE)]


static func scale_of(id: String) -> float:
	if GameSettings.layout.has(id):
		return float(GameSettings.layout[id][2])
	return 1.0
