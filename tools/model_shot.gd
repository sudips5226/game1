extends SceneTree
## Close-up screenshots of the soldier model in different poses (standing, running, crouching,
## sprinting, reloading, prone). Needs a display. Saves user://model_<pose>.png

var main: Node
var frames := 0
var cam: Camera3D
var p: Soldier
var steps := [
	["stand", func(): pass, Vector3(2.2, 1.6, -2.4)],
	["run", func(): p.wish_dir = Vector3(0, 0, -1), Vector3(2.6, 1.4, 0.6)],
	["strafe", func(): p.wish_dir = Vector3(1, 0, 0), Vector3(2.2, 1.5, -2.6)],
	["crouch", func(): p.wish_dir = Vector3.ZERO; p.crouching = true, Vector3(2.4, 1.3, -1.8)],
	["sprint", func(): p.crouching = false; p.sprinting = true; p.wish_dir = Vector3(0, 0, -1), Vector3(2.8, 1.4, 0.0)],
	["reload", func(): p.sprinting = false; p.wish_dir = Vector3.ZERO; p.ammo = 3; p.start_reload(), Vector3(-2.0, 1.6, -2.2)],
	["shotgun", func(): p.switch_weapon(1), Vector3(2.2, 1.6, -2.4)],
	["back", func(): pass, Vector3(0.6, 1.8, 2.6)],
]


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _physics_process(_delta: float) -> bool:
	frames += 1
	if frames == 10:
		p = main.player
		for s in main.match_node.soldiers:
			if s != p:
				s.set_physics_process(false)
				s.global_position = Vector3(0, -50, 0)
		main.controller.set_physics_process(false)
		cam = Camera3D.new()
		cam.fov = 50
		main.add_child(cam)
		cam.make_current()
	var i := (frames - 20) / 40
	var k := (frames - 20) % 40
	if frames >= 20 and i < steps.size():
		if k == 0:
			p.global_position = Vector3(0, 0.05, -6)
			p.velocity = Vector3.ZERO
			p.aim_yaw = 0.0
			p.aim_pitch = 0.0
			steps[i][1].call()
		if p.wish_dir != Vector3.ZERO:
			p.global_position.z = -6.0   # run on the spot so the camera stays on the soldier
			p.global_position.x = 0.0
		var target := p.global_position + Vector3(0, 1.0, 0)
		cam.look_at_from_position(target + steps[i][2], target)
		if k == 30:
			root.get_texture().get_image().save_png("user://model_%s.png" % steps[i][0])
	if frames >= 20 + steps.size() * 40:
		print("saved")
		return true
	return false
