class_name Weapons
extends RefCounted
## Weapon stats. Every soldier carries a rifle and a shotgun and can switch between them.
## Spread values are in degrees; recoil values are how far one shot kicks the aim, in degrees.

const LIST := {
	"rifle": {
		"name": "M4 RIFLE",
		"mag": 30,
		"interval": 0.09,          # seconds between shots (about 670 rounds a minute)
		"damage": 20.0,
		"head": 2.0,               # headshot multiplier
		"pellets": 1,
		"hip": 1.6,                # spread when firing from the hip
		"ads": 0.2,                # spread when scoped in
		"move": 1.8,               # extra spread at full running speed
		"recoil_up": 0.55,
		"recoil_side": 0.16,
		"recoil_ramp": 0.035,      # each shot in a long spray kicks a bit harder
		"reload": 2.0,
		"range": 90.0,
		"falloff_start": 45.0,     # damage starts dropping beyond this distance
		"min_falloff": 0.7,
		"zoom": 0.62,              # scoped field of view, as a fraction of the normal one
	},
	"shotgun": {
		"name": "PUMP SHOTGUN",
		"mag": 5,
		"interval": 0.85,
		"damage": 12.0,            # per pellet
		"head": 1.5,
		"pellets": 9,
		"hip": 4.8,
		"ads": 3.4,
		"move": 0.8,
		"recoil_up": 4.0,
		"recoil_side": 0.9,
		"recoil_ramp": 0.0,
		"reload": 2.8,
		"range": 35.0,
		"falloff_start": 7.0,
		"min_falloff": 0.15,
		"zoom": 0.82,
	},
}

const SLOTS := ["rifle", "shotgun"]
const SWITCH_TIME := 0.55           # seconds to swap weapons
const ADS_MOVE_SPEED := 0.65        # move slower while scoped in
const RECOIL_RECOVERY := 0.55       # share of the kick that settles back after you stop shooting


static func stat(id: String, key: String):
	return LIST[id][key]


## Damage for one pellet / bullet at a distance.
static func damage_at(id: String, distance: float) -> float:
	var w: Dictionary = LIST[id]
	var base: float = w.damage
	if distance <= w.falloff_start:
		return base
	var t := clampf((distance - w.falloff_start) / maxf(w.range - w.falloff_start, 1.0), 0.0, 1.0)
	return base * lerpf(1.0, w.min_falloff, t)
