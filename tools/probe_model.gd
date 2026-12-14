extends SceneTree
## Prints a model's skeleton, size and animations (used while setting up art).

func _initialize() -> void:
	var path: String = OS.get_cmdline_user_args()[0]
	var scene: Node = load(path).instantiate()
	root.add_child(scene)
	var skels := scene.find_children("*", "Skeleton3D", true, false)
	if skels.size() > 0:
		var skel: Skeleton3D = skels[0]
		var names := []
		for i in skel.get_bone_count():
			var parent := skel.get_bone_parent(i)
			names.append("%d:%s<%s" % [i, skel.get_bone_name(i), skel.get_bone_name(parent) if parent >= 0 else "-"])
		print("skeleton ", skel.get_path(), " bones ", skel.get_bone_count())
		print(", ".join(names))
		for bn in ["Wrist.R", "Wrist.L", "Head", "Hips", "Chest"]:
			var bi := skel.find_bone(bn)
			if bi >= 0:
				print("rest global ", bn, " ", skel.get_bone_global_rest(bi).origin)
	var aabb := AABB()
	var first := true
	for mi in scene.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = mi.global_transform * mi.get_aabb()
		aabb = b if first else aabb.merge(b)
		first = false
		var mats := []
		for i in mi.mesh.get_surface_count():
			var m: Material = mi.mesh.surface_get_material(i)
			mats.append(m.resource_name if m else "none")
		print("mesh ", mi.name, " parent ", mi.get_parent().name, " skin ", mi.skin != null, " mats ", mats)
	print("aabb ", aabb)
	var aps := scene.find_children("*", "AnimationPlayer", true, false)
	if aps.size() > 0:
		var ap: AnimationPlayer = aps[0]
		for a in ap.get_animation_list():
			print("anim %s %.2fs loop=%d" % [a, ap.get_animation(a).length, ap.get_animation(a).loop_mode])
	quit()
