class_name SwatModel
extends Node3D
## The soldier's body: Quaternius' SWAT character (CC0) with its own animations for idle,
## running in every direction and dying, blended by speed and direction.
## On top of the animations, SwatPose (a skeleton modifier) bends the spine to follow the aim,
## crouches by lowering the hips and bending the knees, and puts both hands on the rifle.
##
## Same interface as the old box soldier: build(), animate(), kick(), reset(), muzzle, flash.

const SCENE := preload("res://assets/characters/swat.gltf")
const LOOPING := ["Idle_Gun", "Run", "Run_Back", "Run_Left", "Run_Right", "Walk"]

var skeleton: Skeleton3D
var tree: AnimationTree
var pose: SwatPose
var weapon_root: Node3D        # placed every frame by SwatPose at the soldier's shoulder
var weapons := {}              # id -> Node3D model
var muzzle: Node3D
var flash: MeshInstance3D
var _muzzles := {}

var _kick := 0.0
var _death := 0.0
var _current_weapon := "rifle"


var mixamo := false     # moving with the Mixamo rifle animations (when the build has them)
## Set by the soldier each frame: aiming, shooting or peeking. Otherwise (Mixamo moves only) the body
## turns to run the way it's going with the gun lowered, PUBG style; in a fight it faces the aim
## and strafes.
var combat := false
var lean := 0.0         # peeking: -1 left, 1 right
var _gait := ""
var _deaths := 0
var _turn := 0.0        # how far the body is turned from the aim towards the way it's moving
var _since_fire := 9.0
var cooking := false    # set by the soldier: a grenade's pin is out
var _was_cooking := false
var _throw := -1.0      # seconds into a throw after the grenade left the hand, or -1
var _last_prone := 0.0
var _prone_clips := false
var _reload_clip := false
var _throw_clip := false


func build(team_color: Color) -> void:
	mixamo = MixamoMoves.available()
	var body: Node3D = MixamoMoves.make_driver() if mixamo else SCENE.instantiate()
	body.rotation.y = PI          # the model faces +z; our soldiers face -z
	add_child(body)
	skeleton = body.find_children("*", "Skeleton3D", true, false)[0]
	var player: AnimationPlayer = body.find_children("*", "AnimationPlayer", true, false)[0]
	if not mixamo:
		for a in LOOPING:
			player.get_animation(a).loop_mode = Animation.LOOP_LINEAR

	# what you see is the realistic Rocketbox soldier; the SWAT body underneath only drives its moves
	for mi in skeleton.find_children("*", "MeshInstance3D", true, false):
		mi.visible = false
	var team := 0 if team_color.b > team_color.r else 1
	var real: Node3D = BODY.instantiate()
	real.rotation.y = PI
	add_child(real)
	body_skeleton = real.find_children("*", "Skeleton3D", true, false)[0]
	for ap in real.find_children("*", "AnimationPlayer", true, false):
		ap.queue_free()       # its only clip is a T-pose; the moves come from the SWAT skeleton
	_dress_body(team)

	_build_tree(player)

	weapon_root = Node3D.new()
	skeleton.add_child(weapon_root)
	weapons["rifle"] = _build_rifle()
	weapons["shotgun"] = _build_shotgun()
	weapons["akm"] = _build_akm()
	weapons["smg"] = _build_smg()
	weapons["sniper"] = _build_sniper()
	for id in weapons:
		weapon_root.add_child(weapons[id])

	var flash_mesh := SphereMesh.new()
	flash_mesh.radius = 0.08
	flash_mesh.height = 0.16
	var flash_mat := StandardMaterial3D.new()
	flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_mat.albedo_color = Color(1.0, 0.85, 0.4)
	flash_mesh.material = flash_mat
	flash = MeshInstance3D.new()
	flash.mesh = flash_mesh
	flash.visible = false
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	pose = MixamoPose.new() if mixamo else SwatPose.new()
	pose.weapon_root = weapon_root
	skeleton.add_child(pose)
	var copy := BodyRetarget.new()
	if mixamo:
		copy.setup(skeleton, body_skeleton, BodyRetarget.mixamo_map(), "mixamorig_Hips")
	else:
		copy.setup(skeleton, body_skeleton)
	copy.pose = pose
	copy.weapon_root = weapon_root
	skeleton.add_child(copy)    # after SwatPose, so it copies the finished pose
	set_weapon("rifle")


## The Rocketbox soldier's own textures (colour, bumps, shininess). The orange team's uniform is
## warmed towards desert tan so the teams are easy to tell apart.
const BODY := preload("res://assets/characters/soldier/soldier.fbx")
const BODY_PARTS := ["body", "head", "helmet", "equipment"]
const TEAM_TINT := [Color(0.95, 1.0, 1.08), Color(1.1, 1.0, 0.84)]
static var _body_mats := {}
static var _body_mesh: ArrayMesh

var body_skeleton: Skeleton3D


func _dress_body(team: int) -> void:
	var mi: MeshInstance3D = body_skeleton.find_children("*", "MeshInstance3D", true, false)[0]
	if _body_mesh == null:
		# the same mesh without the pack's holstered pistol (the last part)
		_body_mesh = mi.mesh.duplicate()
		for i in range(_body_mesh.get_surface_count() - 1, -1, -1):
			var m: Material = _body_mesh.surface_get_material(i)
			if m and m.resource_name.ends_with("pistol"):
				_body_mesh.surface_remove(i)
	mi.mesh = _body_mesh
	for i in _body_mesh.get_surface_count():
		var m: Material = _body_mesh.surface_get_material(i)
		var part := ""
		for p in BODY_PARTS:
			if m and m.resource_name.ends_with(p):
				part = p
		if part != "":
			mi.set_surface_override_material(i, _body_mat(part, team))


static func _body_mat(part: String, team: int) -> StandardMaterial3D:
	var key := "%s_%d" % [part, team]
	if _body_mats.has(key):
		return _body_mats[key]
	var base := "res://assets/characters/soldier/" + part
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(base + "_albedo.jpg")
	if part != "head":
		m.albedo_color = TEAM_TINT[team]
	m.normal_enabled = true
	m.normal_texture = load(base + "_normal.png")
	m.roughness_texture = load(base + "_rough.jpg")
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.roughness = 1.0
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	# a soft rim of light on the edges, so soldiers in the shade still stand out from the wall behind
	m.rim_enabled = true
	m.rim = 0.2
	m.rim_tint = 0.6
	_body_mats[key] = m
	return m


func _build_tree(player: AnimationPlayer) -> void:
	tree = AnimationTree.new()
	add_child(tree)
	tree.anim_player = tree.get_path_to(player)
	if mixamo:
		tree.tree_root = MixamoMoves.make_tree()
		tree.active = true
		tree.set("parameters/state/transition_request", "alive")
		_deaths = MixamoMoves.DEATHS.size()
		_prone_clips = MixamoMoves.has_prone()
		_reload_clip = MixamoMoves.has_reload()
		_throw_clip = MixamoMoves.has_throw()
		if _prone_clips:
			tree.set("parameters/body/transition_request", "standing")
		return
	var root := AnimationNodeBlendTree.new()

	# running in any direction: x = right, y = forward (in metres per second / run speed)
	var loco := AnimationNodeBlendSpace2D.new()
	for p in [["Idle_Gun", Vector2(0, 0)], ["Run", Vector2(0, 1)], ["Run_Back", Vector2(0, -1)],
			["Run_Left", Vector2(-1, 0)], ["Run_Right", Vector2(1, 0)]]:
		var n := AnimationNodeAnimation.new()
		n.animation = p[0]
		loco.add_blend_point(n, p[1])
	root.add_node("loco", loco, Vector2(0, 0))
	var speed := AnimationNodeTimeScale.new()
	root.add_node("speed", speed, Vector2(200, 0))
	root.connect_node("speed", 0, "loco")

	var death := AnimationNodeAnimation.new()
	death.animation = "Death"
	root.add_node("death", death, Vector2(200, 150))

	var state := AnimationNodeTransition.new()
	state.add_input("alive")
	state.add_input("dead")
	state.xfade_time = 0.12
	root.add_node("state", state, Vector2(400, 0))
	root.connect_node("state", 0, "speed")
	root.connect_node("state", 1, "death")
	root.connect_node("output", 0, "state")
	tree.tree_root = root
	tree.active = true


func set_weapon(id: String) -> void:
	_current_weapon = id
	for w in weapons:
		weapons[w].visible = w == id
	if flash.get_parent():
		flash.get_parent().remove_child(flash)
	muzzle = _muzzles[id]
	muzzle.add_child(flash)
	pose.grip_offset_left = GRIP_LEFT.get(id, 0.34)


## How far forward the left hand holds each gun (metres from the right-hand grip).
const GRIP_LEFT := {"rifle": 0.34, "akm": 0.33, "smg": 0.2, "sniper": 0.4, "shotgun": 0.38}
const KICK := {"rifle": 0.25, "akm": 0.35, "smg": 0.18, "sniper": 0.9, "shotgun": 0.6}


func reset() -> void:
	_death = 0.0
	_kick = 0.0
	_turn = 0.0
	_throw = -1.0
	cooking = false
	_was_cooking = false
	_last_prone = 0.0
	if mixamo:
		for layer in ["reload", "nade"]:
			if tree.get("parameters/%s/blend_amount" % layer) != null:
				tree.set("parameters/%s/blend_amount" % layer, 0.0)
		if _prone_clips:
			tree.set("parameters/body/transition_request", "standing")
		pose.carry = 0.0
	rotation = Vector3.ZERO
	position = Vector3.ZERO
	tree.set("parameters/state/transition_request", "alive")
	weapon_root.visible = true
	pose.active = true


## A flinch of the chest and head when hit (Mixamo moves only).
func flinch() -> void:
	if mixamo and MixamoMoves.has_flinch() and _death == 0.0:
		tree.set("parameters/flinch/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


func kick() -> void:
	_since_fire = 0.0
	_kick = minf(_kick + float(KICK.get(_current_weapon, 0.25)), 1.0)


func animate(delta: float, local_vel: Vector3, on_floor: bool, crouch: float, sprinting: bool,
		aim_pitch: float, reload: float, dead: bool, prone := 0.0) -> void:
	if dead:
		if _death == 0.0:
			if mixamo and _prone_clips and prone > 0.5:
				tree.set("parameters/crawl_pace/scale", 0.0)    # lying down already: stay still
			elif mixamo:
				var pick := randi() % _deaths
				if crouch > 0.5:
					pick = _deaths - 1     # the crouching death
				tree.set("parameters/state/transition_request", "death_%d" % pick)
			else:
				tree.set("parameters/state/transition_request", "dead")
			weapon_root.visible = false
			pose.active = false
		_death = minf(1.0, _death + delta)
		rotation.x = 0.0
		position = Vector3.ZERO
		return

	var flat := Vector2(local_vel.x, -local_vel.z)
	var speed := flat.length()
	var dir := flat / maxf(speed, 0.01)
	if mixamo:
		_animate_mixamo(delta, speed, dir, on_floor, crouch, sprinting, prone)
		_animate_hands(delta, reload, prone)
	else:
		_animate_swat(speed, dir, crouch)

	_kick = move_toward(_kick, 0.0, delta * 5.0)
	pose.aim_pitch = 0.0 if sprinting else aim_pitch * (1.0 - pose.lower)
	pose.lean = lean
	pose.crouch = crouch * (1.0 - prone)
	pose.sprint = move_toward(pose.sprint, 1.0 if sprinting else 0.0, delta * 6.0)
	pose.reload = -1.0 if _reload_clip else reload
	pose.kick = _kick
	pose.airborne = not on_floor
	if _prone_clips:
		# the prone clips lie down themselves; the chest stays on the ground
		pose.aim_pitch *= 1.0 - 0.7 * prone
		rotation = Vector3(0, _turn, 0)
		position = Vector3.ZERO
		pose.prone = 0.0
		return

	# prone: lie on the belly over the feet position, head up
	rotation.x = -1.42 * prone
	rotation.y = _turn
	position = Vector3(0, 0.18 * prone, 0.9 * prone)
	pose.prone = prone


## Picks the way of moving (walk, run, sprint or crouched walk) from the speed, the direction
## blend from the direction, and plays the clip just fast enough for the feet to keep up.
func _animate_mixamo(delta: float, speed: float, dir: Vector2, on_floor: bool, crouch: float,
		sprinting: bool, prone: float) -> void:
	_since_fire += delta
	var lying := _prone_clips and prone > 0.5
	var fighting := combat or _since_fire < 1.2 or (prone > 0.3 and not _prone_clips)
	var free := (not fighting or sprinting) and speed > 0.8 and on_floor
	# turn the body towards the way it's moving (or back to the aim)
	var heading := atan2(dir.x, dir.y)          # 0 = straight ahead, positive = to the right
	var want := -heading if free else 0.0
	if lying:
		# there's no sideways crawl: the body turns to crawl that way (backwards for behind)
		free = speed > 0.3
		if not free:
			want = 0.0
		elif absf(heading) < 2.0:
			want = -heading
		else:
			want = -(heading - signf(heading) * PI)
	_turn = lerp_angle(_turn, want, 1.0 - exp(-(9.0 if free else 14.0) * delta))
	var local := heading + _turn                 # the way it's moving, seen from the body
	var local_dir := Vector2(sin(local), cos(local))
	pose.lower = move_toward(pose.lower, 1.0 if free else 0.0, delta * 5.0)

	var gait := _gait
	if crouch > 0.5 or prone > 0.5:
		gait = "walk_crouching"
	elif sprinting and speed > 3.0:
		gait = "sprint"
	elif free and (speed > 3.2 or (speed > 2.6 and _gait != "walk")):
		gait = "sprint"      # an upright run with long strides, played slower
	elif speed > 3.2 or (speed > 2.6 and _gait == "run"):
		gait = "run"         # the tactical jog with the gun up, for running while shooting
	else:
		gait = "walk"
	if gait != _gait:
		_gait = gait
		tree.set("parameters/gait/transition_request", gait)
	var d: Vector2 = tree.get("parameters/" + gait + "/blend_position")
	tree.set("parameters/" + gait + "/blend_position", d.lerp(local_dir, 1.0 - exp(-12.0 * delta)) if d != Vector2.ZERO else local_dir)
	tree.set("parameters/idle/transition_request", "crouch" if crouch > 0.5 else "stand")
	var moving := clampf((speed - 0.15) / 0.6, 0.0, 1.0)
	var m: float = tree.get("parameters/move/blend_amount")
	tree.set("parameters/move/blend_amount", move_toward(m, moving, delta * 6.0))
	var clip_speed: float = MixamoMoves.GAITS[gait.replace("_", " ")]
	tree.set("parameters/pace/scale", clampf(speed / clip_speed, 0.6, 1.6) if speed > 0.3 else 1.0)
	var a: float = tree.get("parameters/air/blend_amount")
	tree.set("parameters/air/blend_amount", move_toward(a, 0.0 if on_floor else 1.0, delta * 5.0))
	if _prone_clips:
		_animate_prone(delta, speed, local_dir, prone)


## Lying down, crawling, and getting down or up (the clips are seeked to the game's prone timing).
func _animate_prone(delta: float, speed: float, local_dir: Vector2, prone: float) -> void:
	var body := "standing"
	if prone >= 0.999:
		body = "prone"
	elif prone > 0.001:
		body = "down" if prone >= _last_prone else "up"
	_last_prone = prone
	if tree.get("parameters/body/current_state") != body:
		tree.set("parameters/body/transition_request", body)
	if body == "down":
		tree.set("parameters/down/seek_request", prone * MixamoMoves.length_of("Crouch To Prone") * 0.98)
	elif body == "up":
		tree.set("parameters/up/seek_request", (1.0 - prone) * MixamoMoves.length_of("Rifle Prone To Kneel") * 0.98)
	var crawl := 0.0
	if speed > 0.3:
		crawl = 1.0 if local_dir.y >= 0.0 else -1.0
	var c: float = tree.get("parameters/crawl/blend_amount")
	tree.set("parameters/crawl/blend_amount", move_toward(c, crawl, delta * 4.0))
	var clip_speed: float = MixamoMoves.CRAWLS["Prone Forward" if crawl >= 0.0 else "Crawl Backwards In Prone"]
	tree.set("parameters/crawl_pace/scale", clampf(speed / clip_speed, 0.8, 2.6) if speed > 0.3 else 1.0)
	# the gun goes with the hands while getting down or up
	var changing := 1.0 if body == "down" or body == "up" else 0.0
	_carry_changing = move_toward(_carry_changing, changing, delta * 8.0)


var _carry_changing := 0.0


## Reloading and grenades (upper body), and how much the gun is carried by the hand.
func _animate_hands(delta: float, reload: float, prone: float) -> void:
	var lying := prone > 0.5
	var r := 0.0
	if _reload_clip:
		var reloading := reload >= 0.0
		var amount: float = tree.get("parameters/reload/blend_amount")
		amount = move_toward(amount, 1.0 if reloading else 0.0, delta * 6.0)
		tree.set("parameters/reload/blend_amount", amount)
		if reloading:
			var kind := "prone" if lying and _prone_clips else "stand"
			if tree.get("parameters/reload_kind/current_state") != kind:
				tree.set("parameters/reload_kind/transition_request", kind)
			var clip: String = MixamoMoves.RELOADS[1 if kind == "prone" else 0]
			tree.set("parameters/reload_seek/seek_request", clampf(reload, 0.0, 1.0) * MixamoMoves.length_of(clip) * 0.98)
		r = amount
	var g := 0.0
	if _throw_clip:
		var clip: String = MixamoMoves.THROWS[1 if lying and _prone_clips else 0]
		var times: Array = MixamoMoves.THROW_TIMES[clip]
		if _was_cooking and not cooking and _death == 0.0:
			_throw = 0.0               # the grenade just left the hand
		_was_cooking = cooking
		var t := -1.0
		if cooking:
			t = times[0]
		elif _throw >= 0.0:
			_throw += delta
			t = times[0] + _throw * 1.4
			if t >= times[1]:
				_throw = -1.0
				t = -1.0
		var amount: float = tree.get("parameters/nade/blend_amount")
		amount = move_toward(amount, 1.0 if t >= 0.0 else 0.0, delta * 6.0)
		tree.set("parameters/nade/blend_amount", amount)
		if t >= 0.0:
			var kind := "prone" if lying and _prone_clips else "stand"
			if tree.get("parameters/nade_kind/current_state") != kind:
				tree.set("parameters/nade_kind/transition_request", kind)
			# while the pin is out, ease towards the drawn-back pose
			tree.set("parameters/nade_seek/seek_request", t)
		g = amount
		# the gun is slung while throwing
		weapon_root.visible = g < 0.3
	pose.carry = maxf(r, _carry_changing)


func _animate_swat(speed: float, dir: Vector2, crouch: float) -> void:
	var amount := clampf(speed / 4.0, 0.0, 1.0)
	tree.set("parameters/loco/blend_position", dir * amount)
	# play the run cycle faster or slower to match the actual speed, so feet don't slide
	var anim_speed := 1.0 if speed < 0.3 else clampf(speed / 4.6, 0.55, 1.6)
	if crouch > 0.5:
		anim_speed *= 0.8
	tree.set("parameters/speed/scale", anim_speed)


# --- weapon models (built from parts and merged into one mesh per gun; they point along +z) ---
# Each part: [shape, size, position, material, rotation]. Shapes: "box", "cyl" (size = radius, length,
# radius at the far end; it lies along z), "oct" (an eight-sided tube, same sizes).
# Materials: "metal" (blued steel), "poly" (black polymer), "tan" (sand polymer), "wood", "olive", "glass".

static var _gun_mats := {}


static func _gun_mat(kind: String) -> Material:
	if _gun_mats.has(kind):
		return _gun_mats[kind]
	var m := StandardMaterial3D.new()
	var rough_tex: Texture2D = load("res://assets/textures/painted_steel_rough.jpg")
	match kind:
		"metal":
			m.albedo_color = Color(0.09, 0.09, 0.10)
			m.metallic = 0.8
			m.roughness = 0.55
			m.roughness_texture = rough_tex
		"poly":
			m.albedo_color = Color(0.055, 0.055, 0.06)
			m.roughness = 0.7
		"tan":
			m.albedo_color = Color(0.50, 0.43, 0.32)
			m.roughness = 0.75
		"olive":
			m.albedo_color = Color(0.27, 0.29, 0.20)
			m.roughness = 0.75
		"wood":
			m.albedo_texture = load("res://assets/textures/plywood_albedo.jpg")
			m.albedo_color = Color(0.78, 0.45, 0.25)
			m.roughness = 0.45
		"glass":
			m.albedo_color = Color(0.05, 0.12, 0.10)
			m.metallic = 0.5
			m.roughness = 0.05
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(6, 6, 6)
	_gun_mats[kind] = m
	return m


## Builds one gun from its parts as a single mesh (one draw per material), plus its muzzle point.
func _gun(id: String, parts: Array, muzzle_pos: Vector3) -> Node3D:
	var g := Node3D.new()
	var tools := {}
	for part in parts:
		var shape: String = part[0]
		var size: Vector3 = part[1]
		var pos: Vector3 = part[2]
		var kind: String = part[3]
		var rot: Vector3 = part[4] if part.size() > 4 else Vector3.ZERO
		var prim: PrimitiveMesh
		var xf := Transform3D(Basis.from_euler(rot), pos)
		if shape == "box":
			var b := BoxMesh.new()
			b.size = size
			prim = b
		else:
			var c := CylinderMesh.new()
			c.bottom_radius = size.x
			c.top_radius = size.z if size.z > 0.0 else size.x
			c.height = size.y
			c.radial_segments = 8 if shape == "oct" else 12
			c.rings = 1
			prim = c
			xf = xf * Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3.ZERO)   # lie along +z
		if not tools.has(kind):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			tools[kind] = st
		(tools[kind] as SurfaceTool).append_from(prim, 0, xf)
	var mesh := ArrayMesh.new()
	for kind in tools:
		var st: SurfaceTool = tools[kind]
		st.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _gun_mat(kind))
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	g.add_child(mi)
	var m := Node3D.new()
	m.position = muzzle_pos
	g.add_child(m)
	_muzzles[id] = m
	return g


## A row of rail teeth along z on top of something.
static func _rail(parts: Array, from_z: float, to_z: float, y: float, kind := "metal") -> void:
	parts.append(["box", Vector3(0.024, 0.008, to_z - from_z), Vector3(0, y, (from_z + to_z) / 2), kind])
	var z := from_z + 0.006
	while z < to_z - 0.004:
		parts.append(["box", Vector3(0.026, 0.006, 0.006), Vector3(0, y + 0.007, z), kind])
		z += 0.0125


## M4-style carbine: flat-top upper with a red-dot, free-float rail handguard, sand furniture.
## Origin = right-hand grip.
func _build_rifle() -> Node3D:
	var p: Array = [
		["box", Vector3(0.05, 0.055, 0.26), Vector3(0, 0.068, 0.08), "metal"],          # upper receiver
		["box", Vector3(0.048, 0.05, 0.2), Vector3(0, 0.018, 0.06), "metal"],           # lower receiver
		["box", Vector3(0.05, 0.03, 0.06), Vector3(0, 0.0, 0.14), "metal"],             # magwell
		["box", Vector3(0.03, 0.012, 0.04), Vector3(0.0, 0.09, -0.03), "metal"],        # charging handle
		["box", Vector3(0.012, 0.02, 0.05), Vector3(0.028, 0.065, 0.1), "metal"],       # ejection port cover
		["oct", Vector3(0.033, 0.27, 0), Vector3(0, 0.068, 0.345), "tan"],             # handguard
		["cyl", Vector3(0.011, 0.24, 0), Vector3(0, 0.068, 0.58), "metal"],             # barrel
		["cyl", Vector3(0.016, 0.06, 0.016), Vector3(0, 0.068, 0.7), "metal"],          # flash hider
		["box", Vector3(0.036, 0.11, 0.045), Vector3(0, -0.035, 0.0), "tan", Vector3(-0.35, 0, 0)],    # grip
		["box", Vector3(0.008, 0.01, 0.06), Vector3(0, -0.02, 0.07), "metal"],          # trigger guard
		["box", Vector3(0.042, 0.13, 0.068), Vector3(0, -0.06, 0.15), "poly", Vector3(0.18, 0, 0)],    # magazine
		["cyl", Vector3(0.016, 0.2, 0), Vector3(0, 0.055, -0.1), "metal"],              # buffer tube
		["box", Vector3(0.045, 0.085, 0.16), Vector3(0, 0.03, -0.2), "tan"],            # stock
		["box", Vector3(0.046, 0.1, 0.02), Vector3(0, 0.025, -0.285), "poly"],          # butt pad
		["box", Vector3(0.03, 0.025, 0.05), Vector3(0, 0.11, 0.08), "metal"],           # optic mount
		["cyl", Vector3(0.02, 0.07, 0), Vector3(0, 0.138, 0.08), "metal"],              # red-dot tube
		["cyl", Vector3(0.017, 0.005, 0), Vector3(0, 0.138, 0.118), "glass"],           # lens
		["box", Vector3(0.026, 0.06, 0.035), Vector3(0, 0.02, 0.4), "poly", Vector3(0.1, 0, 0)],     # vertical grip
	]
	_rail(p, -0.02, 0.2, 0.1)
	_rail(p, 0.22, 0.47, 0.104)
	return _gun("rifle", p, Vector3(0, 0.068, 0.73))


## Pump shotgun: wooden stock and fore-end, tube magazine.
func _build_shotgun() -> Node3D:
	var p: Array = [
		["box", Vector3(0.05, 0.07, 0.24), Vector3(0, 0.05, 0.06), "metal"],           # receiver
		["cyl", Vector3(0.014, 0.6, 0), Vector3(0, 0.07, 0.48), "metal"],              # barrel
		["cyl", Vector3(0.013, 0.48, 0), Vector3(0, 0.035, 0.42), "metal"],            # tube magazine
		["cyl", Vector3(0.026, 0.17, 0), Vector3(0, 0.04, 0.4), "wood"],               # pump
		["box", Vector3(0.006, 0.012, 0.006), Vector3(0, 0.088, 0.76), "metal"],       # bead sight
		["box", Vector3(0.008, 0.01, 0.06), Vector3(0, 0.0, 0.05), "metal"],           # trigger guard
		["box", Vector3(0.04, 0.1, 0.06), Vector3(0, -0.035, -0.02), "wood", Vector3(-0.35, 0, 0)],  # grip
		["box", Vector3(0.045, 0.09, 0.24), Vector3(0, 0.02, -0.2), "wood", Vector3(0.08, 0, 0)],    # stock
		["box", Vector3(0.046, 0.1, 0.02), Vector3(0, 0.01, -0.325), "poly"],          # recoil pad
	]
	return _gun("shotgun", p, Vector3(0, 0.07, 0.8))


## AKM: stamped receiver, wooden furniture, curved magazine.
func _build_akm() -> Node3D:
	var p: Array = [
		["box", Vector3(0.05, 0.07, 0.34), Vector3(0, 0.05, 0.08), "metal"],           # receiver
		["box", Vector3(0.046, 0.018, 0.3), Vector3(0, 0.093, 0.08), "metal"],         # dust cover
		["box", Vector3(0.012, 0.02, 0.05), Vector3(0.03, 0.06, 0.14), "metal"],       # charging handle
		["oct", Vector3(0.03, 0.2, 0), Vector3(0, 0.045, 0.35), "wood"],               # lower handguard
		["cyl", Vector3(0.017, 0.18, 0), Vector3(0, 0.09, 0.34), "wood"],              # gas tube cover
		["cyl", Vector3(0.011, 0.26, 0), Vector3(0, 0.05, 0.58), "metal"],             # barrel
		["box", Vector3(0.03, 0.03, 0.04), Vector3(0, 0.09, 0.47), "metal"],           # gas block
		["cyl", Vector3(0.016, 0.05, 0.014), Vector3(0, 0.05, 0.72), "metal"],         # muzzle brake
		["box", Vector3(0.008, 0.04, 0.01), Vector3(0, 0.08, 0.66), "metal"],          # front sight
		["box", Vector3(0.036, 0.11, 0.05), Vector3(0, -0.035, 0.0), "wood", Vector3(-0.35, 0, 0)],  # grip
		["box", Vector3(0.008, 0.01, 0.06), Vector3(0, -0.01, 0.06), "metal"],         # trigger guard
		["box", Vector3(0.04, 0.09, 0.07), Vector3(0, -0.02, 0.16), "metal", Vector3(0.15, 0, 0)],   # magazine top
		["box", Vector3(0.04, 0.09, 0.07), Vector3(0, -0.095, 0.2), "metal", Vector3(0.5, 0, 0)],    # magazine curve
		["box", Vector3(0.042, 0.08, 0.24), Vector3(0, 0.02, -0.21), "wood", Vector3(0.12, 0, 0)],   # stock
	]
	return _gun("akm", p, Vector3(0, 0.05, 0.75))


## Compact SMG: polymer body, folding stock, long magazine.
func _build_smg() -> Node3D:
	var p: Array = [
		["box", Vector3(0.052, 0.08, 0.28), Vector3(0, 0.05, 0.06), "poly"],           # body
		["box", Vector3(0.04, 0.012, 0.2), Vector3(0, 0.096, 0.06), "metal"],          # top rail base
		["cyl", Vector3(0.012, 0.08, 0), Vector3(0, 0.06, 0.24), "metal"],             # barrel
		["cyl", Vector3(0.018, 0.04, 0), Vector3(0, 0.06, 0.28), "metal"],             # thread cap
		["box", Vector3(0.036, 0.1, 0.05), Vector3(0, -0.035, 0.0), "poly", Vector3(-0.3, 0, 0)],    # grip
		["box", Vector3(0.03, 0.16, 0.042), Vector3(0, -0.07, 0.12), "metal"],         # magazine
		["box", Vector3(0.026, 0.055, 0.035), Vector3(0, -0.015, 0.2), "poly"],        # foregrip
		["box", Vector3(0.012, 0.03, 0.18), Vector3(0.018, 0.04, -0.15), "metal"],     # stock arm
		["box", Vector3(0.012, 0.03, 0.18), Vector3(-0.018, 0.04, -0.15), "metal"],    # stock arm
		["box", Vector3(0.05, 0.07, 0.015), Vector3(0, 0.03, -0.24), "poly"],          # butt plate
		["box", Vector3(0.028, 0.03, 0.06), Vector3(0, 0.12, 0.05), "poly"],           # sight body
		["box", Vector3(0.026, 0.024, 0.004), Vector3(0, 0.126, 0.082), "glass"],      # sight window
	]
	_rail(p, -0.04, 0.16, 0.1)
	return _gun("smg", p, Vector3(0, 0.06, 0.31))


## Bolt-action sniper: olive stock, long barrel, big scope.
func _build_sniper() -> Node3D:
	var p: Array = [
		["cyl", Vector3(0.022, 0.3, 0), Vector3(0, 0.055, 0.06), "metal"],             # receiver
		["box", Vector3(0.06, 0.07, 0.48), Vector3(0, 0.02, 0.28), "olive"],           # fore stock
		["cyl", Vector3(0.015, 0.54, 0.012), Vector3(0, 0.06, 0.78), "metal"],         # barrel (tapered)
		["box", Vector3(0.035, 0.035, 0.07), Vector3(0, 0.06, 1.06), "metal"],         # muzzle brake
		["box", Vector3(0.042, 0.11, 0.055), Vector3(0, -0.035, 0.0), "olive", Vector3(-0.35, 0, 0)],  # grip
		["box", Vector3(0.055, 0.1, 0.3), Vector3(0, 0.02, -0.24), "olive"],           # butt stock
		["box", Vector3(0.03, 0.035, 0.12), Vector3(0, 0.09, -0.2), "olive"],          # cheek rest
		["box", Vector3(0.056, 0.11, 0.02), Vector3(0, 0.015, -0.395), "poly"],        # butt pad
		["cyl", Vector3(0.019, 0.3, 0), Vector3(0, 0.135, 0.08), "metal"],             # scope tube
		["cyl", Vector3(0.032, 0.07, 0.019), Vector3(0, 0.135, 0.255), "metal"],       # objective bell
		["cyl", Vector3(0.025, 0.05, 0.019), Vector3(0, 0.135, -0.09), "metal"],       # eyepiece
		["cyl", Vector3(0.029, 0.004, 0), Vector3(0, 0.135, 0.292), "glass"],          # front lens
		["cyl", Vector3(0.012, 0.03, 0), Vector3(0, 0.165, 0.08), "metal", Vector3(-PI / 2, 0, 0)],  # turret
		["box", Vector3(0.03, 0.04, 0.03), Vector3(0, 0.1, 0.0), "metal"],             # rear ring
		["box", Vector3(0.03, 0.04, 0.03), Vector3(0, 0.1, 0.16), "metal"],            # front ring
		["box", Vector3(0.012, 0.012, 0.045), Vector3(0.04, 0.06, 0.0), "metal", Vector3(0, 0.6, 0)], # bolt handle
		["box", Vector3(0.038, 0.06, 0.06), Vector3(0, -0.02, 0.14), "metal"],         # magazine
		["box", Vector3(0.008, 0.01, 0.06), Vector3(0, -0.02, 0.06), "metal"],         # trigger guard
	]
	return _gun("sniper", p, Vector3(0, 0.06, 1.1))
