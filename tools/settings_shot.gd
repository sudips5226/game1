extends SceneTree
## Screenshot of the in-match settings screen.
## Run with a display:  godot --rendering-method gl_compatibility --path . --script res://tools/settings_shot.gd -- --difficulty=1 --touch-ui

var main: Node
var frames := 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	frames += 1
	if frames == 60:
		main.hud._open_settings()
		if "--tuning" in OS.get_cmdline_user_args():
			main.hud._settings_page = "tuning"
	if frames == 70:
		root.get_texture().get_image().save_png("user://settings_shot.png")
		print("saved")
		return true
	return false
