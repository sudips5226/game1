class_name BodyRetarget
extends SkeletonModifier3D
## Plays the soldier's animations on the realistic body.
## The game's moves (running, crouching, aiming, holding the gun, dying) are made on the SWAT
## skeleton (animations from the Quaternius pack plus SwatPose). This modifier runs right after
## SwatPose on that skeleton and copies its final pose onto the Rocketbox soldier's skeleton,
## bone by bone. The two skeletons have different bone names, proportions and rest poses (the SWAT
## one stands with arms down, the Rocketbox one with arms out), so at the start the Rocketbox rest
## pose is first bent to match the SWAT one; after that each bone copies how far the SWAT bone has
## turned from its own rest.

## [SWAT bone, Rocketbox bone, SWAT child, Rocketbox child] (children give each bone's direction)
const MAP := [
	["Hips", "Bip01 Pelvis", "Abdomen", "Bip01 Spine"],
	["Abdomen", "Bip01 Spine", "Torso", "Bip01 Spine1"],
	["Torso", "Bip01 Spine1", "Chest", "Bip01 Spine2"],
	["Chest", "Bip01 Spine2", "Neck", "Bip01 Neck"],
	["Neck", "Bip01 Neck", "Head", "Bip01 Head"],
	["Head", "Bip01 Head", "", ""],
	["Shoulder.L", "Bip01 L Clavicle", "UpperArm.L", "Bip01 L UpperArm"],
	["UpperArm.L", "Bip01 L UpperArm", "LowerArm.L", "Bip01 L Forearm"],
	["LowerArm.L", "Bip01 L Forearm", "Wrist.L", "Bip01 L Hand"],
	["Wrist.L", "Bip01 L Hand", "Middle1.L", "Bip01 L Finger2"],
	["Shoulder.R", "Bip01 R Clavicle", "UpperArm.R", "Bip01 R UpperArm"],
	["UpperArm.R", "Bip01 R UpperArm", "LowerArm.R", "Bip01 R Forearm"],
	["LowerArm.R", "Bip01 R Forearm", "Wrist.R", "Bip01 R Hand"],
	["Wrist.R", "Bip01 R Hand", "Middle1.R", "Bip01 R Finger2"],
	["UpperLeg.L", "Bip01 L Thigh", "LowerLeg.L", "Bip01 L Calf"],
	["LowerLeg.L", "Bip01 L Calf", "Foot.L", "Bip01 L Foot"],
	["Foot.L", "Bip01 L Foot", "", ""],
	["UpperLeg.R", "Bip01 R Thigh", "LowerLeg.R", "Bip01 R Calf"],
	["LowerLeg.R", "Bip01 R Calf", "Foot.R", "Bip01 R Foot"],
	["Foot.R", "Bip01 R Foot", "", ""],
]
const ROOT := "Bip01"
const HIPS_SRC := "Hips"

## Fingers curl this much (radians per joint) so the hands grip instead of lying flat.
const FINGER_CURL := 0.75
const THUMB_CURL := 0.35

var target: Skeleton3D
var _src_of := {}            # target bone -> source bone
var _src_rest_inv := {}      # source bone -> inverse of its global rest rotation
var _adj := {}               # target bone -> its rest global rotation, bent to the SWAT rest pose
var _rest_local: Array[Transform3D] = []
var _parents: PackedInt32Array = []
var _hip_scale := 1.0
var _root := -1
var _curl := {}              # target finger bone -> local rotation to add


func setup(src: Skeleton3D, p_target: Skeleton3D) -> void:
	target = p_target
	var n := target.get_bone_count()
	_rest_local.resize(n)
	_parents.resize(n)
	for i in n:
		_rest_local[i] = target.get_bone_rest(i)
		_parents[i] = target.get_bone_parent(i)
	_root = target.find_bone(ROOT)
	var child_of := {}
	for m in MAP:
		var s := src.find_bone(m[0])
		var t := target.find_bone(m[1])
		if s < 0 or t < 0:
			continue
		_src_of[t] = s
		_src_rest_inv[s] = src.get_bone_global_rest(s).basis.orthonormalized().inverse()
		if m[2] != "":
			child_of[t] = [src.find_bone(m[2]), target.find_bone(m[3])]
	# the target rest pose, each mapped bone turned to point the way the SWAT bone points at rest
	var globals: Array[Transform3D] = []
	globals.resize(n)
	for i in n:
		var g := _rest_local[i] if _parents[i] < 0 else globals[_parents[i]] * _rest_local[i]
		if child_of.has(i):
			var sc: int = child_of[i][0]
			var tc: int = child_of[i][1]
			var s: int = _src_of[i]
			var want := src.get_bone_global_rest(sc).origin - src.get_bone_global_rest(s).origin
			var have := g.basis * _rest_local[tc].origin
			if want.length() > 0.001 and have.length() > 0.001:
				g.basis = Basis(Quaternion(have.normalized(), want.normalized())) * g.basis
		globals[i] = g
		if _src_of.has(i):
			_adj[i] = g.basis.orthonormalized()
	var src_hips := src.get_bone_global_rest(src.find_bone(HIPS_SRC)).origin.y
	_hip_scale = target.get_bone_global_rest(target.find_bone("Bip01 Pelvis")).origin.y / maxf(src_hips, 0.01)
	# fingers: bend each joint about the axis across the palm
	for side in ["L", "R"]:
		for f in range(1, 5):
			for j in ["", "1", "2"]:
				var b := target.find_bone("Bip01 %s Finger%d%s" % [side, f, j])
				if b >= 0:
					_curl[b] = FINGER_CURL
		for j in ["1", "2"]:
			var b := target.find_bone("Bip01 %s Finger0%s" % [side, j])
			if b >= 0:
				_curl[b] = THUMB_CURL


## The gun's butt sits this far from the realistic body's upper chest (skeleton space: +z forward,
## -x is the soldier's right). Wider and further forward than on the SWAT body: broader shoulders
## and a plate carrier.
const SHOULDER := Vector3(-0.17, 0.10, 0.09)
## How much of the animations' wide stance to keep (1 = all). The SWAT moves stand with the feet
## well apart, which looks bow-legged on a realistic body.
const STANCE := 0.6

var pose: SwatPose            # the SWAT pose modifier, for where the gun and hands go
var weapon_root: Node3D

var _bones := {}
var _fixed := {}              # bones whose final global pose is set directly (IK)


func _bone(n: String) -> int:
	if not _bones.has(n):
		_bones[n] = target.find_bone(n)
	return _bones[n]


func _process_modification() -> void:
	var src := get_skeleton()
	if src == null or target == null or not target.is_visible_in_tree():
		return
	var n := target.get_bone_count()
	# 1. copy the SWAT pose: each bone's global pose, and its pose relative to its parent
	var globals: Array[Transform3D] = []
	var locals: Array[Transform3D] = []
	globals.resize(n)
	locals.resize(n)
	for i in n:
		var parent_g := Transform3D() if _parents[i] < 0 else globals[_parents[i]]
		var g := parent_g * _rest_local[i]
		if i == _root:
			var hips := src.get_bone_global_pose(src.find_bone(HIPS_SRC)).origin
			g.origin = Vector3(hips.x, hips.y * _hip_scale, hips.z)
		elif _src_of.has(i):
			var s: int = _src_of[i]
			var turned: Basis = src.get_bone_global_pose(s).basis.orthonormalized() * _src_rest_inv[s]
			g.basis = turned * _adj[i]
		elif _curl.has(i):
			g.basis = g.basis * Basis(Vector3(0, 0, 1), -_curl[i])
		globals[i] = g
		locals[i] = parent_g.affine_inverse() * g
	_fixed.clear()

	# 2. feet a little closer together
	var pelvis := globals[_bone("Bip01 Pelvis")].origin
	for side in ["L", "R"]:
		var foot := globals[_bone("Bip01 %s Foot" % side)].origin
		foot.x = pelvis.x + (foot.x - pelvis.x) * STANCE
		_ik(globals, _bone("Bip01 %s Thigh" % side), _bone("Bip01 %s Calf" % side), _bone("Bip01 %s Foot" % side),
			foot, Vector3(0, 0, 1))

	# 3. the gun at this body's shoulder, both hands on it
	if pose and weapon_root and pose.holding:
		var chest := globals[_bone("Bip01 Spine2")].origin
		var w := weapon_root.transform
		w.origin += (chest + SHOULDER) - pose.shoulder
		weapon_root.transform = w
		_ik(globals, _bone("Bip01 R UpperArm"), _bone("Bip01 R Forearm"), _bone("Bip01 R Hand"),
			w * pose.right_hand_local, Vector3(-1, -0.7, -0.3))
		_ik(globals, _bone("Bip01 L UpperArm"), _bone("Bip01 L Forearm"), _bone("Bip01 L Hand"),
			w * pose.left_hand_local, Vector3(0.8, -1, -0.2))

	# 4. write it out: bones moved by step 2 or 3 keep their new global pose, the rest keep
	#    their pose relative to their parent (so fingers and toes follow the hands and feet)
	var final: Array[Transform3D] = []
	final.resize(n)
	for i in n:
		var parent_f := Transform3D() if _parents[i] < 0 else final[_parents[i]]
		var local := locals[i]
		if _fixed.has(i):
			final[i] = globals[i]
			local = parent_f.affine_inverse() * globals[i]
		else:
			final[i] = parent_f * local
		target.set_bone_pose_rotation(i, local.basis.get_rotation_quaternion())
		if i == _root:
			target.set_bone_pose_position(i, local.origin)


## Two-bone IK on the global poses: bends upper bone a and lower bone b so that c's origin reaches
## target, with the middle joint pointing towards pole. c keeps its global rotation.
func _ik(globals: Array[Transform3D], a: int, b: int, c: int, target_pos: Vector3, pole: Vector3) -> void:
	if a < 0 or b < 0 or c < 0:
		return
	var s := globals[a].origin
	var m := globals[b].origin
	var e := globals[c].origin
	var la := s.distance_to(m)
	var lb := m.distance_to(e)
	var to := target_pos - s
	var d := clampf(to.length(), 0.02, la + lb - 0.002)
	var dir := to.normalized()
	var x := (la * la - lb * lb + d * d) / (2.0 * d)
	var h := sqrt(maxf(la * la - x * x, 0.0))
	var side := pole - dir * dir.dot(pole)
	if side.length() < 0.001:
		side = Vector3.UP
	var mid := s + dir * x + side.normalized() * h
	var end := s + dir * d
	var r1 := Quaternion((m - s).normalized(), (mid - s).normalized())
	globals[a].basis = Basis(r1) * globals[a].basis
	var e1 := s + r1 * (e - s)
	var r2 := Quaternion((e1 - mid).normalized(), (end - mid).normalized())
	globals[b] = Transform3D(Basis(r2) * Basis(r1) * globals[b].basis, mid)
	globals[c].origin = end
	_fixed[a] = true
	_fixed[b] = true
	_fixed[c] = true
