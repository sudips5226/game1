class_name BotBrain
extends Node
## AI for one soldier: roam between cover spots, fight enemies it can see,
## fall back to cover when hurt, and chase the last place it saw or heard someone.

enum State { ROAM, ENGAGE, COVER, CHASE }

const THINK_INTERVAL := 0.15
const SIGHT_RANGE := 40.0
const AWARE_RANGE := 7.0         # notices enemies this close even behind it
const FOV_COS := -0.2            # about 200 degrees of vision
const TURN_SPEED := deg_to_rad(240.0)
const FIRE_ANGLE := deg_to_rad(6.0)
const MEMORY := 6.0              # seconds it remembers where an enemy was
const HEAR_RANGE := 22.0

var soldier: Soldier
var match_node: Node             # Match
var arena: Arena
var agent: NavigationAgent3D

var state := State.ROAM
var target: Soldier = null
var target_visible := false
var last_known_pos := Vector3.ZERO
var last_known_time := -100.0
var reaction_left := 0.0
var aim_error := Vector3.ZERO
var tracking_time := 0.0
var strafe_dir := 1.0
var strafe_left := 0.0
var cover_wait := 0.0
var think_left := 0.0
var stuck_check_pos := Vector3.ZERO
var stuck_left := 1.5
var skill := 1.0                 # 0.6 = sloppy, 1.0 = normal, 1.3 = sharp
var burst_left := 0.0
var pause_left := 0.0


func setup(p_soldier: Soldier, p_match: Node, p_arena: Arena, p_skill := 1.0) -> void:
	soldier = p_soldier
	match_node = p_match
	arena = p_arena
	skill = p_skill
	soldier.extra_spread_deg = lerpf(4.4, 2.6, clampf((skill - 0.6) / 0.7, 0.0, 1.0))
	soldier.move_speed = 4.6
	agent = NavigationAgent3D.new()
	agent.path_desired_distance = 0.6
	agent.target_desired_distance = 0.9
	agent.radius = Soldier.RADIUS
	agent.height = Soldier.HEIGHT
	agent.avoidance_enabled = false
	soldier.add_child(agent)
	soldier.damaged.connect(_on_damaged)
	think_left = randf() * THINK_INTERVAL


func on_respawn() -> void:
	state = State.ROAM
	target = null
	target_visible = false
	last_known_time = -100.0
	_pick_roam_target()


func hear_shot(shooter: Soldier) -> void:
	if not soldier.alive or shooter.team == soldier.team:
		return
	if shooter.global_position.distance_to(soldier.global_position) > HEAR_RANGE:
		return
	if not target_visible:
		last_known_pos = shooter.global_position
		last_known_time = GameClock.now


func _on_damaged(_amount: float, attacker: Soldier) -> void:
	if attacker and attacker.alive:
		last_known_pos = attacker.global_position
		last_known_time = GameClock.now
		if not target_visible:
			target = attacker


func _physics_process(delta: float) -> void:
	if soldier == null or not soldier.alive:
		return
	if match_node.is_over():
		soldier.trigger_held = false
		soldier.wish_dir = Vector3.ZERO
		return
	if not _nav_ready():
		return

	think_left -= delta
	if think_left <= 0.0:
		think_left = THINK_INTERVAL
		_think()

	match state:
		State.ENGAGE:
			_do_engage(delta)
		State.COVER:
			_do_cover(delta)
		State.CHASE:
			_do_chase(delta)
		_:
			_do_roam(delta)
	_check_stuck(delta)


func _nav_ready() -> bool:
	var map := soldier.get_world_3d().navigation_map
	return NavigationServer3D.map_get_iteration_id(map) > 0


# --- perception and decisions -----------------------------------------------

func _think() -> void:
	var seen := _find_visible_enemy()
	if seen:
		if seen != target or not target_visible:
			# just spotted someone: a short human-like pause before shooting
			reaction_left = randf_range(0.35, 0.65) / skill
			tracking_time = 0.0
			aim_error = _random_error(0.9)
		target = seen
		target_visible = true
		last_known_pos = seen.global_position
		last_known_time = GameClock.now
	else:
		target_visible = false

	var hurt := soldier.health <= 45.0
	match state:
		State.ENGAGE:
			if not target_visible:
				state = State.CHASE
				_go_to(last_known_pos)
			elif hurt and _try_take_cover():
				state = State.COVER
		State.COVER:
			pass  # handled in _do_cover
		_:
			if target_visible:
				state = State.ENGAGE
			elif GameClock.now - last_known_time < MEMORY and state != State.CHASE:
				state = State.CHASE
				_go_to(last_known_pos)


func _find_visible_enemy() -> Soldier:
	var best: Soldier = null
	var best_score := INF
	var my_pos := soldier.global_position
	var forward := soldier.aim_direction()
	forward.y = 0
	forward = forward.normalized()
	for s in match_node.soldiers:
		if not s.alive or s.team == soldier.team:
			continue
		var to: Vector3 = s.global_position - my_pos
		var dist := to.length()
		if dist > SIGHT_RANGE:
			continue
		var flat := Vector3(to.x, 0, to.z).normalized()
		var in_view: bool = flat.dot(forward) > FOV_COS or dist < AWARE_RANGE or s == target
		if not in_view or not _can_see(s):
			continue
		var score := dist
		if s == target:
			score -= 8.0  # stick with the current target
		if score < best_score:
			best_score = score
			best = s
	return best


func _can_see(other: Soldier) -> bool:
	return Los.clear(soldier, soldier.eye_position(), other.chest_position(), other) \
		or Los.clear(soldier, soldier.eye_position(), other.eye_position(), other)


func _try_take_cover() -> bool:
	if target == null:
		return false
	var best := Vector3.ZERO
	var best_d := INF
	var my_pos := soldier.global_position
	for p in arena.cover_points:
		var d := p.distance_to(my_pos)
		if d > 12.0 or d >= best_d:
			continue
		# hidden if a ray from the enemy's eyes to the spot is blocked
		if Los.clear(null, target.eye_position(), p + Vector3(0, 1.2, 0), null):
			continue
		best = p
		best_d = d
	if best_d == INF:
		return false
	_go_to(best)
	cover_wait = randf_range(1.8, 3.0)
	return true


# --- behaviours -------------------------------------------------------------

func _do_engage(delta: float) -> void:
	if target == null or not target.alive:
		state = State.ROAM
		target = null
		soldier.trigger_held = false
		_pick_roam_target()
		return

	# strafe side to side while shooting
	strafe_left -= delta
	if strafe_left <= 0.0:
		strafe_left = randf_range(0.6, 1.6)
		strafe_dir = -strafe_dir if randf() < 0.7 else strafe_dir
	var to_target := target.global_position - soldier.global_position
	var flat := Vector3(to_target.x, 0, to_target.z).normalized()
	var side := flat.cross(Vector3.UP) * strafe_dir
	var wish := side * 0.6
	var dist := to_target.length()
	if dist > 22.0:
		wish += flat * 0.7       # close the distance
	elif dist < 5.0:
		wish -= flat * 0.5       # back off a little
	soldier.wish_dir = wish

	# aim: error shrinks the longer it tracks the same target
	tracking_time += delta
	var settle := clampf(tracking_time * 0.9 * skill, 0.0, 1.0)
	var error := aim_error * lerpf(1.0, 0.4, settle)
	var aim_point := target.chest_position() + error
	_turn_towards(aim_point, delta)

	reaction_left -= delta
	var dir_now := soldier.aim_direction()
	var wanted := (aim_point - soldier.eye_position()).normalized()
	var on_target := dir_now.angle_to(wanted) < FIRE_ANGLE
	soldier.aim_target_override = aim_point if on_target else null
	# shoot in bursts like a person, not a laser
	if burst_left > 0.0:
		burst_left -= delta
		if burst_left <= 0.0:
			pause_left = randf_range(0.3, 0.6)
	else:
		pause_left -= delta
		if pause_left <= 0.0:
			burst_left = randf_range(0.35, 0.8)
	soldier.trigger_held = target_visible and on_target and reaction_left <= 0.0 \
		and burst_left > 0.0 and not soldier.reloading
	if soldier.ammo == 0:
		soldier.start_reload()


func _do_cover(delta: float) -> void:
	soldier.trigger_held = false
	soldier.aim_target_override = null
	if not agent.is_navigation_finished():
		_follow_path(1.0)
		_face_movement(delta)
		return
	soldier.wish_dir = Vector3.ZERO
	if soldier.ammo < Soldier.MAG_SIZE:
		soldier.start_reload()
	if target:
		_turn_towards(target.eye_position(), delta)
	cover_wait -= delta
	if cover_wait <= 0.0 and not soldier.reloading:
		# peek back out towards the enemy
		state = State.CHASE
		_go_to(last_known_pos)


func _do_chase(delta: float) -> void:
	soldier.trigger_held = false
	soldier.aim_target_override = null
	if agent.is_navigation_finished() or GameClock.now - last_known_time > MEMORY:
		state = State.ROAM
		_pick_roam_target()
		return
	_follow_path(0.9)
	_face_movement(delta)
	if soldier.ammo < 12 and not soldier.reloading:
		soldier.start_reload()


func _do_roam(delta: float) -> void:
	soldier.trigger_held = false
	soldier.aim_target_override = null
	if agent.is_navigation_finished():
		_pick_roam_target()
	_follow_path(0.85)
	_face_movement(delta)
	if soldier.ammo < Soldier.MAG_SIZE and not soldier.reloading:
		soldier.start_reload()


# --- movement helpers -------------------------------------------------------

func _pick_roam_target() -> void:
	var points := arena.cover_points
	if points.is_empty():
		return
	# prefer spots towards the middle and the enemy side, so bots go and fight
	var enemy_side := 1.0 if soldier.team == 0 else -1.0
	var best := points[randi() % points.size()]
	var best_score := -INF
	for i in 6:
		var p: Vector3 = points[randi() % points.size()]
		var score := p.z * enemy_side * 0.15 - absf(p.z) * 0.1 + randf() * 4.0
		if p.distance_to(soldier.global_position) < 4.0:
			score -= 5.0
		if score > best_score:
			best_score = score
			best = p
	_go_to(best)


func _go_to(pos: Vector3) -> void:
	if not _nav_ready():
		agent.target_position = pos
		return
	var map := soldier.get_world_3d().navigation_map
	agent.target_position = NavigationServer3D.map_get_closest_point(map, pos)


func _follow_path(speed_factor: float) -> void:
	if agent.is_navigation_finished():
		soldier.wish_dir = Vector3.ZERO
		return
	var next := agent.get_next_path_position()
	var to := next - soldier.global_position
	to.y = 0
	soldier.wish_dir = to.normalized() * speed_factor if to.length() > 0.05 else Vector3.ZERO


func _face_movement(delta: float) -> void:
	var dir := soldier.wish_dir
	if dir.length() > 0.1:
		_turn_towards(soldier.eye_position() + dir * 5.0, delta)
	soldier.aim_pitch = move_toward(soldier.aim_pitch, 0.0, delta)


func _turn_towards(point: Vector3, delta: float) -> void:
	var to := point - soldier.eye_position()
	var want_yaw := atan2(-to.x, -to.z)
	var want_pitch := atan2(to.y, Vector2(to.x, to.z).length())
	var diff := wrapf(want_yaw - soldier.aim_yaw, -PI, PI)
	var step := TURN_SPEED * skill * delta
	soldier.aim_yaw = wrapf(soldier.aim_yaw + clampf(diff, -step, step), -PI, PI)
	soldier.aim_pitch = move_toward(soldier.aim_pitch, want_pitch, step)


func _random_error(size: float) -> Vector3:
	return Vector3(randf_range(-1, 1), randf_range(-0.6, 0.8), randf_range(-1, 1)) * size / skill


func _check_stuck(delta: float) -> void:
	stuck_left -= delta
	if stuck_left > 0.0:
		return
	stuck_left = 1.5
	var moved := soldier.global_position.distance_to(stuck_check_pos)
	stuck_check_pos = soldier.global_position
	if moved < 0.4 and soldier.wish_dir.length() > 0.3 and state != State.ENGAGE:
		state = State.ROAM
		_pick_roam_target()
