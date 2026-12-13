extends SceneTree
## Screenshots of the player prone (seen from a side camera) and scoped in. Needs a display.

var main: Node
var frames := 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	frames += 1
	if frames == 20:
		for s in main.match_node.soldiers:
			if s != main.player:
				s.set_physics_process(false)
				s.global_position = Vector3(0, -50, 0)
		main.player.global_position = Vector3(-4, 0.05, -12.5)
		main.player.aim_yaw = PI
		main.player.prone = true
	if frames == 80:
		var cam := Camera3D.new()
		main.add_child(cam)
		main.player.global_position = Vector3(0, 0.05, -7)
	if frames == 81:
		var cams := main.find_children("*", "Camera3D", true, false)
		var cam: Camera3D = cams[cams.size() - 1]
		cam.look_at_from_position(main.player.global_position + Vector3(2.6, 1.3, 1.6), main.player.global_position + Vector3(0, 0.3, 0.6))
		cam.make_current()
	if frames == 86:
		root.get_texture().get_image().save_png("user://pose_prone.png")
	if frames == 90:
		main.player.prone = false
		main.controller.camera.make_current()
		main.player.aiming = true
	if frames == 130:
		root.get_texture().get_image().save_png("user://pose_scope.png")
		print("saved")
		return true
	return false
