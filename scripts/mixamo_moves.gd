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

static var _library: AnimationLibrary
static var _checked := false
static var _available := false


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
	for g in GAITS:
		for d in DIRECTIONS:
			names.append("%s %s" % [g, d[0]])
	for n in names:
		if not ResourceLoader.exists(DIR + n + ".fbx"):
			push_warning("missing animation: " + n)
			continue
		var scene: PackedScene = load(DIR + n + ".fbx")
		var node := scene.instantiate()
		var ap: AnimationPlayer = node.find_children("*", "AnimationPlayer", true, false)[0]
		var a: Animation = ap.get_animation(ap.get_animation_list()[0]).duplicate(true)
		node.free()
		var moving := not n.begins_with("death")
		if moving:
			a.loop_mode = Animation.LOOP_LINEAR
			_remove_travel(a)
		_library.add_animation(n, a)
	return _library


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

	var state := AnimationNodeTransition.new()
	state.xfade_time = 0.15
	state.add_input("alive")
	root.add_node("state", state, Vector2(1100, 300))
	root.connect_node("state", 0, "air")
	for i in DEATHS.size():
		var n := AnimationNodeAnimation.new()
		n.animation = DEATHS[i]
		root.add_node("death_%d" % i, n, Vector2(900, 700 + i * 120))
		state.add_input("death_%d" % i)
		root.connect_node("state", i + 1, "death_%d" % i)
	root.connect_node("output", 0, "state")
	return root
