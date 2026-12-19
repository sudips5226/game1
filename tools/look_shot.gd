extends SceneTree
## Saves screenshots of the map from fixed camera spots, to judge the look without a phone.
## Needs a display (or Xvfb):
##   godot --path . --script res://tools/look_shot.gd -- --autoplay --seed=3 --map=warehouse --out=/tmp/shots
## Shots: a soldier's-eye view down each lane, the overview, then close-ups of two soldiers
## (with --closeups, after the match has run a while).

const VIEWS := [
	# [camera position, look-at point]
	[Vector3(-1.5, 1.7, -13.0), Vector3(2.0, 1.2, 0.0)],
	[Vector3(10.5, 1.6, -13.5), Vector3(6.0, 1.0, 2.0)],
	[Vector3(-12.0, 1.7, -7.0), Vector3(-6.0, 1.4, 6.0)],
	[Vector3(4.0, 2.2, 6.0), Vector3(-4.0, 0.8, -4.0)],
]
const WARMUP := 2.5
const CLOSEUPS := 2

var main: Node
var cam: Camera3D
var out_dir := "user://"
var taken := 0
var settle := 0
var _model_soldier: Soldier
var _model_yaw := 0.0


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
	if taken > VIEWS.size() + CLOSEUPS:
		return true
	if settle == 0:
		if taken < VIEWS.size():
			cam.look_at_from_position(VIEWS[taken][0], VIEWS[taken][1])
		elif taken == VIEWS.size():
			var view: Array = main.arena.info.overview
			cam.look_at_from_position(view[0], view[1])
		else:
			# stand a soldier from each team in front of a rack, let it settle, then freeze and look
			main.process_mode = Node.PROCESS_MODE_INHERIT
			var team := taken - VIEWS.size() - 1
			for s in main.match_node.soldiers:
				if s.alive and s.team == team:
					_model_soldier = s
					break
			var s: Soldier = _model_soldier
			if main.match_node.brains.has(s):
				main.match_node.brains[s].process_mode = Node.PROCESS_MODE_DISABLED
			s.global_position = Vector3(-6.0, 0.05, 6.5)
			s.velocity = Vector3.ZERO
			s.wish_dir = Vector3.ZERO
			s.trigger_held = false
			_model_yaw = deg_to_rad(-135.0 if team == 0 else -45.0)   # gun pointing past the camera
			s.aim_pitch = 0.0
			s.protected_until = GameClock.now + 30.0
			s.switch_weapon(team)   # one with each team's second gun too
			cam.fov = 40.0
			cam.look_at_from_position(Vector3(-3.4, 1.35, 6.3), Vector3(-6.0, 1.0, 6.5))
		cam.make_current()
	if _model_soldier and taken > VIEWS.size():
		_model_soldier.aim_yaw = _model_yaw      # hold the pose facing the camera
		_model_soldier.aim_pitch = 0.0
		_model_soldier.global_position.x = -6.0
		_model_soldier.global_position.z = 6.5
		for other in main.match_node.soldiers:
			if other != _model_soldier and other.global_position.distance_to(Vector3(-6, 0, 6.5)) < 4.0:
				other.global_position = Vector3(0, -50, 0)   # out of the picture
	settle += 1
	if settle < (40 if taken > VIEWS.size() else 8):     # let a few frames render (shadows, probes, a pose)
		return false
	if taken > VIEWS.size():
		main.process_mode = Node.PROCESS_MODE_DISABLED   # freeze, then take the picture
		for other in main.match_node.soldiers:
			other._tracer.visible = false
			other._flash.visible = false
		if settle < 43:
			return false
	var img := root.get_texture().get_image()
	var path := out_dir.path_join("view_%d.png" % taken)
	img.save_png(path)
	print("saved ", ProjectSettings.globalize_path(path))
	taken += 1
	settle = 0
	return taken > VIEWS.size() + CLOSEUPS
