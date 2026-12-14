class_name BotBrain
extends Node
## AI for one soldier: roam between cover spots, fight enemies it can see,
## fall back to cover when hurt, and chase the last place it saw or heard someone.
##
## Each bot has a skill (aim, reactions, turning) and a play style (see BotProfiles):
##   Rusher  - pushes into the enemy half, fights up close, rarely retreats
##   Holder  - picks a spot and guards it, doesn't chase far
##   Flanker - goes around the side lanes to hit from an angle
##   Careful - keeps its distance and falls back to cover early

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
var skill := 1.0                 # 0.55 = beginner, 1.0 = average, 1.35 = sharp
var style := BotProfiles.Style.CAREFUL
var burst_left := 0.0
var pause_left := 0.0
var hold_left := 0.0
var crouch_in_fight := false      # some bots crouch while shooting, like real players
var preferred_slot := 0           # which of its two guns it starts with
var prone_in_fight := false       # holders sometimes drop prone for long-range fights
var flank_point = null           # side point a flanker visits before the real target
var nade_cooldown := 8.0          # seconds until it may throw another grenade

# Set by the play style
var cover_health := 45.0         # falls back to cover below this health
var push_distance := 22.0        # moves towards the enemy when farther than this
var back_off_distance := 5.0     # backs away when closer than this
var chase_range := 100.0         # won't chase someone farther than this


func setup(p_soldier: Soldier, p_match: Node, p_arena: Arena) -> void:
	soldier = p_soldier
	match_node = p_match
	arena = p_arena
	apply_profile({"skill": 1.0, "style": BotProfiles.Style.CAREFUL})
	agent = NavigationAgent3D.new()
	agent.path_desired_distance = 0.6
	agent.target_desired_distance = 0.9
	agent.radius = Soldier.RADIUS
	agent.height = Soldier.HEIGHT
	agent.avoidance_enabled = false
	soldier.add_child(agent)
	soldier.damaged.connect(_on_damaged)
	think_left = randf() * THINK_INTERVAL


func apply_profile(profile: Dictionary) -> void:
	skill = profile.skill
	style = profile.style
	# each style likes different guns: rushers go close-range, holders often snipe
	soldier.loadout = _pick_loadout()
	preferred_slot = 0
	if style == BotProfiles.Style.RUSHER and randf() < 0.5:
		preferred_slot = 1
	# beginners spray wide, sharp bots are tight
	soldier.extra_spread_deg = lerpf(6.0, 2.4, BotProfiles.skill_fraction(skill))
	match style:
		BotProfiles.Style.RUSHER:
			soldier.move_speed = 5.0
			cover_health = 25.0
			push_distance = 9.0
			back_off_distance = 2.5
		BotProfiles.Style.HOLDER:
			soldier.move_speed = 4.3
			cover_health = 50.0
			push_distance = 1000.0  # never walks towards a fight
			back_off_distance = 6.0
			chase_range = 12.0
		BotProfiles.Style.FLANKER:
			soldier.move_speed = 4.9
			cover_health = 40.0
			push_distance = 18.0
			back_off_distance = 5.0
		_:
			soldier.move_speed = 4.5
			cover_health = 62.0
			push_distance = 26.0
			back_off_distance = 11.0
			chase_range = 25.0
	_style_push = push_distance
	_style_back = back_off_distance


var _style_push := 22.0
var _style_back := 5.0


func _pick_loadout() -> Array:
	var r := randf()
	match style:
		BotProfiles.Style.RUSHER:
			return ["smg", "shotgun"] if r < 0.5 else (["akm", "shotgun"] if r < 0.8 else ["rifle", "shotgun"])
		BotProfiles.Style.HOLDER:
			return ["sniper", "smg"] if r < 0.5 else ["rifle", "shotgun"]
		BotProfiles.Style.FLANKER:
			return ["akm", "smg"] if r < 0.45 else (["smg", "shotgun"] if r < 0.75 else ["rifle", "shotgun"])
	return ["rifle", "sniper"] if r < 0.35 else (["akm", "shotgun"] if r < 0.6 else ["rifle", "shotgun"])


## Shotgun and SMG bots get in close, snipers hang back; rifles keep their style's distances.
func _apply_weapon_ranges() -> void:
	match soldier.weapon_id():
		"shotgun":
			push_distance = minf(_style_push, 7.0)
			back_off_distance = 2.0
		"smg":
			push_distance = minf(_style_push, 12.0)
			back_off_distance = 3.0
		"sniper":
			push_distance = 1000.0
			back_off_distance = maxf(_style_back, 12.0)
		_:
			push_distance = _style_push
			back_off_distance = _style_back


## Scope in at these distances and beyond.
func _scope_distance() -> float:
	match soldier.weapon_id():
		"shotgun":
			return 1000.0
		"smg":
			return 16.0
		"sniper":
			return 5.0
	return 12.0


func on_respawn() -> void:
	state = State.ROAM
	crouch_in_fight = false
	prone_in_fight = false
	soldier.set_slot_instant(preferred_slot)
	_apply_weapon_ranges()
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

	if _avoid_grenades():
		return

	# scope in for fights at range
	soldier.aiming = state == State.ENGAGE and target != null \
		and target.global_position.distance_to(soldier.global_position) > _scope_distance()
	# stance: crouch only while fighting at range, sprint only when moving between spots
	var fight_dist := target.global_position.distance_to(soldier.global_position) if target != null else 0.0
	soldier.prone = state == State.ENGAGE and prone_in_fight and target != null and fight_dist > 14.0
	soldier.crouching = not soldier.prone and state == State.ENGAGE and crouch_in_fight and target != null \
		and fight_dist > 7.0
	soldier.sprinting = state in [State.ROAM, State.CHASE] and style in [BotProfiles.Style.RUSHER, BotProfiles.Style.FLANKER] \
		and not agent.is_navigation_finished() and agent.distance_to_target() > 6.0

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
	nade_cooldown -= THINK_INTERVAL
	var seen := _find_visible_enemy()
	if seen:
		if seen != target or not target_visible:
			# just spotted someone: a short human-like pause before shooting
			reaction_left = randf_range(0.35, 0.65) / skill
			var crouch_chance := 0.55 if style in [BotProfiles.Style.HOLDER, BotProfiles.Style.CAREFUL] else 0.15
			crouch_in_fight = randf() < crouch_chance
			prone_in_fight = style == BotProfiles.Style.HOLDER and randf() < 0.35
			tracking_time = 0.0
			aim_error = _random_error(0.9)
		target = seen
		target_visible = true
		last_known_pos = seen.global_position
		last_known_time = GameClock.now
	else:
		target_visible = false

	var hurt := soldier.health <= cover_health
	match state:
		State.ENGAGE:
			if not target_visible:
				if last_known_pos.distance_to(soldier.global_position) < chase_range:
					state = State.CHASE
					_start_chase()
				else:
					state = State.ROAM
					_pick_roam_target()
			elif hurt and _try_take_cover():
				state = State.COVER
				_maybe_smoke()
		State.COVER:
			pass  # handled in _do_cover
		_:
			if target_visible:
				state = State.ENGAGE
			elif GameClock.now - last_known_time < MEMORY and state != State.CHASE \
					and last_known_pos.distance_to(soldier.global_position) < chase_range:
				state = State.CHASE
				_start_chase()


func _find_visible_enemy() -> Soldier:
	if soldier.is_blind():
		return null   # flashbanged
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
	if style == BotProfiles.Style.HOLDER:
		side *= 0.5              # holders stay near their spot
		wish = side * 0.4
	if soldier.is_blind():
		wish = -flat * 0.5 + side * 0.4   # can't see: back off
	elif dist > push_distance:
		wish += flat * 0.7       # close the distance
	elif dist < back_off_distance:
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
	if soldier.ammo < soldier.mag_size():
		soldier.start_reload()
	if target:
		_turn_towards(target.eye_position(), delta)
	cover_wait -= delta
	if cover_wait <= 0.0 and not soldier.reloading:
		# peek back out towards the enemy
		state = State.CHASE
		_start_chase()


func _start_chase() -> void:
	_maybe_throw_at_last_known()
	flank_point = null
	if style == BotProfiles.Style.FLANKER:
		# swing out to the side lane nearest the enemy before closing in
		var side := 1.0 if last_known_pos.x >= soldier.global_position.x else -1.0
		var lim := arena.half_x - 4.0
		var p := Vector3(clampf(last_known_pos.x + side * 8.0, -lim, lim), 0.0, last_known_pos.z)
		if p.distance_to(soldier.global_position) > 6.0:
			flank_point = p
	_go_to(flank_point if flank_point is Vector3 else last_known_pos)


func _do_chase(delta: float) -> void:
	soldier.trigger_held = false
	soldier.aim_target_override = null
	if flank_point is Vector3 and agent.is_navigation_finished():
		flank_point = null
		_go_to(last_known_pos)
	if agent.is_navigation_finished() or GameClock.now - last_known_time > MEMORY:
		state = State.ROAM
		_pick_roam_target()
		return
	_follow_path(0.9)
	_face_movement(delta)
	if soldier.ammo < soldier.mag_size() * 0.4 and not soldier.reloading:
		soldier.start_reload()


func _do_roam(delta: float) -> void:
	soldier.trigger_held = false
	soldier.aim_target_override = null
	if agent.is_navigation_finished():
		if hold_left > 0.0:
			# guarding a spot: stand still and watch the enemy side
			hold_left -= delta
			soldier.wish_dir = Vector3.ZERO
			var enemy_side := 1.0 if soldier.team == 0 else -1.0
			_turn_towards(Vector3(0, Soldier.EYE_HEIGHT, 10.0 * enemy_side), delta * 0.5)
			if hold_left <= 0.0:
				_pick_roam_target()
			return
		hold_left = _hold_time()
		if hold_left <= 0.0:
			_pick_roam_target()
	_follow_path(0.85)
	_face_movement(delta)
	if soldier.ammo < soldier.mag_size() and not soldier.reloading:
		soldier.start_reload()


# --- movement helpers -------------------------------------------------------

func _pick_roam_target() -> void:
	var points := arena.cover_points
	if points.is_empty():
		return
	hold_left = 0.0
	var enemy_side := 1.0 if soldier.team == 0 else -1.0
	var best := points[randi() % points.size()]
	var best_score := -INF
	for i in 8:
		var p: Vector3 = points[randi() % points.size()]
		var forward := p.z * enemy_side       # positive = towards the enemy spawn
		var score := randf() * 4.0
		match style:
			BotProfiles.Style.RUSHER:
				score += forward * 0.4            # deep into enemy territory
			BotProfiles.Style.HOLDER:
				score -= absf(forward + 3.0) * 0.4  # a spot just on its own side of the middle
			BotProfiles.Style.FLANKER:
				score += absf(p.x) * 0.35 + forward * 0.2  # side lanes, moving up
			_:
				score += forward * 0.05 - absf(p.z) * 0.1
		if p.distance_to(soldier.global_position) < 4.0:
			score -= 5.0
		if score > best_score:
			best_score = score
			best = p
	_go_to(best)


func _hold_time() -> float:
	match style:
		BotProfiles.Style.HOLDER:
			return randf_range(7.0, 14.0)
		BotProfiles.Style.CAREFUL:
			return randf_range(2.0, 4.0)
		BotProfiles.Style.RUSHER:
			return 0.0
	return randf_range(0.0, 1.0)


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


# --- grenades -----------------------------------------------------------------

## Lost sight of someone who's probably hiding: sometimes lob a frag (or a flash before rushing in).
func _maybe_throw_at_last_known() -> void:
	if nade_cooldown > 0.0 or GameClock.now - last_known_time > 3.0:
		return
	var d := last_known_pos.distance_to(soldier.global_position)
	if d < 7.0 or d > 24.0:
		return
	var chance := 0.35 if style == BotProfiles.Style.RUSHER else 0.22
	if randf() > chance:
		return
	var kind := "frag"
	if style == BotProfiles.Style.RUSHER and d < 16.0 and soldier.nades.get("flash", 0) > 0 and randf() < 0.5:
		kind = "flash"
	if soldier.nades.get(kind, 0) <= 0:
		return
	var miss := 1.5 / skill
	_throw(kind, last_known_pos + Vector3(randf_range(-miss, miss), 0.2, randf_range(-miss, miss)))


## Hurt and falling back: careful players and holders pop smoke between themselves and the enemy.
func _maybe_smoke() -> void:
	if target == null or soldier.nades.get("smoke", 0) <= 0 or nade_cooldown > 0.0:
		return
	if style not in [BotProfiles.Style.CAREFUL, BotProfiles.Style.HOLDER] or randf() > 0.4:
		return
	var p := soldier.global_position.lerp(target.global_position, 0.3)
	_throw("smoke", Vector3(p.x, 0.2, p.z))


func _throw(kind: String, at: Vector3) -> void:
	var before: String = soldier.nade_type
	soldier.nade_type = kind
	if not soldier.start_grenade():
		soldier.nade_type = before
		return
	_turn_towards(at, 10.0)
	soldier.throw_grenade_velocity(Grenade.velocity_to_hit(soldier.throw_origin(), at))
	if soldier.nades.get(before, 0) > 0:
		soldier.nade_type = before
	nade_cooldown = randf_range(10.0, 18.0)


## A live frag close by: run away from it. Returns true while fleeing.
func _avoid_grenades() -> bool:
	var me := soldier.global_position
	var danger: Grenade = null
	for g in Grenade.live:
		if is_instance_valid(g) and g.fuse_left < 2.8 and g.global_position.distance_to(me) < 6.0:
			danger = g
			break
	if danger == null:
		return false
	var away: Vector3 = me - danger.global_position
	away.y = 0.0
	if away.length() < 0.1:
		away = Vector3(randf_range(-1, 1), 0, randf_range(-1, 1))
	soldier.wish_dir = away.normalized()
	soldier.sprinting = true
	soldier.crouching = false
	soldier.prone = false
	soldier.aiming = false
	soldier.trigger_held = false
	return true
