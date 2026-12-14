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


func build(team_color: Color) -> void:
	var body: Node3D = SCENE.instantiate()
	body.rotation.y = PI          # the model faces +z; our soldiers face -z
	add_child(body)
	skeleton = body.find_children("*", "Skeleton3D", true, false)[0]
	var player: AnimationPlayer = body.find_children("*", "AnimationPlayer", true, false)[0]
	for a in LOOPING:
		player.get_animation(a).loop_mode = Animation.LOOP_LINEAR

	# team colours on the uniform; the pistol from the pack is replaced by our own guns
	for mi in skeleton.find_children("*", "MeshInstance3D", true, false):
		if mi.name == "Pistol":
			mi.visible = false
			continue
		for i in mi.mesh.get_surface_count():
			var m: Material = mi.mesh.surface_get_material(i)
			if m and m.resource_name == "Swat":
				var tinted := StandardMaterial3D.new()
				# muted, tactical version of the team colour (still easy to tell apart)
				tinted.albedo_color = team_color.lerp(Color(0.3, 0.31, 0.3), 0.45).darkened(0.2)
				tinted.roughness = 0.9
				mi.set_surface_override_material(i, tinted)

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

	pose = SwatPose.new()
	pose.weapon_root = weapon_root
	skeleton.add_child(pose)
	set_weapon("rifle")


func _build_tree(player: AnimationPlayer) -> void:
	tree = AnimationTree.new()
	add_child(tree)
	tree.anim_player = tree.get_path_to(player)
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
	rotation.x = 0.0
	position = Vector3.ZERO
	tree.set("parameters/state/transition_request", "alive")
	weapon_root.visible = true
	pose.active = true


func kick() -> void:
	_kick = minf(_kick + float(KICK.get(_current_weapon, 0.25)), 1.0)


func animate(delta: float, local_vel: Vector3, on_floor: bool, crouch: float, sprinting: bool,
		aim_pitch: float, reload: float, dead: bool, prone := 0.0) -> void:
	if dead:
		if _death == 0.0:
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
	var amount := clampf(speed / 4.0, 0.0, 1.0)
	tree.set("parameters/loco/blend_position", dir * amount)
	# play the run cycle faster or slower to match the actual speed, so feet don't slide
	var anim_speed := 1.0 if speed < 0.3 else clampf(speed / 4.6, 0.55, 1.6)
	if crouch > 0.5:
		anim_speed *= 0.8
	tree.set("parameters/speed/scale", anim_speed)

	_kick = move_toward(_kick, 0.0, delta * 5.0)
	pose.aim_pitch = 0.0 if sprinting else aim_pitch
	pose.crouch = crouch * (1.0 - prone)
	pose.sprint = move_toward(pose.sprint, 1.0 if sprinting else 0.0, delta * 6.0)
	pose.reload = reload
	pose.kick = _kick
	pose.airborne = not on_floor

	# prone: lie on the belly over the feet position, head up
	rotation.x = -1.42 * prone
	position = Vector3(0, 0.18 * prone, 0.9 * prone)
	pose.prone = prone


# --- weapon models (low-poly, built from boxes; they point along +z in skeleton space) ---

func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.6
	m.metallic = 0.3
	return m


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)


## M4-style rifle. Origin = right-hand grip.
func _build_rifle() -> Node3D:
	var g := Node3D.new()
	var black := _mat(Color(0.1, 0.1, 0.11))
	var dark := _mat(Color(0.2, 0.2, 0.21))
	var tan := _mat(Color(0.45, 0.4, 0.3))
	_box(g, Vector3(0.06, 0.08, 0.34), Vector3(0, 0.05, 0.08), black)           # receiver
	_box(g, Vector3(0.065, 0.075, 0.26), Vector3(0, 0.045, 0.36), tan)          # handguard
	_box(g, Vector3(0.025, 0.025, 0.22), Vector3(0, 0.05, 0.59), black)         # barrel
	_box(g, Vector3(0.035, 0.035, 0.05), Vector3(0, 0.05, 0.69), dark)          # muzzle brake
	_box(g, Vector3(0.04, 0.12, 0.06), Vector3(0, -0.04, 0.0), black, Vector3(-0.3, 0, 0))   # pistol grip
	_box(g, Vector3(0.045, 0.14, 0.07), Vector3(0, -0.04, 0.17), dark, Vector3(0.25, 0, 0))  # magazine
	_box(g, Vector3(0.05, 0.08, 0.2), Vector3(0, 0.03, -0.2), tan)              # stock
	_box(g, Vector3(0.04, 0.06, 0.08), Vector3(0, 0.12, 0.1), black)            # red-dot sight
	_box(g, Vector3(0.03, 0.05, 0.03), Vector3(0, -0.02, 0.38), black)          # foregrip
	var m := Node3D.new()
	m.position = Vector3(0, 0.05, 0.73)
	g.add_child(m)
	_muzzles["rifle"] = m
	return g


## Pump shotgun. Origin = right-hand grip.
func _build_shotgun() -> Node3D:
	var g := Node3D.new()
	var black := _mat(Color(0.1, 0.1, 0.11))
	var wood := _mat(Color(0.42, 0.26, 0.14))
	_box(g, Vector3(0.06, 0.08, 0.26), Vector3(0, 0.05, 0.06), black)           # receiver
	_box(g, Vector3(0.035, 0.035, 0.6), Vector3(0, 0.065, 0.48), black)         # barrel
	_box(g, Vector3(0.04, 0.03, 0.5), Vector3(0, 0.025, 0.44), black)           # tube magazine
	_box(g, Vector3(0.06, 0.06, 0.16), Vector3(0, 0.03, 0.4), wood)             # pump
	_box(g, Vector3(0.045, 0.11, 0.07), Vector3(0, -0.04, -0.02), wood, Vector3(-0.3, 0, 0))  # grip
	_box(g, Vector3(0.055, 0.09, 0.24), Vector3(0, 0.02, -0.2), wood)           # stock
	var m := Node3D.new()
	m.position = Vector3(0, 0.065, 0.8)
	g.add_child(m)
	_muzzles["shotgun"] = m
	return g


## AKM: wooden furniture and a curved magazine. Origin = right-hand grip.
func _build_akm() -> Node3D:
	var g := Node3D.new()
	var steel := _mat(Color(0.16, 0.16, 0.17))
	var wood := _mat(Color(0.48, 0.27, 0.13))
	_box(g, Vector3(0.06, 0.08, 0.36), Vector3(0, 0.05, 0.08), steel)           # receiver
	_box(g, Vector3(0.065, 0.07, 0.22), Vector3(0, 0.04, 0.36), wood)           # handguard
	_box(g, Vector3(0.04, 0.03, 0.18), Vector3(0, 0.095, 0.34), wood)           # gas tube cover
	_box(g, Vector3(0.025, 0.025, 0.24), Vector3(0, 0.05, 0.58), steel)         # barrel
	_box(g, Vector3(0.035, 0.035, 0.05), Vector3(0, 0.05, 0.7), steel)          # muzzle brake
	_box(g, Vector3(0.04, 0.12, 0.06), Vector3(0, -0.04, 0.0), wood, Vector3(-0.3, 0, 0))    # pistol grip
	_box(g, Vector3(0.045, 0.1, 0.07), Vector3(0, -0.03, 0.16), steel, Vector3(0.15, 0, 0))  # magazine (top)
	_box(g, Vector3(0.045, 0.1, 0.07), Vector3(0, -0.11, 0.2), steel, Vector3(0.55, 0, 0))   # magazine (curve)
	_box(g, Vector3(0.05, 0.09, 0.24), Vector3(0, 0.02, -0.22), wood, Vector3(0.12, 0, 0))   # stock
	_box(g, Vector3(0.02, 0.04, 0.02), Vector3(0, 0.09, 0.64), steel)           # front sight
	var m := Node3D.new()
	m.position = Vector3(0, 0.05, 0.74)
	g.add_child(m)
	_muzzles["akm"] = m
	return g


## Compact SMG. Origin = right-hand grip.
func _build_smg() -> Node3D:
	var g := Node3D.new()
	var black := _mat(Color(0.09, 0.09, 0.1))
	var gray := _mat(Color(0.28, 0.29, 0.3))
	_box(g, Vector3(0.06, 0.09, 0.3), Vector3(0, 0.05, 0.06), black)            # body
	_box(g, Vector3(0.025, 0.025, 0.08), Vector3(0, 0.06, 0.24), gray)          # barrel
	_box(g, Vector3(0.04, 0.11, 0.06), Vector3(0, -0.04, 0.0), black, Vector3(-0.25, 0, 0))  # grip
	_box(g, Vector3(0.035, 0.16, 0.05), Vector3(0, -0.07, 0.12), gray)          # long magazine
	_box(g, Vector3(0.03, 0.06, 0.04), Vector3(0, -0.02, 0.2), black)           # foregrip
	_box(g, Vector3(0.03, 0.03, 0.18), Vector3(0, 0.04, -0.17), gray)           # folding stock
	_box(g, Vector3(0.035, 0.045, 0.06), Vector3(0, 0.115, 0.06), black)        # sight
	var m := Node3D.new()
	m.position = Vector3(0, 0.06, 0.3)
	g.add_child(m)
	_muzzles["smg"] = m
	return g


## Bolt-action sniper with a scope. Origin = right-hand grip.
func _build_sniper() -> Node3D:
	var g := Node3D.new()
	var steel := _mat(Color(0.12, 0.12, 0.13))
	var olive := _mat(Color(0.3, 0.33, 0.22))
	_box(g, Vector3(0.06, 0.07, 0.3), Vector3(0, 0.05, 0.06), steel)            # receiver
	_box(g, Vector3(0.07, 0.08, 0.5), Vector3(0, 0.03, 0.3), olive)             # stock body
	_box(g, Vector3(0.028, 0.028, 0.52), Vector3(0, 0.06, 0.78), steel)         # long barrel
	_box(g, Vector3(0.04, 0.04, 0.06), Vector3(0, 0.06, 1.05), steel)           # muzzle brake
	_box(g, Vector3(0.045, 0.12, 0.06), Vector3(0, -0.04, 0.0), olive, Vector3(-0.3, 0, 0))  # grip
	_box(g, Vector3(0.06, 0.1, 0.3), Vector3(0, 0.02, -0.24), olive)            # butt stock
	_box(g, Vector3(0.05, 0.05, 0.3), Vector3(0, 0.14, 0.08), steel)            # scope tube
	_box(g, Vector3(0.065, 0.065, 0.05), Vector3(0, 0.14, 0.23), steel)         # scope lens
	_box(g, Vector3(0.012, 0.03, 0.04), Vector3(0.04, 0.07, 0.02), steel, Vector3(0, 0, 0.6))  # bolt handle
	_box(g, Vector3(0.04, 0.07, 0.06), Vector3(0, -0.02, 0.15), steel)          # magazine
	var m := Node3D.new()
	m.position = Vector3(0, 0.06, 1.09)
	g.add_child(m)
	_muzzles["sniper"] = m
	return g
