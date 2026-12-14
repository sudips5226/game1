class_name Sfx
extends RefCounted
## Sound effects (made by tools/make_sounds.py) and helpers to play them.
## Soldiers play their sounds in 3D, so you hear where gunshots and footsteps come from.

const RIFLE := [preload("res://assets/sounds/rifle_0.wav"), preload("res://assets/sounds/rifle_1.wav"),
	preload("res://assets/sounds/rifle_2.wav")]
const SHOTGUN := preload("res://assets/sounds/shotgun.wav")
const PUMP := preload("res://assets/sounds/pump.wav")
const STEPS := [preload("res://assets/sounds/step_0.wav"), preload("res://assets/sounds/step_1.wav"),
	preload("res://assets/sounds/step_2.wav"), preload("res://assets/sounds/step_3.wav")]
const LAND := preload("res://assets/sounds/land.wav")
const MAG_OUT := preload("res://assets/sounds/mag_out.wav")
const MAG_IN := preload("res://assets/sounds/mag_in.wav")
const BOLT := preload("res://assets/sounds/bolt.wav")
const EMPTY := preload("res://assets/sounds/empty.wav")
const HIT := preload("res://assets/sounds/hit.wav")
const KILL := preload("res://assets/sounds/kill.wav")
const HEADSHOT := preload("res://assets/sounds/headshot.wav")
const HURT := preload("res://assets/sounds/hurt.wav")
const SWITCH := preload("res://assets/sounds/switch.wav")
const AKM := [preload("res://assets/sounds/akm_0.wav"), preload("res://assets/sounds/akm_1.wav"),
	preload("res://assets/sounds/akm_2.wav")]
const SMG := [preload("res://assets/sounds/smg_0.wav"), preload("res://assets/sounds/smg_1.wav"),
	preload("res://assets/sounds/smg_2.wav")]
const SNIPER := preload("res://assets/sounds/sniper.wav")
const EXPLOSION := preload("res://assets/sounds/explosion.wav")
const FLASHBANG := preload("res://assets/sounds/flashbang.wav")
const EARS := preload("res://assets/sounds/ears.wav")
const SMOKE := preload("res://assets/sounds/smoke.wav")
const PIN := preload("res://assets/sounds/pin.wav")
const BOUNCE := preload("res://assets/sounds/bounce.wav")

## Gunshot sound for each weapon (a random variant when there are several).
static func gunshot(id: String) -> AudioStream:
	match id:
		"shotgun":
			return SHOTGUN
		"sniper":
			return SNIPER
		"akm":
			return AKM[randi() % AKM.size()]
		"smg":
			return SMG[randi() % SMG.size()]
	return RIFLE[randi() % RIFLE.size()]


## A one-off 3D sound at a spot in the world (explosions, bounces). Frees itself when done.
static func play_at(parent: Node, pos: Vector3, stream: AudioStream, volume_db := 0.0, max_distance := GUN_RANGE) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.volume_db = volume_db
	p.max_distance = max_distance
	p.unit_size = 10.0
	p.attenuation_filter_cutoff_hz = 3500.0
	p.attenuation_filter_db = -18.0
	parent.add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()

## How far away each kind of sound can be heard (metres). Also used for the on-screen sound markers.
const GUN_RANGE := 70.0
const STEP_RANGE_SPRINT := 24.0
const STEP_RANGE_RUN := 16.0
const STEP_RANGE_WALK := 7.0
const STEP_RANGE_CROUCH := 4.0


## A 3D sound source attached to a node. polyphony = how many copies can overlap.
static func make_emitter(parent: Node3D, max_distance: float, unit_size: float, polyphony := 4) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.max_distance = max_distance
	p.unit_size = unit_size
	p.max_polyphony = polyphony
	p.attenuation_filter_cutoff_hz = 3500.0   # far away sounds get duller
	p.attenuation_filter_db = -18.0
	parent.add_child(p)
	return p


static func play(p: AudioStreamPlayer3D, stream: AudioStream, volume_db := 0.0, pitch_spread := 0.06) -> void:
	if p == null or not p.is_inside_tree():
		return
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + randf_range(-pitch_spread, pitch_spread)
	p.play()


## A flat (not 3D) sound for the player's own feedback: hit markers, kills, getting hurt.
static func play_ui(parent: Node, stream: AudioStream, volume_db := 0.0) -> void:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = volume_db
	p.process_mode = Node.PROCESS_MODE_ALWAYS
	parent.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
