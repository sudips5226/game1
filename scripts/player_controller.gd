class_name PlayerController
extends Node
## Drives the player's soldier from touch (iPhone) or keyboard and mouse (computer),
## and owns the over-the-shoulder camera.
##
## Touch layout (landscape):
##   left side   - floating stick: put your thumb down anywhere and drag to move
##   right side  - drag anywhere to look around
##   FIRE button - hold to shoot; you can drag on it to aim at the same time
##   R button    - reload
##   AUTO button - auto-fire on/off: shoots by itself when the crosshair is on an enemy
##   gyro        - tilt / turn the phone to aim (on by default, adjustable in settings)
##
## Keyboard: WASD to move, mouse to look (click to grab the mouse, Esc to release),
## left click to shoot, R to reload, T to toggle auto-fire.

signal hit_confirmed(killed: bool, headshot: bool)
signal hurt(amount: float, from_dir: Vector3)

const TOUCH_LOOK_SENS := 0.16      # degrees per pixel
const MOUSE_LOOK_SENS := 0.12
const PITCH_LIMIT := deg_to_rad(65.0)
const STICK_RADIUS := 80.0
const ASSIST_ANGLE := deg_to_rad(7.0)
const ASSIST_SPEED := deg_to_rad(22.0)   # how fast aim assist pulls, per second
const AUTO_FIRE_ANGLE := deg_to_rad(1.6)
const GYRO_DEADZONE := 0.015             # rad/s, ignores sensor drift when the phone is still

var soldier: Soldier
var match_node: Match
var camera: Camera3D
var pivot: Node3D
var spring: SpringArm3D

var auto_fire := true
var touch_mode := true
var touches := {}                 # index -> {role, origin, pos}
var _move_vec := Vector2.ZERO
var _fire_button_held := false
var _mouse_fire := false
var _input_active_time := 0.0
var aim_point := Vector3.ZERO
var crosshair_on_enemy := false


func setup(p_soldier: Soldier, p_match: Match) -> void:
	soldier = p_soldier
	match_node = p_match
	soldier.is_player = true
	soldier.move_speed = 5.2
	touch_mode = DisplayServer.is_touchscreen_available()
	GameSettings.load_settings()
	auto_fire = GameSettings.auto_fire and touch_mode

	pivot = Node3D.new()
	pivot.position = Vector3(0, Soldier.EYE_HEIGHT, 0)
	soldier.add_child(pivot)
	spring = SpringArm3D.new()
	spring.position = Vector3(0.75, 0.25, 0)
	spring.spring_length = 3.1
	spring.collision_mask = 1
	var sphere := SphereShape3D.new()
	sphere.radius = 0.2
	spring.shape = sphere
	spring.add_excluded_object(soldier.get_rid())
	pivot.add_child(spring)
	camera = Camera3D.new()
	camera.fov = 72.0
	camera.near = 0.05
	camera.far = 150.0
	spring.add_child(camera)
	camera.make_current()

	soldier.hit_landed.connect(_on_hit_landed)
	soldier.damaged.connect(_on_damaged)


# --- input ------------------------------------------------------------------

func layout() -> Dictionary:
	var size := get_viewport().get_visible_rect().size
	return {
		"size": size,
		"fire": Vector2(size.x - 170, size.y - 190),
		"fire_r": 74.0,
		"reload": Vector2(size.x - 330, size.y - 95),
		"reload_r": 46.0,
		"auto": Vector2(size.x - 330, size.y - 250),
		"auto_r": 40.0,
		"move_zone_x": size.x * 0.42,
	}


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		touch_mode = true
		_handle_touch(event)
	elif event is InputEventScreenDrag:
		_handle_drag(event)
	elif event is InputEventMouseButton and not touch_mode:
		_handle_mouse_button(event)
	elif event is InputEventMouseMotion and not touch_mode:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			_look(event.relative * MOUSE_LOOK_SENS)
	elif event is InputEventKey and event.pressed and not event.echo:
		touch_mode = false
		match event.physical_keycode:
			KEY_R:
				soldier.start_reload()
			KEY_T:
				auto_fire = not auto_fire
			KEY_ESCAPE:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _handle_touch(e: InputEventScreenTouch) -> void:
	var l := layout()
	if e.pressed:
		var role := ""
		if e.position.distance_to(l.fire) <= l.fire_r * 1.15:
			role = "fire"
		elif e.position.distance_to(l.reload) <= l.reload_r * 1.2:
			soldier.start_reload()
			role = "button"
		elif e.position.distance_to(l.auto) <= l.auto_r * 1.2:
			auto_fire = not auto_fire
			GameSettings.auto_fire = auto_fire
			GameSettings.save_settings()
			role = "button"
		elif e.position.x < l.move_zone_x:
			role = "move"
		else:
			role = "look"
		touches[e.index] = {"role": role, "origin": e.position, "pos": e.position}
	else:
		touches.erase(e.index)
	_refresh_touch_state()


func _handle_drag(e: InputEventScreenDrag) -> void:
	if not touches.has(e.index):
		return
	var t: Dictionary = touches[e.index]
	t.pos = e.position
	if t.role == "look" or t.role == "fire":
		_look(e.relative * TOUCH_LOOK_SENS * GameSettings.look_speed)
	elif t.role == "move":
		# drag the stick's base along if the thumb goes far past the edge
		var off: Vector2 = t.pos - t.origin
		if off.length() > STICK_RADIUS * 1.4:
			t.origin = t.pos - off.normalized() * STICK_RADIUS * 1.4
	_refresh_touch_state()


func _refresh_touch_state() -> void:
	_move_vec = Vector2.ZERO
	_fire_button_held = false
	for t in touches.values():
		if t.role == "move":
			_move_vec = ((t.pos - t.origin) / STICK_RADIUS).limit_length(1.0)
		elif t.role == "fire":
			_fire_button_held = true


func _handle_mouse_button(e: InputEventMouseButton) -> void:
	if e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		_mouse_fire = e.pressed


func _look(delta_deg: Vector2) -> void:
	soldier.aim_yaw = wrapf(soldier.aim_yaw - deg_to_rad(delta_deg.x), -PI, PI)
	soldier.aim_pitch = clampf(soldier.aim_pitch - deg_to_rad(delta_deg.y), -PITCH_LIMIT, PITCH_LIMIT)
	_input_active_time = 0.25


func move_stick() -> Dictionary:
	for t in touches.values():
		if t.role == "move":
			return {"origin": t.origin, "pos": t.pos}
	return {}


# --- per frame --------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if soldier == null:
		return
	pivot.rotation.x = soldier.aim_pitch
	if not soldier.alive or match_node.is_over():
		soldier.trigger_held = false
		soldier.wish_dir = Vector3.ZERO
		return

	var move := _move_vec
	if not touch_mode:
		move = Vector2(
			float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
			float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
		).limit_length(1.0)
	# stick/keys are relative to where the player is facing
	var basis := Basis(Vector3.UP, soldier.aim_yaw)
	soldier.wish_dir = basis * Vector3(move.x, 0, move.y)

	_apply_gyro(delta)
	var firing_input := _fire_button_held or _mouse_fire
	_input_active_time = maxf(0.0, _input_active_time - delta)
	if touch_mode and (firing_input or _input_active_time > 0.0 or move.length() > 0.2):
		_aim_assist(delta)

	_update_aim_point()
	pivot.rotation.x = soldier.aim_pitch
	soldier.aim_target_override = aim_point
	soldier.trigger_held = firing_input or (auto_fire and crosshair_on_enemy)
	if soldier.ammo == 0 and not soldier.reloading:
		soldier.start_reload()


## Turning the phone turns the view, like PUBG Mobile's gyroscope option.
## Works however the phone is tilted: turning around the real-world vertical axis turns you
## left/right, and tilting around the screen's horizontal axis looks up/down.
func _apply_gyro(delta: float) -> void:
	if not touch_mode or not GameSettings.gyro_enabled:
		return
	var turn := gyro_turn_rates(Input.get_gyroscope(), Input.get_gravity())
	if turn == Vector2.ZERO:
		return
	var flip := -1.0 if GameSettings.gyro_inverted else 1.0
	var speed := GameSettings.gyro_speed * flip
	soldier.aim_yaw = wrapf(soldier.aim_yaw + turn.x * speed * delta, -PI, PI)
	soldier.aim_pitch = clampf(soldier.aim_pitch + turn.y * speed * delta, -PITCH_LIMIT, PITCH_LIMIT)
	if turn.length() > 0.15:
		_input_active_time = 0.25


## Converts the phone's rotation rate into (yaw rate, pitch rate) in rad/s.
## Positive yaw = turn left, positive pitch = look up (same as Soldier.aim_yaw / aim_pitch).
## rate and gravity are in the screen's frame: x right, y up, z out of the screen.
static func gyro_turn_rates(rate: Vector3, gravity: Vector3) -> Vector2:
	if rate.length() < GYRO_DEADZONE:
		return Vector2.ZERO
	var up := Vector3.UP
	if gravity.length() > 1.0:
		up = gravity.normalized()
		if up.y < 0.0:
			up = -up  # the top edge of the screen is always the higher one when playing
	var pitch_axis := up.cross(Vector3.BACK)
	if pitch_axis.length() < 0.1:
		pitch_axis = Vector3.RIGHT  # phone lying flat
	pitch_axis = pitch_axis.normalized()
	return Vector2(rate.dot(up), rate.dot(pitch_axis))


## Ray from the camera through the crosshair: where the bullets should go.
func _update_aim_point() -> void:
	var from := camera.global_position
	var dir := -camera.global_basis.z
	# start the ray level with the soldier so nothing behind them gets in the way
	var skip := maxf(0.0, (soldier.eye_position() - from).dot(dir))
	var start := from + dir * skip
	var query := PhysicsRayQueryParameters3D.create(start, from + dir * Soldier.RANGE, 1 | 2, [soldier.get_rid()])
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(query)
	crosshair_on_enemy = false
	if hit.is_empty():
		aim_point = from + dir * Soldier.RANGE
		return
	aim_point = hit.position
	var c = hit.collider
	if c is Soldier and c.alive and c.team != soldier.team and not c.is_protected():
		crosshair_on_enemy = true
	elif _best_assist_target(AUTO_FIRE_ANGLE) != null:
		crosshair_on_enemy = true


func _best_assist_target(max_angle: float) -> Soldier:
	var cam_pos := camera.global_position
	var dir := -camera.global_basis.z
	var best: Soldier = null
	var best_angle := max_angle
	for s in match_node.soldiers:
		if not s.alive or s.team == soldier.team or s.is_protected():
			continue
		var to := s.chest_position() - cam_pos
		if to.length() > 45.0:
			continue
		var a := dir.angle_to(to)
		if a < best_angle and Los.clear(soldier, soldier.eye_position(), s.chest_position(), s):
			best_angle = a
			best = s
	return best


func _aim_assist(delta: float) -> void:
	var target := _best_assist_target(ASSIST_ANGLE)
	if target == null:
		return
	var to := target.chest_position() - camera.global_position
	var want_yaw := atan2(-to.x, -to.z)
	var want_pitch := atan2(to.y, Vector2(to.x, to.z).length())
	var strength := ASSIST_SPEED * delta
	var dy := wrapf(want_yaw - soldier.aim_yaw, -PI, PI)
	soldier.aim_yaw = wrapf(soldier.aim_yaw + clampf(dy, -strength, strength), -PI, PI)
	soldier.aim_pitch += clampf(want_pitch - soldier.aim_pitch, -strength, strength)


# --- feedback ---------------------------------------------------------------

func _on_hit_landed(_victim: Soldier, killed: bool, headshot: bool) -> void:
	hit_confirmed.emit(killed, headshot)
	Input.vibrate_handheld(70 if killed else 15)


func _on_damaged(amount: float, attacker: Soldier) -> void:
	var from_dir := Vector3.ZERO
	if attacker:
		from_dir = (attacker.global_position - soldier.global_position).normalized()
	hurt.emit(amount, from_dir)
	Input.vibrate_handheld(35)
