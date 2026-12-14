class_name ControlsLayout
extends RefCounted
## Where the touch buttons sit. Defaults are designed on a 1280 x 720 screen; buttons on the right
## stick to the right edge and buttons at the bottom stick to the bottom, so they land in the
## same place under your thumbs on wider or taller screens.
## Players can drag and resize buttons in Settings > Edit buttons; those changes are saved as
## fractions of the screen in GameSettings.layout.

const BASE := Vector2(1280, 720)

## Default layout: PUBG-style, as set up by the first play-tester. Fire sits top-left for the
## left thumb (or index finger), so the right thumb stays free to aim anywhere on the right.
## Both fire buttons start in the same spot; either can be moved apart in the layout editor.
## (fire_left is listed first so it wins when they overlap: it shoots without turning the view.)
const DEFAULTS := {
	"fire_left": {"pos": Vector2(342, 143), "r": 74.0, "label": "FIRE"},
	"fire": {"pos": Vector2(342, 143), "r": 74.0, "label": "FIRE"},
	"reload": {"pos": Vector2(815, 658), "r": 46.0, "label": "R"},
	"jump": {"pos": Vector2(855, 444), "r": 40.0, "label": "JUMP"},
	"crouch": {"pos": Vector2(936, 170), "r": 40.0, "label": "CROUCH"},
	"lean_left": {"pos": Vector2(991, 349), "r": 36.0, "label": "PEEK L"},
	"lean_right": {"pos": Vector2(1114, 336), "r": 36.0, "label": "PEEK R"},
	"scope": {"pos": Vector2(1200, 470), "r": 44.0, "label": "SCOPE"},
	"swap": {"pos": Vector2(470, 668), "r": 38.0, "label": "SWAP"},
	"prone": {"pos": Vector2(1030, 170), "r": 40.0, "label": "PRONE"},
	"eye": {"pos": Vector2(1209, 64), "r": 36.0, "label": "EYE"},
	"grenade": {"pos": Vector2(1196, 630), "r": 42.0, "label": "NADE"},
	"nade_type": {"pos": Vector2(1098, 674), "r": 28.0, "label": "TYPE"},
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
