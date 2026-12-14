class_name Soldier
extends CharacterBody3D
## One soldier: body, health and two weapons (rifle + shotgun). It does nothing on its own:
## a PlayerController (touch / keyboard) or a BotBrain (AI) drives it by setting
## wish_dir, aim_yaw, aim_pitch and trigger_held, plus crouching, sprinting, lean_target and jump().

signal died(victim: Soldier, killer: Soldier, headshot: bool)
signal damaged(amount: float, attacker: Soldier)
signal hit_landed(victim: Soldier, killed: bool, headshot: bool)
signal shot_fired(soldier: Soldier)
signal weapon_switched(soldier: Soldier)
## A footstep or landing others could hear; hear_range in metres (for on-screen sound markers).
signal noise_made(soldier: Soldier, hear_range: float)

const TEAM_COLORS := [Color(0.20, 0.50, 0.95), Color(0.95, 0.50, 0.15)]
const MAX_HEALTH := 100.0
const EYE_HEIGHT := 1.55
const CHEST_HEIGHT := 1.15
const HEAD_HIT_Y := 1.42        # a hit above this height (from the feet) is a headshot, when standing
const RADIUS := 0.4
const HEIGHT := 1.8
const CROUCH_HEIGHT := 1.35
const CROUCH_EYE := 1.12
const CROUCH_SPEED := 0.5       # fraction of normal speed
const PRONE_HEIGHT := 0.8       # hitbox height lying down
const PRONE_EYE := 0.5
const PRONE_SPEED := 0.22
const VAULT_TIME := 0.5         # seconds to climb over a crate
const SPRINT_SPEED := 1.4       # multiple of normal speed
const JUMP_VELOCITY := 6.3      # about a 1 m jump
const LEAN_ANGLE := 0.26        # radians of body tilt when peeking (about 15 degrees)
const LEAN_SHIFT := 0.42        # metres the eyes move sideways when peeking
const GRAVITY := 20.0
const STRAFE_SPEED := 0.85      # moving sideways is a bit slower than forwards, like PUBG
const BACK_SPEED := 0.7         # and moving backwards slower still
const SPAWN_PROTECTION := 1.5

const RANGE := 90.0             # longest any bullet travels (see Weapons for each gun)

var team := 0
var display_name := "Soldier"
var is_player := false
var health := MAX_HEALTH
var alive := true
var move_speed := 5.0
var accel_time := 0.22          # seconds to reach full speed from standing
var stop_time := 0.14           # seconds to stop from full speed
var extra_spread_deg := 0.0     # bots shoot a bit wider than the player

# Set by the controller every physics frame
var wish_dir := Vector3.ZERO    # world space, length 0..1
var aim_yaw := 0.0              # radians, 0 = facing -z
var aim_pitch := 0.0            # radians, positive = up
var trigger_held := false
## Where the controller wants bullets to go. If unset, shoots straight along the aim.
var aim_target_override = null

var crouching := false
var prone := false
var sprinting := false
var vaulting := false
var _vault_t := 0.0
var _vault_from := Vector3.ZERO
var _vault_to := Vector3.ZERO
var _vault_peak := 0.0
var _prone_blend := 0.0          # 0 not prone .. 1 lying flat, smoothed
var lean_target := 0.0          # -1 peek left, 0 none, 1 peek right
var lean := 0.0                 # smoothed towards lean_target
var _stance := 0.0              # 0 standing .. 1 crouched, smoothed
var _last_shot_time := -100.0
var _jump_requested := false

var slot := 0                   # index into Weapons.SLOTS
var ammo_in := [30, 5]          # rounds loaded in each slot
var ammo := 30                  # rounds in the current weapon (kept in sync with ammo_in)
var aiming := false             # scoped in (aim down sights)
var switching_left := 0.0
var _burst := 0
var _recoil_debt := 0.0         # how far recoil has kicked the aim up, to settle back later
var reloading := false
var reload_left := 0.0
var cooldown := 0.0
var protected_until := 0.0
var last_attacker: Soldier = null
var last_hurt_time := -100.0

var _visual: Node3D             # tilts when peeking; the body always faces the aim (PUBG style)
var _model: SwatModel           # the animated SWAT soldier inside _visual
var _dead_time := 0.0
var _shape: CollisionShape3D
var _capsule: CapsuleShape3D
var _tracer: MeshInstance3D
var _tracer_left := 0.0
var _flash: MeshInstance3D
var _gun_audio: AudioStreamPlayer3D
var _body_audio: AudioStreamPlayer3D
var _step_dist := 0.0
var _step_index := 0
var _air_time := 0.0
var _reload_sounds := 0            # which reload sounds have played (0..3)
var _pump_at := -1.0


func setup(p_team: int, p_name: String) -> void:
	team = p_team
	display_name = p_name
	collision_layer = 2
	collision_mask = 1
	_shape = CollisionShape3D.new()
	_capsule = CapsuleShape3D.new()
	_capsule.radius = RADIUS
	_capsule.height = HEIGHT
	_shape.shape = _capsule
	_shape.position.y = HEIGHT / 2
	add_child(_shape)
	_visual = Node3D.new()
	add_child(_visual)
	_model = SwatModel.new()
	_visual.add_child(_model)
	_build_visuals()
	_gun_audio = Sfx.make_emitter(self, Sfx.GUN_RANGE, 9.0, 6)
	_gun_audio.position.y = 1.3
	_body_audio = Sfx.make_emitter(self, Sfx.STEP_RANGE_SPRINT, 2.5, 3)
	# not in the match until the first spawn
	alive = false
	visible = false
	collision_layer = 0


func _build_visuals() -> void:
	_model.build(TEAM_COLORS[team])
	_flash = _model.flash

	var tracer_mesh := BoxMesh.new()
	tracer_mesh.size = Vector3(0.025, 0.025, 1.0)
	var tracer_mat := StandardMaterial3D.new()
	tracer_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tracer_mat.albedo_color = Color(1.0, 0.9, 0.55)
	tracer_mesh.material = tracer_mat
	_tracer = MeshInstance3D.new()
	_tracer.mesh = tracer_mesh
	_tracer.top_level = true
	_tracer.visible = false
	_tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_tracer)


func current_height() -> float:
	return lerpf(lerpf(HEIGHT, CROUCH_HEIGHT, _stance), PRONE_HEIGHT, _prone_blend)


func eye_height() -> float:
	return lerpf(lerpf(EYE_HEIGHT, CROUCH_EYE, _stance), PRONE_EYE, _prone_blend)


func head_hit_height() -> float:
	return lerpf(eye_height() - 0.06, 0.62, _prone_blend)


func eye_position() -> Vector3:
	return global_position + global_basis * Vector3(lean * LEAN_SHIFT, eye_height(), 0)


func chest_position() -> Vector3:
	var h := lerpf(lerpf(CHEST_HEIGHT, 0.75, _stance), 0.35, _prone_blend)
	return global_position + global_basis * Vector3(lean * LEAN_SHIFT * 0.6, h, 0)


func muzzle_position() -> Vector3:
	return _model.muzzle.global_position


func jump() -> void:
	_jump_requested = true


## Hide the player's own body while looking through the sight.
func set_body_visible(v: bool) -> void:
	_model.visible = v


func weapon_id() -> String:
	return Weapons.SLOTS[slot]


func weapon(key: String):
	return Weapons.stat(weapon_id(), key)


func mag_size() -> int:
	return weapon("mag")


## Pick a weapon straight away, with no switching delay (used when spawning).
func set_slot_instant(i: int) -> void:
	ammo_in[slot] = ammo
	slot = i
	ammo = ammo_in[slot]
	switching_left = 0.0
	_model.set_weapon(weapon_id())


func switch_weapon(to_slot := -1) -> void:
	if not alive:
		return
	var next := (slot + 1) % Weapons.SLOTS.size() if to_slot < 0 else to_slot
	if next == slot:
		return
	ammo_in[slot] = ammo
	slot = next
	ammo = ammo_in[slot]
	reloading = false
	switching_left = Weapons.SWITCH_TIME
	_burst = 0
	_model.set_weapon(weapon_id())
	Sfx.play(_body_audio, Sfx.SWITCH, -6.0)
	weapon_switched.emit(self)


func aim_direction() -> Vector3:
	return Vector3(0, 0, -1).rotated(Vector3.RIGHT, aim_pitch).rotated(Vector3.UP, aim_yaw)


func is_protected() -> bool:
	return _now() < protected_until


func _now() -> float:
	return GameClock.now


func _physics_process(delta: float) -> void:
	if not alive:
		return
	rotation.y = aim_yaw
	_update_stance(delta)

	if vaulting:
		_update_vault(delta)
		_update_weapon(delta)
		return
	var speed := move_speed
	if prone:
		speed *= PRONE_SPEED
		sprinting = false
		crouching = false
	if crouching:
		speed *= CROUCH_SPEED
		sprinting = false
	if sprinting:
		# only sprint roughly forwards
		var forward := Vector3(0, 0, -1).rotated(Vector3.UP, aim_yaw)
		if wish_dir.length() > 0.5 and wish_dir.normalized().dot(forward) > 0.6:
			speed *= SPRINT_SPEED
		else:
			sprinting = false
	if absf(lean) > 0.3:
		speed *= 0.75
	if aiming:
		speed *= Weapons.ADS_MOVE_SPEED
		sprinting = false
	var wish := wish_dir.limit_length(1.0)
	var target := Vector2(wish.x, wish.z) * speed * direction_factor(wish)
	var current := Vector2(velocity.x, velocity.z)
	# speed builds up and dies down over a moment instead of instantly
	var speeding_up := target.length() > current.length() - 0.05 and target.dot(current) >= 0.0
	var t := accel_time if speeding_up else stop_time
	var rate := speed / maxf(t, 0.01) * (1.0 if speeding_up else 1.4)
	current = current.move_toward(target, rate * delta)
	velocity.x = current.x
	velocity.z = current.y
	if is_on_floor():
		velocity.y = 0.0
		if _jump_requested:
			if prone:
				prone = false       # jump while prone = get up to a crouch
				crouching = true
			elif crouching:
				crouching = false   # jump while crouched = stand up
			elif not _try_vault():
				velocity.y = JUMP_VELOCITY
	else:
		velocity.y -= GRAVITY * delta
	_jump_requested = false
	move_and_slide()
	_footsteps(delta)

	_update_weapon(delta)


## PUBG-style vault: jumping in front of waist-high cover climbs over it (or onto it if it's deep).
func _try_vault() -> bool:
	var space := get_world_3d().direct_space_state
	var dir := wish_dir
	dir.y = 0.0
	if dir.length() < 0.3:
		dir = Vector3(0, 0, -1).rotated(Vector3.UP, aim_yaw)
	dir = dir.normalized()
	var feet := global_position
	# something solid in front at knee height?
	var q := PhysicsRayQueryParameters3D.create(feet + Vector3(0, 0.45, 0), feet + Vector3(0, 0.45, 0) + dir * 1.1, 1)
	var front := space.intersect_ray(q)
	if front.is_empty():
		return false
	# how high is its top?
	var probe: Vector3 = front.position + dir * 0.25
	q = PhysicsRayQueryParameters3D.create(probe + Vector3(0, 2.2, 0), Vector3(probe.x, feet.y + 0.2, probe.z), 1)
	var top := space.intersect_ray(q)
	if top.is_empty():
		return false
	var top_y: float = top.position.y - feet.y
	if top_y < 0.45 or top_y > 1.45:
		return false   # too low to bother, or too tall to climb
	# land on the far side if there's floor there, otherwise on top
	var far: Vector3 = front.position + dir * 1.5
	q = PhysicsRayQueryParameters3D.create(Vector3(far.x, feet.y + top_y + 0.3, far.z), Vector3(far.x, feet.y - 0.5, far.z), 1)
	var below := space.intersect_ray(q)
	var land: Vector3
	if not below.is_empty() and below.position.y < feet.y + 0.2:
		land = Vector3(far.x, feet.y, far.z)
	else:
		land = Vector3(probe.x, feet.y + top_y, probe.z) + dir * 0.3
	# room for the body where we land?
	var shape := PhysicsShapeQueryParameters3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = RADIUS * 0.9
	cap.height = HEIGHT
	shape.shape = cap
	shape.transform = Transform3D(Basis(), land + Vector3(0, HEIGHT / 2 + 0.05, 0))
	shape.collision_mask = 1
	if not space.intersect_shape(shape, 1).is_empty():
		return false
	vaulting = true
	_vault_t = 0.0
	_vault_from = feet
	_vault_to = land
	_vault_peak = feet.y + top_y + 0.15
	crouching = false
	aiming = false
	collision_mask = 0   # pass over the obstacle
	Sfx.play(_body_audio, Sfx.LAND, -6.0)
	noise_made.emit(self, Sfx.STEP_RANGE_RUN)
	return true


func _update_vault(delta: float) -> void:
	_vault_t += delta / VAULT_TIME
	var t := minf(_vault_t, 1.0)
	var pos := _vault_from.lerp(_vault_to, smoothstep(0.0, 1.0, t))
	# rise quickly onto the top, then drop down
	var up := sin(minf(t * 1.6, 1.0) * PI * 0.5)
	var down := smoothstep(0.62, 1.0, t)
	pos.y = lerpf(lerpf(_vault_from.y, _vault_peak, up), _vault_to.y, down)
	global_position = pos
	velocity = (_vault_to - _vault_from) / VAULT_TIME
	velocity.y = 0.0
	if t >= 1.0:
		vaulting = false
		collision_mask = 1
		velocity *= 0.6


## Footstep sounds that match the pace; sprinting is loud, crouch-walking nearly silent (like PUBG).
func _footsteps(delta: float) -> void:
	if not is_on_floor():
		_air_time += delta
		return
	if _air_time > 0.35:
		Sfx.play(_body_audio, Sfx.LAND, 0.0 if not is_player else -6.0)
		noise_made.emit(self, Sfx.STEP_RANGE_RUN)
	_air_time = 0.0
	var speed := Vector2(velocity.x, velocity.z).length()
	if speed < 0.8:
		_step_dist = 0.0
		return
	_step_dist += speed * delta
	var stride := 1.9 if sprinting else (1.5 if speed > 3.0 else 1.1)
	if _step_dist < stride:
		return
	_step_dist = 0.0
	_step_index = (_step_index + 1) % Sfx.STEPS.size()
	var hear := Sfx.STEP_RANGE_RUN
	var vol := -3.0
	if sprinting:
		hear = Sfx.STEP_RANGE_SPRINT
		vol = 1.0
	elif crouching or prone:
		hear = Sfx.STEP_RANGE_CROUCH
		vol = -16.0
	elif speed < 3.0:
		hear = Sfx.STEP_RANGE_WALK
		vol = -12.0
	_body_audio.max_distance = hear * 1.3
	Sfx.play(_body_audio, Sfx.STEPS[_step_index], vol - (5.0 if is_player else 0.0), 0.1)
	noise_made.emit(self, hear)


## 1.0 forwards, less sideways, least backwards (relative to where the soldier faces).
func direction_factor(wish: Vector3) -> float:
	if wish.length() < 0.01:
		return 1.0
	var local := Basis(Vector3.UP, aim_yaw).inverse() * wish.normalized()
	var forwardness := -local.z      # 1 forwards, 0 sideways, -1 backwards
	if forwardness >= 0.0:
		return lerpf(STRAFE_SPEED, 1.0, forwardness)
	return lerpf(STRAFE_SPEED, BACK_SPEED, -forwardness)


func _update_stance(delta: float) -> void:
	_stance = move_toward(_stance, 1.0 if crouching else 0.0, delta * 6.0)
	_prone_blend = move_toward(_prone_blend, 1.0 if prone else 0.0, delta * 3.0)
	if prone:
		lean_target = 0.0
	lean = move_toward(lean, clampf(lean_target, -1.0, 1.0), delta * 6.0)
	var h := current_height()
	_capsule.height = h
	_shape.position = Vector3(lean * LEAN_SHIFT * 0.5, h / 2, 0)
	_visual.rotation.z = -lean * LEAN_ANGLE


func _process(delta: float) -> void:
	if not alive:
		_dead_time += delta
		if _dead_time > 2.3:
			visible = false   # body disappears before the respawn
	if visible:
		var local_vel := _visual.global_basis.inverse() * velocity
		var reload_progress := 1.0 - reload_left / float(weapon("reload")) if reloading else -1.0
		_model.animate(delta, local_vel, (is_on_floor() and not vaulting) or not alive, _stance, sprinting,
			aim_pitch, reload_progress, not alive, _prone_blend)
	if _tracer_left > 0.0:
		_tracer_left -= delta
		if _tracer_left <= 0.0:
			_tracer.visible = false
			_flash.visible = false


func _update_weapon(delta: float) -> void:
	cooldown = maxf(0.0, cooldown - delta)
	_settle_recoil(delta)
	if _pump_at > 0.0 and GameClock.now >= _pump_at:
		_pump_at = -1.0
		Sfx.play(_gun_audio, Sfx.PUMP, -4.0)
	if switching_left > 0.0:
		switching_left -= delta
		return
	if reloading:
		_reload_audio()
		reload_left -= delta
		if reload_left <= 0.0:
			reloading = false
			ammo = mag_size()
			ammo_in[slot] = ammo
		return
	if trigger_held:
		sprinting = false   # shooting stops a sprint
	if trigger_held and cooldown <= 0.0:
		if ammo > 0:
			_fire()
		else:
			Sfx.play(_gun_audio, Sfx.EMPTY, -6.0)
			cooldown = 0.3
			start_reload()


func start_reload() -> void:
	if reloading or ammo >= mag_size() or not alive or switching_left > 0.0:
		return
	reloading = true
	reload_left = weapon("reload")
	_reload_sounds = 0


## Magazine out, magazine in, bolt: timed across the reload.
func _reload_audio() -> void:
	var progress := 1.0 - reload_left / float(weapon("reload"))
	var marks := [0.12, 0.55, 0.85]
	if _reload_sounds < 3 and progress >= marks[_reload_sounds]:
		var s: AudioStream = [Sfx.MAG_OUT, Sfx.MAG_IN, Sfx.BOLT][_reload_sounds]
		if weapon_id() == "shotgun":
			s = [Sfx.MAG_IN, Sfx.MAG_IN, Sfx.PUMP][_reload_sounds]
		Sfx.play(_body_audio, s, -8.0 if not is_player else -4.0)
		_reload_sounds += 1


## After a spray, part of the recoil kick settles back down on its own (like PUBG).
func _settle_recoil(delta: float) -> void:
	if GameClock.now - _last_shot_time < 0.12 or _recoil_debt <= 0.0:
		return
	var step := minf(_recoil_debt, delta * 4.0 * maxf(_recoil_debt, 0.02))
	aim_pitch -= step * Weapons.RECOIL_RECOVERY
	_recoil_debt -= step


func current_spread_deg() -> float:
	var horizontal_speed := Vector2(velocity.x, velocity.z).length()
	var spread: float = weapon("ads") if aiming else weapon("hip")
	spread += extra_spread_deg + float(weapon("move")) * clampf(horizontal_speed / move_speed, 0.0, 1.0)
	if crouching:
		spread *= 0.7
	spread *= lerpf(1.0, 0.45, _prone_blend)
	if not is_on_floor():
		spread += 3.0
	return spread


func _fire() -> void:
	ammo -= 1
	ammo_in[slot] = ammo
	cooldown = weapon("interval")
	if GameClock.now - _last_shot_time > 0.3:
		_burst = 0
	_burst += 1
	_last_shot_time = GameClock.now
	_model.kick()
	protected_until = 0.0  # shooting ends spawn protection

	var from := eye_position()
	var aim_dir: Vector3
	if aim_target_override is Vector3:
		aim_dir = (aim_target_override - from).normalized()
	else:
		aim_dir = aim_direction()
	var spread := deg_to_rad(current_spread_deg())
	var id := weapon_id()
	var end := from + aim_dir * float(weapon("range"))
	# shotguns fire several pellets; each one can hit, damage adds up per victim
	var hits := {}     # Soldier -> [damage, headshot]
	for p in int(weapon("pellets")):
		var dir := _apply_spread(aim_dir, spread)
		var to := from + dir * float(weapon("range"))
		var query := PhysicsRayQueryParameters3D.create(from, to, 1 | 2, [get_rid()])
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		var pellet_end := to
		if not hit.is_empty():
			pellet_end = hit.position
			var victim = hit.collider
			if victim is Soldier and victim.alive and victim.team != team:
				var headshot: bool = (hit.position.y - victim.global_position.y) >= victim.head_hit_height()
				var dmg := Weapons.damage_at(id, from.distance_to(hit.position)) * (float(weapon("head")) if headshot else 1.0)
				var prev: Array = hits.get(victim, [0.0, false])
				hits[victim] = [prev[0] + dmg, prev[1] or headshot]
		if p == 0:
			end = pellet_end
	for victim in hits:
		var killed: bool = victim.take_damage(hits[victim][0], self, hits[victim][1])
		hit_landed.emit(victim, killed, hits[victim][1])
	_kick_recoil()
	if weapon_id() == "shotgun":
		Sfx.play(_gun_audio, Sfx.SHOTGUN, 2.0, 0.04)
		_pump_at = GameClock.now + 0.35
	else:
		Sfx.play(_gun_audio, Sfx.RIFLE[randi() % Sfx.RIFLE.size()], 0.0, 0.05)
	_show_tracer(muzzle_position(), end)
	shot_fired.emit(self)


## Each shot kicks the aim up (and a little sideways); long sprays climb harder.
## The player has to pull down to stay on target, like PUBG.
func _kick_recoil() -> void:
	var up: float = weapon("recoil_up") * (1.0 + float(weapon("recoil_ramp")) * minf(_burst, 20))
	if crouching:
		up *= 0.7
	up *= lerpf(1.0, 0.5, _prone_blend)
	if aiming:
		up *= 0.85
	var kick := deg_to_rad(up)
	aim_pitch = minf(aim_pitch + kick, deg_to_rad(80.0))
	aim_yaw += deg_to_rad(randf_range(-1.0, 1.0) * float(weapon("recoil_side")))
	_recoil_debt += kick


func _apply_spread(dir: Vector3, max_angle: float) -> Vector3:
	if max_angle <= 0.0:
		return dir
	var side := dir.cross(Vector3.UP)
	if side.length_squared() < 0.0001:
		side = Vector3.RIGHT
	side = side.normalized()
	var up := side.cross(dir).normalized()
	# random point in a disc, so most shots land near the centre
	var r := max_angle * sqrt(randf())
	var a := randf() * TAU
	return dir.rotated(side, r * sin(a)).rotated(up, r * cos(a)).normalized()


func _show_tracer(from: Vector3, to: Vector3) -> void:
	var length := from.distance_to(to)
	if length < 0.3:
		return
	var mid := (from + to) / 2
	_tracer.global_transform = Transform3D(Basis.looking_at(to - from, Vector3.UP), mid)
	_tracer.scale = Vector3(1, 1, length)
	_tracer.visible = true
	_flash.visible = true
	_tracer_left = 0.04


## Returns true if this hit killed the soldier.
func take_damage(amount: float, attacker: Soldier, headshot := false) -> bool:
	if not alive or is_protected():
		return false
	health -= amount
	last_attacker = attacker
	last_hurt_time = _now()
	damaged.emit(amount, attacker)
	if health <= 0.0:
		_die(attacker, headshot)
		return true
	return false


func _die(killer: Soldier, headshot: bool) -> void:
	alive = false
	health = 0.0
	trigger_held = false
	wish_dir = Vector3.ZERO
	velocity = Vector3.ZERO
	_dead_time = 0.0
	collision_layer = 0
	died.emit(self, killer, headshot)


func respawn(pos: Vector3, yaw: float) -> void:
	global_position = pos
	aim_yaw = yaw
	aim_pitch = 0.0
	rotation.y = yaw
	velocity = Vector3.ZERO
	health = MAX_HEALTH
	slot = 0
	_model.set_weapon("rifle")
	ammo_in = [int(Weapons.stat(Weapons.SLOTS[0], "mag")), int(Weapons.stat(Weapons.SLOTS[1], "mag"))]
	ammo = ammo_in[0]
	aiming = false
	switching_left = 0.0
	_recoil_debt = 0.0
	reloading = false
	cooldown = 0.0
	alive = true
	visible = true
	collision_layer = 2
	last_attacker = null
	crouching = false
	prone = false
	vaulting = false
	collision_mask = 1
	sprinting = false
	lean_target = 0.0
	lean = 0.0
	_stance = 0.0
	_prone_blend = 0.0
	_update_stance(0.0)
	_visual.rotation.y = 0.0
	_model.reset()
	protected_until = _now() + SPAWN_PROTECTION
