extends SceneTree
## Checks the gyro maths with made-up sensor readings (no phone needed).
## Run:  godot --headless --path . --script res://tests/gyro_test.gd

var failures := 0


func check(name: String, got: Vector2, want_sign: Vector2) -> void:
	var ok := true
	for i in 2:
		var w: float = want_sign[i]
		var g: float = got[i]
		if (w > 0 and g <= 0.05) or (w < 0 and g >= -0.05) or (w == 0 and absf(g) > 0.05):
			ok = false
	print("%s %s -> yaw %.2f pitch %.2f" % ["ok  " if ok else "FAIL", name, got.x, got.y])
	if not ok:
		failures += 1


func _initialize() -> void:
	var upright := Vector3(0, -9.8, 0)                       # phone held straight up, facing you
	var tilted := Vector3(0, -6.9, -6.9)                     # tilted back 45 degrees (usual grip)
	var flipped_sign := Vector3(0, 9.8, 0)                   # if the engine reports gravity pointing up
	var turn_left := Vector3(0, 1.0, 0)                      # rotating around the screen's up axis
	var tilt_back := Vector3(1.0, 0, 0)                      # top edge towards you = look up

	var P := PlayerController
	check("upright, turn left", P.gyro_turn_rates(turn_left, upright), Vector2(1, 0))
	check("upright, turn right", P.gyro_turn_rates(-turn_left, upright), Vector2(-1, 0))
	check("upright, look up", P.gyro_turn_rates(tilt_back, upright), Vector2(0, 1))
	check("upright, look down", P.gyro_turn_rates(-tilt_back, upright), Vector2(0, -1))
	check("gravity sign flipped, turn left", P.gyro_turn_rates(turn_left, flipped_sign), Vector2(1, 0))
	# tilted 45 degrees back: turning left in the real world is a rotation around world up,
	# which in screen coordinates is (0, 0.707, 0.707)
	check("tilted, turn left", P.gyro_turn_rates(Vector3(0, 0.707, 0.707), tilted), Vector2(1, 0))
	check("tilted, look up", P.gyro_turn_rates(tilt_back, tilted), Vector2(0, 1))
	check("still phone", P.gyro_turn_rates(Vector3(0.005, 0, 0.003), upright), Vector2(0, 0))
	if failures == 0:
		print("PASS")
	quit(1 if failures else 0)
