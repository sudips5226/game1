class_name SwatPose
extends SkeletonModifier3D
## Runs after the animations every frame and adjusts the SWAT skeleton:
## - crouching: lowers the hips and bends the knees so the feet stay planted
## - aiming: bends the spine to follow where the soldier looks
## - holds the gun: places the weapon at the shoulder and puts both hands on it
##   (right hand on the grip, left hand on the foregrip), with recoil, sprinting and reloading poses
## Works in skeleton space, where the model faces +z and its right side is -x.

var aim_pitch := 0.0
var crouch := 0.0
var sprint := 0.0
var reload := -1.0
var kick := 0.0
var airborne := false
var prone := 0.0
var weapon_root: Node3D
var grip_offset_left := 0.34
## Read by BodyRetarget, which moves the gun to the realistic body's shoulder and puts its hands on it.
var shoulder := Vector3.ZERO           # where the gun's butt was placed (skeleton space)
var left_hand_local := Vector3.ZERO    # where the left hand holds the gun, in the gun's own space
var right_hand_local := Vector3(0, -0.03, -0.01)
var holding := false                   # true while the gun is out and in both hands
var lower := 0.0                       # gun lowered while running out of a fight (Mixamo moves)
var lean := 0.0                        # peeking: -1 left, 1 right (Mixamo moves)
var carry := 0.0                       # 1 = the gun goes with the right hand (reloading, lying down)

var _ids := {}
var _len := {}


func _cache(sk: Skeleton3D) -> void:
	for n in ["Body", "Torso", "Chest", "Head", "UpperArm.L", "LowerArm.L", "Wrist.L", "UpperArm.R",
			"LowerArm.R", "Wrist.R", "UpperLeg.L", "LowerLeg.L", "Foot.L", "UpperLeg.R", "LowerLeg.R", "Foot.R"]:
		_ids[n] = sk.find_bone(n)
	for side in ["L", "R"]:
		_len["arm_a." + side] = _rest_dist(sk, "UpperArm." + side, "LowerArm." + side)
		_len["arm_b." + side] = _rest_dist(sk, "LowerArm." + side, "Wrist." + side)
		_len["leg_a." + side] = _rest_dist(sk, "UpperLeg." + side, "LowerLeg." + side)
		_len["leg_b." + side] = _rest_dist(sk, "LowerLeg." + side, "Foot." + side)


func _rest_dist(sk: Skeleton3D, a: String, b: String) -> float:
	return sk.get_bone_global_rest(_ids[a]).origin.distance_to(sk.get_bone_global_rest(_ids[b]).origin)


func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	if _ids.is_empty():
		_cache(sk)

	# 1. crouch: drop the hips, legs bend to keep the feet where the animation put them
	if crouch > 0.001:
		var body := sk.get_bone_global_pose(_ids["Body"])
		body.origin.y -= 0.36 * crouch
		body.origin.z -= 0.06 * crouch
		sk.set_bone_global_pose(_ids["Body"], body)
	for side in ["L", "R"]:
		var foot: Vector3 = sk.get_bone_global_pose(_ids["Foot." + side]).origin
		if crouch > 0.001:
			foot.z -= 0.08 * crouch * (1.0 if side == "L" else -0.5)   # one foot forward, one back
		_two_bone(sk, _ids["UpperLeg." + side], _ids["LowerLeg." + side], foot,
			_len["leg_a." + side], _len["leg_b." + side], Vector3(0, 0, 1))

	# 2. spine follows the aim (and leans forward when crouched)
	var lean_fwd := 0.28 * crouch
	_rotate_bone(sk, _ids["Torso"], -aim_pitch * 0.45 + lean_fwd * 0.6)
	_rotate_bone(sk, _ids["Chest"], -aim_pitch * 0.45 + lean_fwd * 0.4)
	_rotate_bone(sk, _ids["Head"], -aim_pitch * 0.1 - lean_fwd - 1.1 * prone)

	holding = false
	if weapon_root == null or not weapon_root.visible:
		return
	holding = true

	# 3. the gun sits at the right shoulder, pointing where the soldier aims
	var chest := sk.get_bone_global_pose(_ids["Chest"])
	shoulder = chest.origin + Vector3(-0.13, 0.1, 0.02)
	var pitch := aim_pitch - sprint * 0.75 + kick * 0.12 + prone * 1.42
	var wb := Basis(Vector3.RIGHT, -pitch)
	if sprint > 0.01:
		wb = Basis(Vector3.UP, sprint * 0.6) * wb      # rifle across the body while running
	var r := 0.0
	if reload >= 0.0:
		r = sin(clampf(reload, 0.0, 1.0) * PI)
		wb = wb * Basis(Vector3.BACK, -0.5 * r) * Basis(Vector3.RIGHT, 0.35 * r)
	var origin := shoulder + wb * Vector3(0.0, -0.06, 0.2 - kick * 0.06)
	origin += Vector3(0.05, -0.08, -0.05) * sprint
	weapon_root.transform = Transform3D(wb, origin)

	# 4. both hands on the gun
	left_hand_local = Vector3(0, -0.02, grip_offset_left)
	if r > 0.0:
		# left hand goes to the magazine and back
		left_hand_local = left_hand_local.lerp(Vector3(0.05, -0.2, 0.15), r)
	var right_target := weapon_root.transform * right_hand_local
	var left_target := weapon_root.transform * left_hand_local
	_two_bone(sk, _ids["UpperArm.R"], _ids["LowerArm.R"], right_target,
		_len["arm_a.R"], _len["arm_b.R"], Vector3(-1, -0.7, -0.3))
	_two_bone(sk, _ids["UpperArm.L"], _ids["LowerArm.L"], left_target,
		_len["arm_a.L"], _len["arm_b.L"], Vector3(0.8, -1, -0.2))
	# hands follow the gun's direction
	for side in ["R", "L"]:
		var w := sk.get_bone_global_pose(_ids["Wrist." + side])
		var hand := Basis(wb.x, wb.z, -wb.y)
		sk.set_bone_global_pose(_ids["Wrist." + side], Transform3D(hand.scaled(w.basis.get_scale()), w.origin))


## Turns a bone about the model's left-right axis (positive = tips forward).
func _rotate_bone(sk: Skeleton3D, id: int, angle: float) -> void:
	if absf(angle) < 0.0001:
		return
	var p := sk.get_bone_global_pose(id)
	p.basis = Basis(Vector3.RIGHT, angle) * p.basis
	sk.set_bone_global_pose(id, p)


## Two-bone IK: bends a limb (upper bone a, lower bone b) so its end reaches target.
## pole says which way the middle joint (elbow / knee) should point.
func _two_bone(sk: Skeleton3D, a_id: int, b_id: int, target: Vector3, la: float, lb: float, pole: Vector3) -> void:
	var a := sk.get_bone_global_pose(a_id)
	var s := a.origin
	var to := target - s
	var d := clampf(to.length(), 0.02, la + lb - 0.002)
	var dir := to.normalized()
	var x := (la * la - lb * lb + d * d) / (2.0 * d)
	var h := sqrt(maxf(la * la - x * x, 0.0))
	var side := pole - dir * dir.dot(pole)
	if side.length() < 0.001:
		side = Vector3.UP
	var mid := s + dir * x + side.normalized() * h
	var new_a := Basis(Quaternion(a.basis.y.normalized(), (mid - s).normalized())) * a.basis
	sk.set_bone_global_pose(a_id, Transform3D(new_a, s))
	var b := sk.get_bone_global_pose(b_id)
	var end := s + dir * d
	var new_b := Basis(Quaternion(b.basis.y.normalized(), (end - mid).normalized())) * b.basis
	sk.set_bone_global_pose(b_id, Transform3D(new_b, mid))
