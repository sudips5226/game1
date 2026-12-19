class_name MixamoPose
extends SwatPose
## Runs after the Mixamo rifle animations on their skeleton: bends the spine to follow the aim and
## lifts the head when lying down. Where the gun goes and how the hands hold it is worked out after
## the pose is copied onto the realistic body (BodyRetarget), from the values kept here.

var _spine := []
var _head := -1


func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	if _spine.is_empty():
		_spine = [sk.find_bone("mixamorig_Spine1"), sk.find_bone("mixamorig_Spine2")]
		_head = sk.find_bone("mixamorig_Head")
	for b in _spine:
		_rotate_bone(sk, b, -aim_pitch * 0.42)
	_rotate_bone(sk, _head, -aim_pitch * 0.12 - 1.1 * prone)
	holding = weapon_root != null and weapon_root.visible
