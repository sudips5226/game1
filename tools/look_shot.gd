extends SceneTree
## Saves screenshots of the map from fixed camera spots, to judge the look without a phone.
## Needs a display (or Xvfb):
##   godot --path . --script res://tools/look_shot.gd -- --autoplay --seed=3 --map=warehouse --out=/tmp/shots
## Shots: a soldier's-eye view down each lane, plus the overview.

const VIEWS := [
	# [camera position, look-at point]
	[Vector3(-1.5, 1.7, -13.0), Vector3(2.0, 1.2, 0.0)],
	[Vector3(10.5, 1.6, -13.5), Vector3(6.0, 1.0, 2.0)],
	[Vector3(-12.0, 1.7, -7.0), Vector3(-6.0, 1.4, 6.0)],
	[Vector3(4.0, 2.2, 6.0), Vector3(-4.0, 0.8, -4.0)],
]
const WARMUP := 2.5

var main: Node
var cam: Camera3D
var out_dir := "user://"
var taken := 0
var settle := 0


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out_dir = arg.get_slice("=", 1)
	DirAccess.make_dir_recursive_absolute(out_dir)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	if Time.get_ticks_msec() > 120000:
		push_error("look_shot: gave up waiting")
		return true
	if GameClock.now < WARMUP:
		return false
	if cam == null:
		cam = Camera3D.new()
		cam.fov = 70.0
		root.add_child(cam)
		for c in main.get_children():
			if c is CanvasLayer:
				c.visible = false
	if taken > VIEWS.size():
		return true
	if settle == 0:
		if taken < VIEWS.size():
			cam.look_at_from_position(VIEWS[taken][0], VIEWS[taken][1])
		else:
			var view: Array = main.arena.info.overview
			cam.look_at_from_position(view[0], view[1])
		cam.make_current()
	settle += 1
	if settle < 8:     # let a few frames render (shadows, probes)
		return false
	var img := root.get_texture().get_image()
	var path := out_dir.path_join("view_%d.png" % taken)
	img.save_png(path)
	print("saved ", ProjectSettings.globalize_path(path))
	taken += 1
	settle = 0
	return taken > VIEWS.size()
