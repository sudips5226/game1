class_name MixamoMoves
## The soldiers' moves from the Mixamo rifle animations, when the build has them.
## The files live in a private repo (game1-anims) because Mixamo's terms don't allow sharing them
## in a public one; the iPhone build copies them into assets/anims. Without them the game falls back
## to the Quaternius moves, so the public repo still builds and runs.
##
## The clips are loaded once and shared by every soldier. Each one moves the hips forward as the
## soldier walks; that travel is taken out (the game moves the soldier itself), keeping the sway.

const DIR := "res://assets/anims/"
## The eight directions, as [file name part, direction (x = soldier's right, y = forward)].
const DIRECTIONS := [
	["forward", Vector2(0, 1)], ["forward left", Vector2(-0.7071, 0.7071)], ["left", Vector2(-1, 0)],
	["backward left", Vector2(-0.7071, -0.7071)], ["backward", Vector2(0, -1)],
	["backward right", Vector2(0.7071, -0.7071)], ["right", Vector2(1, 0)],
	["forward right", Vector2(0.7071, 0.7071)],
]
## Each way of moving and how fast its clips travel (metres per second), measured from the clips.
const GAITS := {"walk": 1.77, "run": 4.42, "sprint": 6.63, "walk crouching": 1.88}
const IDLES := ["idle aiming", "idle crouching aiming"]
const DEATHS := ["death from the front", "death from front headshot", "death from the back",
	"death from back headshot", "death from right", "death crouching headshot front"]
const HIPS := "Skeleton3D:mixamorig_Hips"
## Optional extras (the second set of downloads); each is used only if its files are there.
const PRONE := ["Prone Idle", "Prone Forward", "Crawl Backwards In Prone", "Crouch To Prone", "Rifle Prone To Kneel"]
const CRAWLS := {"Prone Forward": 0.22, "Crawl Backwards In Prone": 0.41}    # metres per second
const RELOADS := ["reloading", "Prone Reloading"]
const THROWS := ["toss grenade", "Throw Grenade"]
## In each throw: when the arm is drawn back (held while the pin is out), and when it has finished.
const THROW_TIMES := {"toss grenade": [1.2, 2.5], "Throw Grenade": [1.45, 2.7]}
const FLINCH := "hit reaction"

static var _library: AnimationLibrary
static var _checked := false
static var _available := false


static func has_all(names: Array) -> bool:
	for n in names:
		if not ResourceLoader.exists(DIR + n + ".fbx"):
			return false
	return true


static func has_prone() -> bool:
	return available() and has_all(PRONE)


static func has_reload() -> bool:
	return available() and has_all(RELOADS)


static func has_throw() -> bool:
	return available() and has_all(THROWS)


static func has_flinch() -> bool:
	return available() and has_all([FLINCH])


## How long a clip in the library lasts.
static func length_of(clip: String) -> float:
	var a := library().get_animation(clip)
	return a.length if a else 1.0


static func available() -> bool:
	if not _checked:
		_checked = true
		_available = ResourceLoader.exists(DIR + "run forward.fbx") and ResourceLoader.exists(DIR + "idle aiming.fbx")
	return _available


## All the clips we use, in one library (built the first time it's asked for).
static func library() -> AnimationLibrary:
	if _library:
		return _library
	_library = AnimationLibrary.new()
	var names: Array[String] = []
	names.append_array(IDLES)
	names.append_array(DEATHS)
	names.append("jump loop")
	for extra in [PRONE, RELOADS, THROWS, [FLINCH]]:
		if has_all(extra):
			names.append_array(extra)
	for g in GAITS:
		for d in DIRECTIONS:
			names.append("%s %s" % [g, d[0]])
	var rests := {}
	for n in names:
		if not ResourceLoader.exists(DIR + n + ".fbx"):
			push_warning("missing animation: " + n)
			continue
		var scene: PackedScene = load(DIR + n + ".fbx")
		var node := scene.instantiate()
		var ap: AnimationPlayer = node.find_children("*", "AnimationPlayer", true, false)[0]
		var a: Animation = ap.get_animation(ap.get_animation_list()[0]).duplicate(true)
		if rests.is_empty():
			var sk: Skeleton3D = node.find_children("*", "Skeleton3D", true, false)[0]
			for b in ["Hips", "LeftUpLeg", "LeftLeg", "LeftFoot", "RightUpLeg", "RightLeg", "RightFoot"]:
				rests[b] = sk.get_bone_rest(sk.find_bone("mixamorig_" + b))
		node.free()
		var moving := not n.begins_with("death") and not n in ["Crouch To Prone", "Rifle Prone To Kneel"] \
			and not n in RELOADS and not n in THROWS and n != FLINCH
		if moving:
			a.loop_mode = Animation.LOOP_LINEAR
			_remove_travel(a)
		if _direction_of(n) != Vector2.ZERO:
			_align_steps(a, _direction_of(n), rests)
		_library.add_animation(n, a)
	return _library


## The direction a moving clip travels in (x = right, y = forward), or zero for the others.
static func _direction_of(clip: String) -> Vector2:
	for g in GAITS:
		for d in DIRECTIONS:
			if clip == "%s %s" % [g, d[0]]:
				return d[1]
	return Vector2.ZERO


## Shifts a moving clip in time so its steps line up with the other directions': at its start the
## left foot is leading in the direction of travel. Without this, blending two directions (moving
## diagonally, or turning while running) mixes one clip's left step with the other's right step,
## and the legs scissor or stiffen.
static func _align_steps(a: Animation, dir: Vector2, rests: Dictionary) -> void:
	var length := a.length
	var samples := 48
	var travel := Vector3(-dir.x, 0, dir.y)     # skeleton space: +z forward, +x the soldier's left
	var re := 0.0
	var im := 0.0
	var values: Array[float] = []
	for i in samples:
		var t := length * i / float(samples)
		var l := _foot(a, t, "Left", rests)
		var r := _foot(a, t, "Right", rests)
		values.append((l - r).dot(travel))
	var mean := 0.0
	for v in values:
		mean += v / samples
	for i in samples:
		var ang := TAU * i / float(samples)
		re += (values[i] - mean) * cos(ang)
		im += (values[i] - mean) * sin(ang)
	# the left foot leads most at this time; move it to the start of the clip
	var peak := fposmod(atan2(im, re), TAU) / TAU * length
	_shift(a, peak)


## Where a foot is (skeleton space) at time t, from the leg's tracks and the rest pose.
static func _foot(a: Animation, t: float, side: String, rests: Dictionary) -> Vector3:
	var g := Transform3D()
	for b in ["Hips", side + "UpLeg", side + "Leg", side + "Foot"]:
		var path := NodePath("Skeleton3D:mixamorig_" + b)
		var rest: Transform3D = rests[b]
		var rot := rest.basis.get_rotation_quaternion()
		var pos := rest.origin
		var rt := a.find_track(path, Animation.TYPE_ROTATION_3D)
		if rt >= 0:
			rot = a.rotation_track_interpolate(rt, t)
		var pt := a.find_track(path, Animation.TYPE_POSITION_3D)
		if pt >= 0:
			pos = a.position_track_interpolate(pt, t)
		g = g * Transform3D(Basis(rot), pos)
	return g.origin


## Moves every key of a looping clip earlier by offset seconds, wrapping round the end.
static func _shift(a: Animation, offset: float) -> void:
	var length := a.length
	if offset < 0.001 or length - offset < 0.001:
		return
	for t in a.get_track_count():
		var keys := []
		for k in a.track_get_key_count(t):
			var time := a.track_get_key_time(t, k)
			if time >= length - 0.0005 and a.track_get_key_count(t) > 1:
				continue          # the end key repeats the start one
			keys.append([fposmod(time - offset, length), a.track_get_key_value(t, k)])
		while a.track_get_key_count(t) > 0:
			a.track_remove_key(t, 0)
		keys.sort_custom(func(x, y): return x[0] < y[0])
		for kv in keys:
			match a.track_get_type(t):
				Animation.TYPE_POSITION_3D:
					a.position_track_insert_key(t, kv[0], kv[1])
				Animation.TYPE_ROTATION_3D:
					a.rotation_track_insert_key(t, kv[0], kv[1])
				Animation.TYPE_SCALE_3D:
					a.scale_track_insert_key(t, kv[0], kv[1])
				_:
					a.track_insert_key(t, kv[0], kv[1])


## Takes the steady travel out of the hips (the start-to-end drift), so the clip plays in place.
static func _remove_travel(a: Animation) -> void:
	var t := a.find_track(NodePath(HIPS), Animation.TYPE_POSITION_3D)
	if t < 0:
		return
	var count := a.track_get_key_count(t)
	if count < 2:
		return
	var p0: Vector3 = a.track_get_key_value(t, 0)
	var p1: Vector3 = a.track_get_key_value(t, count - 1)
	var drift := Vector3(p1.x - p0.x, 0, p1.z - p0.z)
	var length := a.track_get_key_time(t, count - 1)
	for k in count:
		var f := a.track_get_key_time(t, k) / maxf(length, 0.001)
		var v: Vector3 = a.track_get_key_value(t, k)
		a.track_set_key_value(t, k, v - drift * f - Vector3(p0.x, 0, p0.z))


## A skeleton to play the moves on (hidden; BodyRetarget copies its pose onto the soldier's body).
static func make_driver() -> Node3D:
	var scene: PackedScene = load(DIR + "idle aiming.fbx")
	var node: Node3D = scene.instantiate()
	var ap: AnimationPlayer = node.find_children("*", "AnimationPlayer", true, false)[0]
	for lib in ap.get_animation_library_list():
		ap.remove_animation_library(lib)
	ap.add_animation_library("", library())
	return node


## The animation tree: idles, the four ways of moving blended over eight directions, jumping and
## the deaths. Parameters: gait (walk/run/sprint/crouch), idle (stand/crouch), move (0 = still,
## 1 = moving), pace (playback speed), air, state (alive or one of the deaths).
static func make_tree() -> AnimationNodeBlendTree:
	var root := AnimationNodeBlendTree.new()
	var gait := AnimationNodeTransition.new()
	gait.xfade_time = 0.25
	var x := 0
	for g in GAITS:
		var space := AnimationNodeBlendSpace2D.new()
		space.min_space = Vector2(-1.1, -1.1)
		space.max_space = Vector2(1.1, 1.1)
		for d in DIRECTIONS:
			var n := AnimationNodeAnimation.new()
			n.animation = "%s %s" % [g, d[0]]
			space.add_blend_point(n, d[1])
		var id: String = g.replace(" ", "_")
		root.add_node(id, space, Vector2(0, x * 150))
		gait.add_input(id)
		x += 1
	root.add_node("gait", gait, Vector2(300, 0))
	for i in GAITS.size():
		root.connect_node("gait", i, (GAITS.keys()[i] as String).replace(" ", "_"))
	var pace := AnimationNodeTimeScale.new()
	root.add_node("pace", pace, Vector2(500, 0))
	root.connect_node("pace", 0, "gait")

	var idle := AnimationNodeTransition.new()
	idle.xfade_time = 0.3
	for i in IDLES.size():
		var n := AnimationNodeAnimation.new()
		n.animation = IDLES[i]
		root.add_node("idle_%d" % i, n, Vector2(300, 600 + i * 120))
		idle.add_input(["stand", "crouch"][i])
	root.add_node("idle", idle, Vector2(500, 600))
	root.connect_node("idle", 0, "idle_0")
	root.connect_node("idle", 1, "idle_1")

	var move := AnimationNodeBlend2.new()
	root.add_node("move", move, Vector2(700, 300))
	root.connect_node("move", 0, "idle")
	root.connect_node("move", 1, "pace")

	var jump := AnimationNodeAnimation.new()
	jump.animation = "jump loop"
	root.add_node("jump", jump, Vector2(700, 600))
	var air := AnimationNodeBlend2.new()
	root.add_node("air", air, Vector2(900, 300))
	root.connect_node("air", 0, "move")
	root.connect_node("air", 1, "jump")
	var last := "air"

	# lying down: crawl back (-1), still (0), crawl forward (1); getting down and up are played
	# by hand (seeked) so they keep in step with the game's own timing
	if has_all(PRONE):
		var crawl := AnimationNodeBlend3.new()
		root.add_node("crawl", crawl, Vector2(700, 900))
		for c in [["crawl_back", "Crawl Backwards In Prone", 0], ["prone_idle", "Prone Idle", 1], ["crawl_fwd", "Prone Forward", 2]]:
			var n := AnimationNodeAnimation.new()
			n.animation = c[1]
			root.add_node(c[0], n, Vector2(500, 900 + c[2] * 100))
			root.connect_node("crawl", c[2], c[0])
		var crawl_pace := AnimationNodeTimeScale.new()
		root.add_node("crawl_pace", crawl_pace, Vector2(900, 900))
		root.connect_node("crawl_pace", 0, "crawl")
		for c in [["down", "Crouch To Prone"], ["up", "Rifle Prone To Kneel"]]:
			var n := AnimationNodeAnimation.new()
			n.animation = c[1]
			root.add_node(c[0] + "_clip", n, Vector2(700, 1300))
			var seek := AnimationNodeTimeSeek.new()
			root.add_node(c[0], seek, Vector2(900, 1300))
			root.connect_node(c[0], 0, c[0] + "_clip")
		var body := AnimationNodeTransition.new()
		body.xfade_time = 0.2
		for i in 4:
			body.add_input(["standing", "prone", "down", "up"][i])
		root.add_node("body", body, Vector2(1100, 600))
		root.connect_node("body", 0, last)
		root.connect_node("body", 1, "crawl_pace")
		root.connect_node("body", 2, "down")
		root.connect_node("body", 3, "up")
		last = "body"

	# reloading and throwing: the upper body plays the clip (seeked to match the game's timing),
	# the legs keep moving
	for layer in [["reload", RELOADS], ["nade", THROWS]]:
		var clips: Array = layer[1]
		if not has_all(clips):
			continue
		var id: String = layer[0]
		var kind := AnimationNodeTransition.new()
		kind.xfade_time = 0.2
		kind.add_input("stand")
		kind.add_input("prone")
		root.add_node(id + "_kind", kind, Vector2(1100, 1500))
		for i in 2:
			var n := AnimationNodeAnimation.new()
			n.animation = clips[i]
			root.add_node("%s_%d" % [id, i], n, Vector2(900, 1500 + i * 100))
			root.connect_node(id + "_kind", i, "%s_%d" % [id, i])
		var seek := AnimationNodeTimeSeek.new()
		root.add_node(id + "_seek", seek, Vector2(1300, 1500))
		root.connect_node(id + "_seek", 0, id + "_kind")
		var mix := AnimationNodeBlend2.new()
		_upper_body(mix, false)
		root.add_node(id, mix, Vector2(1500, 600))
		root.connect_node(id, 0, last)
		root.connect_node(id, 1, id + "_seek")
		last = id

	# flinching when hit: the chest and head only, so the hands stay on the gun
	if has_all([FLINCH]):
		var n := AnimationNodeAnimation.new()
		n.animation = FLINCH
		root.add_node("flinch_clip", n, Vector2(1500, 900))
		var shot := AnimationNodeOneShot.new()
		shot.fadein_time = 0.05
		shot.fadeout_time = 0.15
		_upper_body(shot, true)
		root.add_node("flinch", shot, Vector2(1700, 600))
		root.connect_node("flinch", 0, last)
		root.connect_node("flinch", 1, "flinch_clip")
		last = "flinch"

	var state := AnimationNodeTransition.new()
	state.xfade_time = 0.15
	state.add_input("alive")
	root.add_node("state", state, Vector2(1900, 300))
	root.connect_node("state", 0, last)
	for i in DEATHS.size():
		var n := AnimationNodeAnimation.new()
		n.animation = DEATHS[i]
		root.add_node("death_%d" % i, n, Vector2(900, 700 + i * 120))
		state.add_input("death_%d" % i)
		root.connect_node("state", i + 1, "death_%d" % i)
	root.connect_node("output", 0, "state")
	return root


## Limits a blend to the upper body: spine, neck, head and, unless torso_only, the arms and hands.
static func _upper_body(node: AnimationNode, torso_only: bool) -> void:
	node.filter_enabled = true
	var sk: Skeleton3D = null
	var scene: PackedScene = load(DIR + "idle aiming.fbx")
	var tmp := scene.instantiate()
	sk = tmp.find_children("*", "Skeleton3D", true, false)[0]
	for i in sk.get_bone_count():
		var b := sk.get_bone_name(i)
		var upper := b.contains("Spine") or b.contains("Neck") or b.contains("Head")
		if not torso_only:
			upper = upper or b.contains("Shoulder") or b.contains("Arm") or b.contains("Hand")
		if upper and not (torso_only and b.contains("Hand")):
			node.set_filter_path(NodePath("Skeleton3D:" + b), true)
	tmp.free()
