class_name MixamoPose
extends SwatPose
## Runs after the Mixamo rifle animations on their skeleton: bends the spine to follow the aim and
## lifts the head when lying down. Where the gun goes and how the hands hold it is worked out after
## the pose is copied onto the realistic body (BodyRetarget), from the values kept here.

## How far the upper body bends sideways when peeking (radians, over the three spine joints).
const LEAN := 0.6

var _spine := []
var _head := -1


func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	if _spine.is_empty():
		_spine = [sk.find_bone("mixamorig_Spine"), sk.find_bone("mixamorig_Spine1"), sk.find_bone("mixamorig_Spine2")]
		_head = sk.find_bone("mixamorig_Head")
	# peeking: the upper body bends sideways at the waist, the legs stay put, the head stays
	# a little more upright than the chest
	if absf(lean) > 0.001:
		for b in _spine:
			_roll_bone(sk, b, lean * LEAN / 3.0)
		_roll_bone(sk, _head, -lean * LEAN * 0.3)
	for b in [_spine[1], _spine[2]]:
		_rotate_bone(sk, b, -aim_pitch * 0.42)
	_rotate_bone(sk, _head, -aim_pitch * 0.12 - 1.1 * prone)
	holding = weapon_root != null and weapon_root.visible


## Tilts a bone sideways (about the forward axis; positive = towards the soldier's right).
func _roll_bone(sk: Skeleton3D, id: int, angle: float) -> void:
	var p := sk.get_bone_global_pose(id)
	p.basis = Basis(Vector3.BACK, angle) * p.basis
	sk.set_bone_global_pose(id, p)
