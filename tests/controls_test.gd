extends SceneTree
## Presses the touch buttons like a finger would and checks the soldier reacts:
## crouch, jump, peek, sprint, fire, a custom button layout, grenades, loadouts and effects.
## Run:  godot --headless --fixed-fps 60 --path . --script res://tests/controls_test.gd -- --difficulty=0 --touch-ui

var main: Node
var frame := 0
var failures: Array[String] = []
var steps: Array = []
var step_frame := 0
var player: Soldier
var ctrl: PlayerController
var start_pos := Vector3.ZERO
var start_ammo := 0
var yaw_before_move := 0.0
var start_pitch := 0.0
var run_before := 0.0


func _initialize() -> void:
	GameSettings.load_settings()
	GameSettings.layout.clear()
	GameSettings.gyro_enabled = false
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


## Events come from the window, so convert from game-screen coordinates like the phone would.
func to_window(p: Vector2) -> Vector2:
	return root.get_final_transform() * p


func touch(id: int, pos: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = id
	e.position = to_window(pos)
	e.pressed = pressed
	Input.parse_input_event(e)


func drag(id: int, pos: Vector2, rel: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = id
	e.position = to_window(pos)
	e.relative = root.get_final_transform().basis_xform(rel)
	Input.parse_input_event(e)


func button_pos(id: String) -> Vector2:
	return ctrl.layout().buttons[id].pos


func tap(id: String) -> void:
	touch(0, button_pos(id), true)
	touch(0, button_pos(id), false)


func check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures.append(what)


func _physics_process(_delta: float) -> bool:
	frame += 1
	if frame == 5:
		player = main.player
		ctrl = main.controller
		for s in main.match_node.soldiers:   # keep the bots out of the way (and out of aim assist)
			if s != player:
				s.set_physics_process(false)
				s.alive = false
				s.visible = false
		for b in main.match_node.brains.values():
			b.set_physics_process(false)
	if frame == 10:
		player.protected_until = 1e9
		tap("crouch")
	if frame == 40:
		check(player.crouching, "CROUCH button crouches")
		check(player.eye_height() < 1.2, "crouching lowers the eyes (%.2f)" % player.eye_height())
		tap("crouch")
	if frame == 70:
		check(not player.crouching and player.eye_height() > 1.5, "CROUCH again stands up")
		tap("jump")
	if frame == 80:
		check(player.global_position.y > 0.3, "JUMP lifts off the ground (%.2f m)" % player.global_position.y)
	if frame == 120:
		check(player.is_on_floor(), "lands again after a jump")
		tap("lean_right")
	if frame == 150:
		var local := player.global_transform.affine_inverse() * player.eye_position()
		check(player.lean > 0.9 and local.x > 0.3, "PEEK R leans right (eyes %.2f m to the side)" % local.x)
		tap("lean_left")
	if frame == 180:
		check(player.lean < -0.9, "PEEK L switches to leaning left")
		tap("lean_left")
	if frame == 210:
		check(absf(player.lean) < 0.1, "PEEK L again stands straight")
		# push the stick up past its ring
		var o := Vector2(200, 500)
		touch(1, o, true)
		drag(1, o + Vector2(0, -60), Vector2(0, -60))
		drag(1, o + Vector2(0, -115), Vector2(0, -55))
		start_pos = player.global_position
	if frame == 260:
		var speed := Vector2(player.velocity.x, player.velocity.z).length()
		check(player.sprinting and speed > 6.0, "stick pushed up sprints (%.1f m/s)" % speed)
		touch(1, Vector2(200, 385), false)
		start_ammo = player.ammo
		touch(2, button_pos("fire"), true)
	if frame == 290:
		check(player.ammo < start_ammo, "holding FIRE shoots (%d shots)" % (start_ammo - player.ammo))
		touch(2, button_pos("fire"), false)
		touch(3, button_pos("fire_left"), true)
		start_ammo = player.ammo
	if frame == 310:
		check(player.ammo < start_ammo or player.reloading, "left FIRE button shoots too")
		touch(3, button_pos("fire_left"), false)
		# custom layout: move JUMP to the middle of the screen
		var vs: Vector2 = ctrl.layout().size
		ControlsLayout.set_custom("jump", vs / 2, 1.5, vs)
		var b: Dictionary = ctrl.layout().buttons.jump
		check(b.pos.distance_to(vs / 2) < 1.0 and absf(b.r - 60.0) < 0.1, "custom layout moves and resizes a button")
		tap("jump")
	if frame == 320:
		check(player.global_position.y > 0.2, "the moved JUMP button still works")
	if frame == 330:
		# diagonal push: up and to the right, inside the ring, in an open area
		player.global_position = Vector3(0, 0.05, -7)
		yaw_before_move = player.aim_yaw
		var o := Vector2(200, 500)
		touch(4, o, true)
		drag(4, o + Vector2(28, -28), Vector2(28, -28))
		drag(4, o + Vector2(55, -55), Vector2(27, -27))
	if frame == 360:
		var local_vel := player.global_basis.inverse() * player.velocity
		var ang := rad_to_deg(atan2(local_vel.x, -local_vel.z))
		check(absf(ang - 45.0) < 8.0 and Vector2(local_vel.x, local_vel.z).length() > 3.0,
			"diagonal stick moves diagonally (%.0f degrees, %.1f m/s)" % [ang, Vector2(local_vel.x, local_vel.z).length()])
		var turn := rad_to_deg(player._visual.rotation.y)
		check(absf(turn) < 1.0, "body keeps facing the camera while moving diagonally (%.0f degrees)" % turn)
		check(absf(player.aim_yaw - yaw_before_move) < 0.001, "moving alone doesn't turn the view")
		touch(4, Vector2(255, 445), false)
	if frame == 380:
		tap("scope")
	if frame == 400:
		check(player.aiming and ctrl.camera.fov < 70.0, "SCOPE zooms in (fov %.0f)" % ctrl.camera.fov)
		start_ammo = player.ammo
		start_pitch = player.aim_pitch
		touch(5, button_pos("fire_left"), true)
	if frame == 430:
		touch(5, button_pos("fire_left"), false)
		check(player.aim_pitch > start_pitch + deg_to_rad(1.5), "recoil kicks the aim up (%.1f degrees)" % rad_to_deg(player.aim_pitch - start_pitch))
		tap("scope")
		tap("swap")
	if frame == 480:
		check(not player.aiming and player.weapon_id() == "shotgun", "SWAP switches to the shotgun")
		check(player.mag_size() == 5, "shotgun holds 5 shells")
	if frame == 500:
		# vault: stand in front of the low wall by the blue spawn, facing it, and jump
		player.global_position = Vector3(0, 0.05, -12.45)
		player.velocity = Vector3.ZERO
		player.aim_yaw = PI
		player.aim_pitch = 0.0
	if frame == 505:
		tap("jump")
	if frame == 510:
		check(player.vaulting, "JUMP at waist-high cover starts a vault")
	if frame == 545:
		var p := player.global_position
		check(not player.vaulting and p.z > -11.0 and p.y < 0.3, "vault lands on the far side (z %.2f, y %.2f)" % [p.z, p.y])
		tap("prone")
	if frame == 600:
		check(player.prone and player.eye_height() < 0.7, "PRONE lies down (eyes at %.2f m)" % player.eye_height())
		check(player.current_spread_deg() < float(player.weapon("hip")) * 0.6,
			"prone steadies the aim (%.2f degrees vs %.2f standing)" % [player.current_spread_deg(), float(player.weapon("hip"))])
		tap("prone")
		yaw_before_move = player.aim_yaw
		var e := button_pos("eye")
		touch(6, e, true)
		drag(6, e + Vector2(-120, 0), Vector2(-120, 0))
	if frame == 610:
		check(absf(player.aim_yaw - yaw_before_move) < 0.001 and absf(ctrl.free_look.x) > 0.3,
			"EYE turns only the camera (camera %.0f degrees, soldier unchanged)" % rad_to_deg(ctrl.free_look.x))
		touch(6, button_pos("eye") + Vector2(-120, 0), false)
	if frame == 650:
		check(absf(ctrl.free_look.x) < 0.05, "letting go of EYE swings the camera back")
	if frame == 660:
		# an enemy sprints nearby: a footstep marker should show up around the crosshair
		var enemy: Soldier = null
		for s2 in main.match_node.soldiers:
			if s2.team != player.team:
				enemy = s2
				break
		enemy.respawn(player.global_position + Vector3(6, 0, 0), 0.0)
		enemy.protected_until = 1e9
		enemy.set_physics_process(true)
		enemy.sprinting = true
		enemy.wish_dir = Vector3(0, 0, -1)
	if frame == 720:
		var marks: Array = main.hud._sound_marks
		check(marks.size() > 0 and marks[0][1] == "step", "nearby enemy footsteps show a sound marker (%d)" % marks.size())
		for s2 in main.match_node.soldiers:
			if s2 != player:
				s2.set_physics_process(false)
				s2.alive = false
		GameSettings.layout.clear()   # back to the default buttons before settings get saved
		# tuning page: gear > Tune > + on run speed
		var gear: Vector2 = Hud.GEAR_POS
		touch(7, gear, true)
		touch(7, gear, false)
	if frame == 722:
		var vs: Vector2 = ctrl.layout().size
		var l: Dictionary = main.hud._settings_layout(vs)
		var tune_row: Dictionary = l.rows[5]
		touch(7, tune_row.value.get_center(), true)
		touch(7, tune_row.value.get_center(), false)
	if frame == 724:
		check(main.hud._settings_page == "tuning", "Settings > Tune opens the movement & camera page")
		var l: Dictionary = main.hud._settings_layout(ctrl.layout().size)
		run_before = GameSettings.tune("run_speed")
		touch(7, l.rows[0].plus.get_center(), true)
		touch(7, l.rows[0].plus.get_center(), false)
	if frame == 726:
		check(GameSettings.tune("run_speed") > run_before, "+ raises run speed (%.2f)" % GameSettings.tune("run_speed"))
		var l: Dictionary = main.hud._settings_layout(ctrl.layout().size)
		touch(7, l.quit.get_center(), true)      # RESET
		touch(7, l.quit.get_center(), false)
	if frame == 728:
		check(absf(GameSettings.tune("run_speed") - 5.0) < 0.01, "RESET puts the defaults back")
		var l: Dictionary = main.hud._settings_layout(ctrl.layout().size)
		touch(7, l.resume.get_center(), true)    # BACK
		touch(7, l.resume.get_center(), false)
	if frame == 730:
		var l: Dictionary = main.hud._settings_layout(ctrl.layout().size)
		touch(7, l.resume.get_center(), true)    # RESUME
		touch(7, l.resume.get_center(), false)
	if frame == 734:
		check(not get_root().get_tree().paused, "RESUME closes settings and unpauses")
	if frame == 736:
		# bullets leave marks where they hit
		var holes: Array = main.effects._holes.filter(func(h): return h.visible)
		check(holes.size() > 0, "shots leave bullet holes (%d)" % holes.size())
		# grenade: hold the button, see the arc, let go to throw
		player.global_position = Vector3(0, 0.05, -7)
		player.velocity = Vector3.ZERO
		player.aim_yaw = PI
		player.aim_pitch = 0.0
		player.nade_type = "frag"
		touch(8, button_pos("grenade"), true)
	if frame == 746:
		check(player.cooking, "holding GRENADE pulls the pin")
		check(ctrl.grenade_arc.size() > 3, "holding a grenade shows its arc (%d points)" % ctrl.grenade_arc.size())
		touch(8, button_pos("grenade"), false)
	if frame == 750:
		var flying := main.get_children().filter(func(n): return n is Grenade)
		check(flying.size() == 1 and player.nades.frag == 1, "letting go throws the frag (%d in the air)" % flying.size())
	if frame == 1000:
		var flying := main.get_children().filter(func(n): return n is Grenade)
		check(flying.is_empty(), "the frag goes off after its fuse")
		# flashbang right in front of the player's eyes
		Grenade.detonate(main, "flash", player.eye_position() + player.aim_direction() * 3.0, null, true)
		check(player.is_blind() and player.blindness() > 0.5, "a flashbang in your face blinds you (%.2f)" % player.blindness())
		# smoke blocks line of sight
		var mid := player.eye_position() + player.aim_direction() * 6.0
		Grenade.detonate(main, "smoke", mid - Vector3(0, 1.0, 0), null, true)
		check(not Los.clear(null, player.eye_position(), player.eye_position() + player.aim_direction() * 12.0, null),
			"smoke blocks line of sight")
		# loadout: sniper + SMG, scope zooms 4x
		player.loadout = ["sniper", "smg"]
		player.respawn(Vector3(0, 0.05, -7), PI)
		player.protected_until = 1e9
		check(player.weapon_id() == "sniper" and player.mag_size() == 5, "loadout gives the sniper")
		tap("scope")
	if frame == 1020:
		check(player.aiming and ctrl.camera.fov < 30.0, "sniper scope zooms in a lot (fov %.0f)" % ctrl.camera.fov)
		tap("scope")
		tap("swap")
	if frame == 1060:
		check(player.weapon_id() == "smg" and player.mag_size() == 32, "SWAP switches to the SMG")
		tap("nade_type")
	if frame == 1064:
		check(player.nade_type != "frag", "TYPE changes grenade (%s)" % player.nade_type)
	if frame == 1066:
		# the menu screens for playing with friends draw without errors
		main.hud.show_menu(1)
		main.hud._open_friends()
	if frame == 1072:
		check(main.hud._menu_page == "friends" and Net.instance != null, "PLAY WITH FRIENDS opens the friends screen")
		check(Net.instance.host(), "hosting a game works")
		main.hud.open_lobby()
	if frame == 1078:
		check(main.hud._menu_page == "lobby" and Net.is_host() and Net.instance.players.size() == 1, "the lobby shows the host")
		Net.instance.set_team_mode("versus")
		check(Net.instance.team_mode == "versus", "the host can split the teams")
		Net.instance.leave()
	if frame == 1084:
		check(main.hud._menu_page == "friends" and not Net.online(), "leaving goes back to the friends screen")
		Net.instance.stop_scan()
	if frame == 1090:
		GameSettings.tuning.clear()
		GameSettings.layout.clear()
		GameSettings.save_settings()   # leave no test layout behind
		if failures.is_empty():
			print("PASS")
		quit(1 if failures else 0)
		return true
	return false
