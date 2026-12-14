class_name PlayerController
extends Node
## Drives the player's soldier from touch (iPhone) or keyboard and mouse (computer),
## and owns the over-the-shoulder camera.
##
## Touch layout (landscape):
##   left side   - floating stick: put your thumb down anywhere and drag to move
##   right side  - drag anywhere to look around
##   FIRE button - hold to shoot; you can drag on it to aim at the same time
##   move stick  - a light push walks, a full push runs
##   push the move stick up past its ring - sprint; let go while it's up there to lock sprint on
##                 (PUBG auto-sprint), touch the stick again to stop. Shooting stops a sprint.
##   JUMP / CROUCH, PEEK L / PEEK R (tap to lean out around cover, tap again to stand straight)
##   SCOPE       - tap to aim down sights (zoom, tighter shots, slower moving), tap again to stop
##   SWAP        - switch between your two guns
##   GRENADE     - hold to pull the pin and see where it will land, let go to throw
##   TYPE        - choose frag, smoke or flash
##   PRONE       - lie down (tap again, CROUCH or JUMP to get up)
##   EYE         - hold and drag to look around without turning your soldier (PUBG free look)
##   JUMP        - in front of waist-high cover, climbs over it (vault)
##   R button    - reload
##   gyro        - tilt / turn the phone to aim (on by default, adjustable in settings)
##
## Keyboard: WASD to move, mouse to look (click to grab the mouse, Esc to release),
## left click to shoot, R to reload, Space jump, C crouch,
## Q / E peek left / right, Shift sprint, right click scope, 1 / 2 or X switch weapon,
## G hold and release to throw a grenade, B to choose the grenade type.

signal hit_confirmed(killed: bool, headshot: bool)
signal hurt(amount: float, from_dir: Vector3)

const TOUCH_LOOK_SENS := 0.16      # degrees per pixel
const MOUSE_LOOK_SENS := 0.12
const PITCH_LIMIT := deg_to_rad(65.0)
const STICK_RADIUS := 80.0
const ASSIST_ANGLE := deg_to_rad(7.0)
const ASSIST_SPEED := deg_to_rad(22.0)   # how fast aim assist pulls, per second
const ON_TARGET_ANGLE := deg_to_rad(1.6)     # crosshair turns red this close to an enemy
const GYRO_DEADZONE := 0.015             # rad/s, ignores sensor drift when the phone is still
const SPRINT_PUSH := 1.25                # push the stick this far up (x its radius) to sprint
const STICK_DEADZONE := 0.12
const WALK_PUSH := 0.55                  # pushes lighter than this walk
const WALK_SPEED := 0.4                  # walking pace as a fraction of running
const CAM_RADIUS := 0.2                  # how much room the camera keeps from walls
const CAM_HIDE_BODY := 0.6               # camera pushed closer than this to the head: hide own body

var soldier: Soldier
var match_node: Match
var camera: Camera3D
var pivot: Node3D
var spring: SpringArm3D

var touch_mode := true
var touches := {}                 # index -> {role, origin, pos}
var _move_vec := Vector2.ZERO
var _fire_button_held := false
var _sprint_stick := false
var sprint_locked := false
var free_look := Vector2.ZERO     # camera-only yaw / pitch offset while the EYE button is held
var free_looking := false
var _mouse_fire := false
var _input_active_time := 0.0
var aim_point := Vector3.ZERO
var crosshair_on_enemy := false
## Where a grenade would fly if thrown now (only while holding one).
var grenade_arc := PackedVector3Array()
var _trauma := 0.0                # camera shake, 0..1
var _shake_t := 0.0
var _last_blind := -100.0


func setup(p_soldier: Soldier, p_match: Match) -> void:
	soldier = p_soldier
	match_node = p_match
	soldier.is_player = true
	soldier.move_speed = GameSettings.tune("run_speed")
	touch_mode = DisplayServer.is_touchscreen_available()
	GameSettings.load_settings()

	pivot = Node3D.new()
	pivot.position = Vector3(0, Soldier.EYE_HEIGHT, 0)
	soldier.add_child(pivot)
	# The arm starts inside the soldier's head (always clear of walls) and reaches out to the
	# over-the-shoulder spot, so a wall at your side or behind you pulls the camera in instead
	# of letting it end up inside or behind the wall.
	spring = SpringArm3D.new()
	spring.spring_length = 3.0
	spring.collision_mask = 1
	spring.margin = 0.05
	var sphere := SphereShape3D.new()
	sphere.radius = CAM_RADIUS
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
	soldier.shot_fired.connect(_on_own_shot)
	if Effects.instance:
		Effects.instance.shockwave.connect(_on_shockwave)


# --- input ------------------------------------------------------------------

func layout() -> Dictionary:
	var size := get_viewport().get_visible_rect().size
	return {
		"size": size,
		"buttons": ControlsLayout.buttons(size),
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
			_look(event.relative * MOUSE_LOOK_SENS * _zoom_factor())
	elif event is InputEventKey and not event.pressed and event.physical_keycode == KEY_G:
		_throw_now()
	elif event is InputEventKey and event.pressed and not event.echo:
		touch_mode = false
		match event.physical_keycode:
			KEY_G:
				soldier.start_grenade()
			KEY_B:
				soldier.cycle_grenade()
			KEY_R:
				soldier.start_reload()
			KEY_SPACE:
				_press_button("jump")
			KEY_C, KEY_CTRL:
				_press_button("crouch")
			KEY_X:
				_press_button("swap")
			KEY_1:
				soldier.switch_weapon(0)
			KEY_2:
				soldier.switch_weapon(1)
			KEY_Z:
				_press_button("prone")
			KEY_Q:
				_press_button("lean_left")
			KEY_E:
				_press_button("lean_right")
			KEY_ESCAPE:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## The button (if any) under a touch. Picks the closest when buttons are near each other.
func _button_at(pos: Vector2, l: Dictionary) -> String:
	var best := ""
	var best_d := INF
	for id in l.buttons:
		var b: Dictionary = l.buttons[id]
		var d: float = pos.distance_to(b.pos)
		if d <= b.r * 1.15 and d < best_d:
			best = id
			best_d = d
	return best


## Taps on one-shot and toggle buttons.
func _press_button(id: String) -> void:
	match id:
		"reload":
			soldier.start_reload()
		"jump":
			soldier.jump()
		"crouch":
			if soldier.prone:
				soldier.prone = false
				soldier.crouching = true
			else:
				soldier.crouching = not soldier.crouching
		"prone":
			soldier.prone = not soldier.prone
			if soldier.prone:
				soldier.crouching = false
				sprint_locked = false
		"lean_left":
			soldier.lean_target = 0.0 if soldier.lean_target < 0.0 else -1.0
		"lean_right":
			soldier.lean_target = 0.0 if soldier.lean_target > 0.0 else 1.0
		"scope":
			soldier.aiming = not soldier.aiming
			if soldier.aiming:
				sprint_locked = false
		"swap":
			soldier.switch_weapon()
			soldier.aiming = false
		"nade_type":
			soldier.cycle_grenade()


func _handle_touch(e: InputEventScreenTouch) -> void:
	var l := layout()
	if e.pressed:
		var role := _button_at(e.position, l)
		if role == "":
			role = "move" if e.position.x < l.move_zone_x else "look"
			if role == "move":
				sprint_locked = false   # touching the stick again cancels auto-sprint
		elif role == "grenade":
			soldier.start_grenade()
			sprint_locked = false
		elif role != "fire" and role != "fire_left" and role != "eye":
			_press_button(role)
			role = "button"
		touches[e.index] = {"role": role, "origin": e.position, "pos": e.position}
	else:
		if touches.has(e.index) and touches[e.index].role == "move" and _sprint_stick:
			sprint_locked = true    # let go while pushed into the sprint zone: keep sprinting
		if touches.has(e.index) and touches[e.index].role == "grenade":
			_throw_now()
		touches.erase(e.index)
	_refresh_touch_state()


func _handle_drag(e: InputEventScreenDrag) -> void:
	if not touches.has(e.index):
		return
	var t: Dictionary = touches[e.index]
	t.pos = e.position
	if t.role == "look" or t.role == "fire" or t.role == "grenade":
		_look(e.relative * TOUCH_LOOK_SENS * GameSettings.look_speed * _zoom_factor())
	elif t.role == "eye":
		var d: Vector2 = e.relative * TOUCH_LOOK_SENS * GameSettings.look_speed
		free_look.x = clampf(free_look.x - deg_to_rad(d.x), -2.6, 2.6)
		free_look.y = clampf(free_look.y - deg_to_rad(d.y), -1.0, 1.0)
	elif t.role == "move":
		# drag the stick's base along if the thumb goes far past the edge,
		# except upwards, where pushing past the ring means "sprint"
		var off: Vector2 = t.pos - t.origin
		var limit := STICK_RADIUS * (SPRINT_PUSH + 0.3 if off.y < 0 else 1.4)
		if off.length() > limit:
			t.origin = t.pos - off.normalized() * limit
	_refresh_touch_state()


func _refresh_touch_state() -> void:
	_move_vec = Vector2.ZERO
	_fire_button_held = false
	_sprint_stick = false
	free_looking = false
	for t in touches.values():
		if t.role == "eye":
			free_looking = true
		if t.role == "move":
			var off: Vector2 = t.pos - t.origin
			_move_vec = (off / STICK_RADIUS).limit_length(1.0)
			_sprint_stick = off.y < -STICK_RADIUS * SPRINT_PUSH and absf(off.x) < absf(off.y) * 0.7
		elif t.role == "fire" or t.role == "fire_left":
			_fire_button_held = true


func _handle_mouse_button(e: InputEventMouseButton) -> void:
	if e.button_index == MOUSE_BUTTON_RIGHT:
		soldier.aiming = e.pressed
		return
	if e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		_mouse_fire = e.pressed


func _look(delta_deg: Vector2) -> void:
	soldier.aim_yaw = wrapf(soldier.aim_yaw - deg_to_rad(delta_deg.x), -PI, PI)
	soldier.aim_pitch = clampf(soldier.aim_pitch - deg_to_rad(delta_deg.y), -PITCH_LIMIT, PITCH_LIMIT)
	_input_active_time = 0.25


## Stick position -> movement: a dead zone in the middle, a light push walks, a full push runs.
static func stick_to_move(stick: Vector2) -> Vector2:
	var mag := stick.length()
	if mag < STICK_DEADZONE:
		return Vector2.ZERO
	var pace := WALK_SPEED
	if mag >= WALK_PUSH + 0.15:
		pace = 1.0
	elif mag > WALK_PUSH:
		pace = lerpf(WALK_SPEED, 1.0, (mag - WALK_PUSH) / 0.15)
	return stick.normalized() * pace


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

	var move := stick_to_move(_move_vec)
	var stick_held := not move_stick().is_empty()
	if sprint_locked and not stick_held:
		move = Vector2(0, -1)
	if sprint_locked and (_fire_button_held or _mouse_fire or soldier.crouching or not soldier.sprinting and soldier.trigger_held):
		sprint_locked = false
	if not touch_mode:
		move = Vector2(
			float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
			float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
		).limit_length(1.0)
	# stick/keys are relative to where the player is facing
	var basis := Basis(Vector3.UP, soldier.aim_yaw)
	soldier.wish_dir = basis * Vector3(move.x, 0, move.y)
	var want_sprint := (_sprint_stick or (sprint_locked and not stick_held)) if touch_mode \
		else Input.is_physical_key_pressed(KEY_SHIFT)
	if want_sprint and not soldier.trigger_held:
		soldier.sprinting = true
		soldier.crouching = false
		soldier.aiming = false
	elif not want_sprint:
		soldier.sprinting = false

	_apply_gyro(delta)
	var firing_input := _fire_button_held or _mouse_fire
	_input_active_time = maxf(0.0, _input_active_time - delta)
	# aim assist only helps while you're aiming or shooting, never just because you're walking
	if touch_mode and (firing_input or _input_active_time > 0.0):
		_aim_assist(delta)

	if not free_looking:
		# let go of EYE: the camera swings back behind the soldier
		free_look = free_look.move_toward(Vector2.ZERO, delta * 8.0)
	pivot.rotation = Vector3(soldier.aim_pitch + free_look.y, free_look.x, 0)
	_update_camera_offset()
	_update_aim_point()
	_update_grenade_arc()
	if soldier.blind_until > _last_blind + 0.5 and soldier.blind_strength > 0.35:
		Sfx.play_ui(self, Sfx.EARS, -6.0 + 6.0 * soldier.blind_strength)
	_last_blind = soldier.blind_until
	# while free-looking, bullets still go where the soldier faces, not where the camera looks
	soldier.aim_target_override = aim_point if free_look.length() < 0.05 else null
	soldier.trigger_held = firing_input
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


var _ads_blend := 0.0   # 0 normal camera .. 1 scoped in


## Turning slows down while zoomed in, so aim feels the same on screen.
func _zoom_factor() -> float:
	return lerpf(1.0, float(soldier.weapon("zoom")), _ads_blend)


## Camera framing from the tuning settings; follows crouching (lower) and peeking (slides to that side).
## Scoping in moves the camera to the soldier's eyes and zooms in (first person through the sight,
## like PUBG), hiding your own body so it doesn't block the view.
func _update_camera_offset() -> void:
	var dt := get_physics_process_delta_time()
	_ads_blend = move_toward(_ads_blend, 1.0 if soldier.aiming and soldier.alive else 0.0, dt / 0.15)
	var side := lerpf(GameSettings.tune("cam_side"), 0.0, _ads_blend)
	pivot.position = Vector3(_safe_lean_shift(), soldier.eye_height(), 0)
	var offset := Vector3(
		side if soldier.lean >= -0.2 else lerpf(side, -side, clampf(-soldier.lean, 0.0, 1.0)),
		lerpf(GameSettings.tune("cam_height"), 0.02, _ads_blend),
		lerpf(GameSettings.tune("cam_distance"), 0.0, _ads_blend))
	_point_spring_at(offset)
	_apply_shake(dt)
	camera.fov = GameSettings.tune("fov") * _zoom_factor()
	# up against a wall the camera slides in to your head: hide the body so you see past it, not into it
	var squeezed := spring.get_hit_length() < CAM_HIDE_BODY and offset.length() > CAM_HIDE_BODY
	soldier.set_body_visible(_ads_blend < 0.6 and not squeezed)
	soldier.move_speed = GameSettings.tune("run_speed")
	soldier.accel_time = GameSettings.tune("accel_time")
	soldier.stop_time = GameSettings.tune("stop_time")


## Aims the spring arm from the head towards the wanted camera spot (in the pivot's frame:
## x right, y up, z back). The arm stops short of anything in the way; the camera itself keeps
## looking where the pivot looks, not along the arm.
func _point_spring_at(offset: Vector3) -> void:
	var length := offset.length()
	spring.spring_length = length
	if length > 0.001:
		var dir := offset / length
		var up := Vector3.UP if absf(dir.y) < 0.95 else Vector3.BACK
		spring.basis = Basis.looking_at(-dir, up)   # the arm reaches out along its +Z
	camera.global_basis = pivot.global_basis


## How far the view slides sideways when peeking, cut short by a wall at that side
## so the camera never starts inside it.
func _safe_lean_shift() -> float:
	var shift := soldier.lean * Soldier.LEAN_SHIFT
	if absf(shift) < 0.01 or not soldier.is_inside_tree():
		return shift
	var head := soldier.global_position + Vector3(0, soldier.eye_height(), 0)
	var side_dir := soldier.global_basis.x.normalized() * signf(shift)
	var clearance := CAM_RADIUS + 0.05
	var query := PhysicsRayQueryParameters3D.create(head, head + side_dir * (absf(shift) + clearance),
		1, [soldier.get_rid()])
	var hit := soldier.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return shift
	var room := maxf(0.0, head.distance_to(hit["position"]) - clearance)
	return signf(shift) * minf(absf(shift), room)


## Shakes the camera a little: firing, getting hit, explosions nearby.
## Only the picture shakes; where your bullets go is worked out from the steady view.
func _apply_shake(dt: float) -> void:
	_trauma = maxf(0.0, _trauma - dt * 1.8)
	if _trauma <= 0.0:
		return
	_shake_t += dt
	var s := pow(_trauma, 1.5)
	var pitch := deg_to_rad(3.0) * s * sin(_shake_t * 31.0 + 1.3)
	var yaw := deg_to_rad(3.0) * s * sin(_shake_t * 37.0)
	var roll := deg_to_rad(4.0) * s * sin(_shake_t * 23.0 + 0.7)
	camera.global_basis = pivot.global_basis * Basis.from_euler(Vector3(pitch, yaw, roll))


func add_shake(amount: float) -> void:
	if GameSettings.camera_shake:
		_trauma = minf(_trauma + amount, 1.0)


## Which way the view points (without shake).
func view_dir() -> Vector3:
	return -pivot.global_basis.z


func _update_grenade_arc() -> void:
	if not soldier.cooking or not soldier.alive:
		grenade_arc = PackedVector3Array()
		return
	grenade_arc = Grenade.predict_arc(soldier.get_world_3d().direct_space_state, soldier.throw_origin(),
		Grenade.throw_velocity(view_dir()))


func _throw_now() -> void:
	if soldier.cooking:
		soldier.throw_grenade(view_dir())


## Ray from the camera through the crosshair: where the bullets should go.
func _update_aim_point() -> void:
	var from := camera.global_position
	var dir := view_dir()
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
	elif _best_assist_target(ON_TARGET_ANGLE) != null:
		crosshair_on_enemy = true


func _best_assist_target(max_angle: float) -> Soldier:
	var cam_pos := camera.global_position
	var dir := view_dir()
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
	if killed:
		Sfx.play_ui(self, Sfx.KILL, -4.0)
	elif headshot:
		Sfx.play_ui(self, Sfx.HEADSHOT, -8.0)
	else:
		Sfx.play_ui(self, Sfx.HIT, -8.0)


func _on_own_shot(_s: Soldier) -> void:
	add_shake(float(soldier.weapon("shake")) * (0.5 if soldier.aiming else 1.0))


func _on_shockwave(pos: Vector3, power: float) -> void:
	var d := pos.distance_to(soldier.global_position)
	add_shake(power * clampf(1.0 - d / 25.0, 0.0, 1.0))


func _on_damaged(amount: float, attacker: Soldier) -> void:
	add_shake(clampf(amount / 60.0, 0.1, 0.6))
	var from_dir := Vector3.ZERO
	if attacker:
		from_dir = (attacker.global_position - soldier.global_position).normalized()
	hurt.emit(amount, from_dir)
	Input.vibrate_handheld(35)
	Sfx.play_ui(self, Sfx.HURT, -4.0)
