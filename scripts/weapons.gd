class_name Weapons
extends RefCounted
## Weapon stats. Every soldier carries two guns from their loadout and can switch between them.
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
		"shake": 0.07,             # how much each shot shakes your camera
		"after_shot": "",          # sound played a moment after each shot (pump, bolt)
	},
	"akm": {
		"name": "AKM RIFLE",
		"mag": 30,
		"interval": 0.1,
		"damage": 25.0,            # hits harder than the M4...
		"head": 2.0,
		"pellets": 1,
		"hip": 1.9,
		"ads": 0.3,
		"move": 2.1,
		"recoil_up": 0.85,         # ...but kicks a lot more
		"recoil_side": 0.32,
		"recoil_ramp": 0.04,
		"reload": 2.3,
		"range": 90.0,
		"falloff_start": 40.0,
		"min_falloff": 0.7,
		"zoom": 0.62,
		"shake": 0.1,
		"after_shot": "",
	},
	"smg": {
		"name": "SMG",
		"mag": 32,
		"interval": 0.065,         # very fast
		"damage": 15.0,
		"head": 1.8,
		"pellets": 1,
		"hip": 1.1,                # accurate from the hip and on the move
		"ads": 0.45,
		"move": 0.7,
		"recoil_up": 0.32,
		"recoil_side": 0.2,
		"recoil_ramp": 0.02,
		"reload": 1.7,
		"range": 60.0,
		"falloff_start": 18.0,     # weak at range
		"min_falloff": 0.5,
		"zoom": 0.75,
		"shake": 0.05,
		"after_shot": "",
	},
	"sniper": {
		"name": "BOLT SNIPER",
		"mag": 5,
		"interval": 1.25,          # work the bolt between shots
		"damage": 85.0,            # two body shots, one to the head
		"head": 2.4,
		"pellets": 1,
		"hip": 6.0,                # wild without the scope
		"ads": 0.0,                # dead on through the scope
		"move": 4.0,
		"recoil_up": 3.2,
		"recoil_side": 0.5,
		"recoil_ramp": 0.0,
		"reload": 3.2,
		"range": 130.0,
		"falloff_start": 100.0,
		"min_falloff": 0.9,
		"zoom": 0.25,              # 4x scope
		"shake": 0.35,
		"after_shot": "bolt",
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
		"shake": 0.32,
		"after_shot": "pump",
	},
}

## Order guns are listed in menus (and their index in network messages).
const ORDER := ["rifle", "akm", "smg", "sniper", "shotgun"]
const DEFAULT_LOADOUT := ["rifle", "shotgun"]
const SWITCH_TIME := 0.55           # seconds to swap weapons
const ADS_MOVE_SPEED := 0.65        # move slower while scoped in
const RECOIL_RECOVERY := 0.55       # share of the kick that settles back after you stop shooting


static func stat(id: String, key: String):
	return LIST[id][key]


static func display_name(id: String) -> String:
	return LIST[id].name


## A short name for buttons and the kill feed.
static func short_name(id: String) -> String:
	match id:
		"rifle":
			return "M4"
		"akm":
			return "AKM"
		"smg":
			return "SMG"
		"sniper":
			return "SNIPER"
		"shotgun":
			return "SHOTGUN"
		"frag":
			return "FRAG"
	return id.to_upper()


## Damage for one pellet / bullet at a distance.
static func damage_at(id: String, distance: float) -> float:
	var w: Dictionary = LIST[id]
	var base: float = w.damage
	if distance <= w.falloff_start:
		return base
	var t := clampf((distance - w.falloff_start) / maxf(w.range - w.falloff_start, 1.0), 0.0, 1.0)
	return base * lerpf(1.0, w.min_falloff, t)


## The next gun in the list for a loadout slot, skipping the gun in the other slot.
static func next_choice(current: String, other: String) -> String:
	var i := ORDER.find(current)
	for k in ORDER.size():
		var id: String = ORDER[(i + 1 + k) % ORDER.size()]
		if id != other:
			return id
	return current


## A sensible two-gun loadout, as a list of valid ids.
static func sanitize(loadout: Array) -> Array:
	var out: Array = []
	for id in loadout:
		if LIST.has(id) and not out.has(id):
			out.append(id)
	for id in DEFAULT_LOADOUT:
		if out.size() >= 2:
			break
		if not out.has(id):
			out.append(id)
	return out.slice(0, 2)
