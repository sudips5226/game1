extends SceneTree
## Saves screenshots of a bot-only match (for checking the look without a phone).
## Run with a display:  godot --rendering-method gl_compatibility --path . --script res://tools/screenshot.gd -- --autoplay --touch-ui --seed=3

const SHOTS := [4.0, 9.0, 15.0]
var main: Node
var taken := 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	if taken < SHOTS.size() and GameClock.now >= SHOTS[taken]:
		var img := root.get_texture().get_image()
		var path := "user://shot_%d.png" % taken
		img.save_png(path)
		print("saved ", ProjectSettings.globalize_path(path))
		taken += 1
	return taken >= SHOTS.size()
