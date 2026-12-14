extends SceneTree
## Screenshots of the map from a few fixed spots (props and layout). Needs a display.

var main: Node
var frames := 0
var cam: Camera3D
const VIEWS := [
	[Vector3(9, 3.5, 8), Vector3(15, 1, 3)],          # container
	[Vector3(12, 3, 9), Vector3(17.4, 1, 13.4)],      # tank in the corner
	[Vector3(0, 9, -17), Vector3(0, 0, 0)],           # overview from the blue spawn
]


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	frames += 1
	if frames == 5:
		for s in main.match_node.soldiers:
			s.set_physics_process(false)
		cam = Camera3D.new()
		cam.fov = 70
		main.add_child(cam)
		cam.make_current()
	var i := (frames - 10) / 10
	if frames >= 10 and i < VIEWS.size():
		cam.look_at_from_position(VIEWS[i][0], VIEWS[i][1])
		if (frames - 10) % 10 == 8:
			root.get_texture().get_image().save_png("user://prop_%d.png" % i)
	if frames >= 10 + VIEWS.size() * 10:
		print("saved")
		return true
	return false
