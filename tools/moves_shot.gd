extends SceneTree
## Contact sheets of a soldier's moves, for checking animation without a phone. Needs a display.
##   godot --path . --script res://tools/moves_shot.gd -- --out=/tmp/moves [--raw]
## For each move: 6 frames across one cycle, from the side and from three-quarters behind.

const MOVES := [
	# [name, local velocity, crouch, sprinting, aim pitch, dead, in a fight, peek, extra]
	# extra: "prone" lies down, "down"/"up" get down/up over the frames, "reload" reloads over
	# the frames, "throw" pulls the pin then throws
	["idle", Vector3.ZERO, 0.0, false, 0.0, false, false, 0.0, ""],
	["run", Vector3(0, 0, -5.0), 0.0, false, 0.0, false, false, 0.0, ""],
	["run_diagonal", Vector3(3.3, 0, -3.3), 0.0, false, 0.0, false, false, 0.0, ""],
	["run_shooting", Vector3(0, 0, -5.0), 0.0, false, 0.0, false, true, 0.0, ""],
	["sprint", Vector3(0, 0, -7.0), 0.0, true, 0.0, false, false, 0.0, ""],
	["crouch_walk", Vector3(0, 0, -2.5), 1.0, false, 0.0, false, false, 0.0, ""],
	["peek_right", Vector3.ZERO, 0.0, false, 0.0, false, true, 1.0, ""],
	["go_prone", Vector3.ZERO, 1.0, false, 0.0, false, true, 0.0, "down"],
	["prone", Vector3.ZERO, 1.0, false, 0.0, false, true, 0.0, "prone"],
	["crawl", Vector3(0, 0, -1.1), 1.0, false, 0.0, false, false, 0.0, "prone"],
	["crawl_left", Vector3(-1.0, 0, 0), 1.0, false, 0.0, false, false, 0.0, "prone"],
	["crawl_back", Vector3(0, 0, 0.8), 1.0, false, 0.0, false, false, 0.0, "prone"],
	["get_up", Vector3.ZERO, 1.0, false, 0.0, false, true, 0.0, "up"],
	["reload", Vector3.ZERO, 0.0, false, 0.0, false, true, 0.0, "reload"],
	["reload_walk", Vector3(0, 0, -1.8), 0.0, false, 0.0, false, true, 0.0, "reload"],
	["prone_reload", Vector3.ZERO, 1.0, false, 0.0, false, true, 0.0, "prone reload"],
	["throw", Vector3.ZERO, 0.0, false, 0.0, false, true, 0.0, "throw"],
	["die", Vector3.ZERO, 0.0, false, 0.0, true, false, 0.0, ""],
]
const FRAMES := 6

var out_dir := "/tmp/moves"
var model: SwatModel
var holder: Node3D
var cam: Camera3D
var move := 0
var t := 0.0
var shot := 0
var images := []
var phase := 0


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out_dir = arg.get_slice("=", 1)
		if arg == "--raw":
			BodyRetarget.raw = true
	DirAccess.make_dir_recursive_absolute(out_dir)
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.55, 0.6, 0.65)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.6, 0.6, 0.62)
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.shadow_enabled = true
	world.add_child(sun)
	var floor := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(20, 20)
	floor.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.45, 0.45, 0.43)
	floor.material_override = fm
	world.add_child(floor)
	holder = Node3D.new()
	world.add_child(holder)
	model = SwatModel.new()
	holder.add_child(model)
	model.build(Color(0.2, 0.4, 1.0))
	cam = Camera3D.new()
	cam.fov = 40
	world.add_child(cam)
	print("mixamo: ", model.mixamo)


func _process(delta: float) -> bool:
	if move >= MOVES.size():
		return true
	var m: Array = MOVES[move]
	var dt := 1.0 / 30.0
	var extra: String = m[8]
	var timed := extra in ["down", "up", "reload", "prone reload", "throw"]
	var span := 2.4 if m[5] or timed else 0.6
	var start := 1.0 if not (m[5] or timed) else 0.05
	var f := clampf((t - start) / span, 0.0, 1.0)     # how far through the frames
	var prone := 0.0
	var reload := -1.0
	match extra:
		"prone", "prone reload":
			prone = 1.0
		"down":
			prone = clampf(f * 1.2, 0.0, 1.0)
		"up":
			prone = 1.0 - clampf(f * 1.2, 0.0, 1.0)
	if extra.ends_with("reload"):
		reload = f
	model.cooking = extra == "throw" and f < 0.35
	model.combat = m[6]
	model.lean = m[7]
	model.animate(dt, m[1], true, m[2], m[3], m[4], reload, m[5], prone)
	t += dt
	if t >= start + span * shot / float(FRAMES) and phase == 0:
		phase = 1
		return false
	if phase == 1:
		var side := shot % 2 == 0
		var p := Vector3(3.2, 1.1, 0) if side else Vector3(0.6, 1.7, 3.2)
		cam.look_at_from_position(p, Vector3(0, 0.95, 0))
		phase = 2
		return false
	if phase == 2:
		images.append(root.get_texture().get_image())
		phase = 0
		shot += 1
		if shot >= FRAMES:
			_save(m[0])
			images.clear()
			shot = 0
			t = 0.0
			move += 1
			model.reset()
			model.lean = 0.0
			model.cooking = false
			model.animate(dt, Vector3.ZERO, true, 0.0, false, 0.0, -1.0, false)
	return false


func _save(name: String) -> void:
	var w := 320
	var h := 400
	var sheet := Image.create(w * FRAMES, h, false, Image.FORMAT_RGB8)
	for i in images.size():
		var im: Image = images[i]
		im.convert(Image.FORMAT_RGB8)
		var cw := int(im.get_height() * 0.8)
		var crop := im.get_region(Rect2i((im.get_width() - cw) / 2, 0, cw, im.get_height()))
		crop.resize(w, h)
		sheet.blit_rect(crop, Rect2i(0, 0, w, h), Vector2i(i * w, 0))
	sheet.save_png(out_dir + "/" + name + ".png")
	print("saved ", name)
