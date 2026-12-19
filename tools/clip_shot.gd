extends SceneTree
## Contact sheet of single Mixamo clips on the soldier, as they come (no gun). Needs a display.
##   godot --path . --script res://tools/clip_shot.gd -- --out=/tmp/clips "--clips=Prone Idle,reloading"

var out_dir := "/tmp/clips"
var clips: PackedStringArray = []
var model: SwatModel
var cam: Camera3D
var ap: AnimationPlayer
var ci := 0
var shot := 0
var phase := 0
var images := []
const FRAMES := 8


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out_dir = arg.get_slice("=", 1)
		if arg.begins_with("--clips="):
			clips = arg.get_slice("=", 1).split(",")
	DirAccess.make_dir_recursive_absolute(out_dir)
	BodyRetarget.raw = true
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
	world.add_child(sun)
	var floor := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(20, 20)
	floor.mesh = pm
	world.add_child(floor)
	model = SwatModel.new()
	world.add_child(model)
	model.build(Color(0.2, 0.4, 1.0))
	model.tree.active = false
	ap = model.skeleton.get_parent().find_children("*", "AnimationPlayer", true, false)[0]
	var lib := AnimationLibrary.new()
	for c in clips:
		var sc: PackedScene = load("res://assets/anims/" + c + ".fbx")
		var n := sc.instantiate()
		var p: AnimationPlayer = n.find_children("*", "AnimationPlayer", true, false)[0]
		lib.add_animation(c, p.get_animation(p.get_animation_list()[0]))
		n.free()
	ap.add_animation_library("x", lib)
	cam = Camera3D.new()
	cam.fov = 45
	world.add_child(cam)
	cam.look_at_from_position(Vector3(3.6, 1.4, -0.3), Vector3(0, 0.6, -0.3))


func _process(_delta: float) -> bool:
	if ci >= clips.size():
		return true
	var a := ap.get_animation("x/" + clips[ci])
	if phase == 0:
		ap.play("x/" + clips[ci])
		ap.seek(a.length * shot / float(FRAMES - 1) * 0.999, true)
		ap.pause()
		phase = 1
		return false
	if phase < 3:
		phase += 1
		return false
	images.append(root.get_texture().get_image())
	phase = 0
	shot += 1
	if shot >= FRAMES:
		var w := 260
		var h := 300
		var sheet := Image.create(w * FRAMES, h, false, Image.FORMAT_RGB8)
		for i in images.size():
			var im: Image = images[i]
			im.convert(Image.FORMAT_RGB8)
			var cw := int(im.get_height() * 0.87)
			var crop := im.get_region(Rect2i((im.get_width() - cw) / 2, 0, cw, im.get_height()))
			crop.resize(w, h)
			sheet.blit_rect(crop, Rect2i(0, 0, w, h), Vector2i(i * w, 0))
		sheet.save_png(out_dir + "/" + clips[ci] + ".png")
		print("saved ", clips[ci])
		images.clear()
		shot = 0
		ci += 1
	return false
