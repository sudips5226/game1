class_name Soldier
extends CharacterBody3D
## One soldier: body, health and rifle. It does nothing on its own:
## a PlayerController (touch / keyboard) or a BotBrain (AI) drives it by setting
## wish_dir, aim_yaw, aim_pitch and trigger_held.

signal died(victim: Soldier, killer: Soldier, headshot: bool)
signal damaged(amount: float, attacker: Soldier)
signal hit_landed(victim: Soldier, killed: bool, headshot: bool)
signal shot_fired(soldier: Soldier)

const TEAM_COLORS := [Color(0.20, 0.50, 0.95), Color(0.95, 0.50, 0.15)]
const MAX_HEALTH := 100.0
const EYE_HEIGHT := 1.55
const CHEST_HEIGHT := 1.15
const HEAD_HIT_Y := 1.42        # a hit above this height (from the feet) is a headshot
const RADIUS := 0.4
const HEIGHT := 1.8
const GRAVITY := 20.0
const ACCEL := 40.0
const SPAWN_PROTECTION := 1.5

# Rifle
const MAG_SIZE := 30
const FIRE_INTERVAL := 0.1
const RELOAD_TIME := 1.8
const BODY_DAMAGE := 20.0
const HEAD_MULTIPLIER := 2.0
const RANGE := 80.0
const BASE_SPREAD_DEG := 0.6
const MOVING_SPREAD_DEG := 1.6

var team := 0
var display_name := "Soldier"
var is_player := false
var health := MAX_HEALTH
var alive := true
var move_speed := 5.0
var extra_spread_deg := 0.0     # bots shoot a bit wider than the player

# Set by the controller every physics frame
var wish_dir := Vector3.ZERO    # world space, length 0..1
var aim_yaw := 0.0              # radians, 0 = facing -z
var aim_pitch := 0.0            # radians, positive = up
var trigger_held := false
## Where the controller wants bullets to go. If unset, shoots straight along the aim.
var aim_target_override = null

var ammo := MAG_SIZE
var reloading := false
var reload_left := 0.0
var cooldown := 0.0
var protected_until := 0.0
var last_attacker: Soldier = null
var last_hurt_time := -100.0

var _body_mesh: MeshInstance3D
var _tracer: MeshInstance3D
var _tracer_left := 0.0
var _flash: MeshInstance3D


func setup(p_team: int, p_name: String) -> void:
	team = p_team
	display_name = p_name
	collision_layer = 2
	collision_mask = 1
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = RADIUS
	capsule.height = HEIGHT
	shape.shape = capsule
	shape.position.y = HEIGHT / 2
	add_child(shape)
	_build_visuals()
	# not in the match until the first spawn
	alive = false
	visible = false
	collision_layer = 0


func _build_visuals() -> void:
	var color: Color = TEAM_COLORS[team]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.12, 0.12, 0.13)

	var body := CapsuleMesh.new()
	body.radius = RADIUS
	body.height = 1.4
	body.material = mat
	_body_mesh = MeshInstance3D.new()
	_body_mesh.mesh = body
	_body_mesh.position.y = 0.7
	add_child(_body_mesh)

	var head := SphereMesh.new()
	head.radius = 0.2
	head.height = 0.4
	head.material = mat
	var head_mi := MeshInstance3D.new()
	head_mi.mesh = head
	head_mi.position.y = 1.6
	add_child(head_mi)

	var visor := BoxMesh.new()
	visor.size = Vector3(0.3, 0.08, 0.1)
	visor.material = dark
	var visor_mi := MeshInstance3D.new()
	visor_mi.mesh = visor
	visor_mi.position = Vector3(0, 1.63, -0.17)
	add_child(visor_mi)

	var gun := BoxMesh.new()
	gun.size = Vector3(0.08, 0.1, 0.7)
	gun.material = dark
	var gun_mi := MeshInstance3D.new()
	gun_mi.mesh = gun
	gun_mi.position = Vector3(0.22, 1.25, -0.4)
	add_child(gun_mi)

	var flash_mesh := SphereMesh.new()
	flash_mesh.radius = 0.09
	flash_mesh.height = 0.18
	var flash_mat := StandardMaterial3D.new()
	flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_mat.albedo_color = Color(1.0, 0.85, 0.4)
	flash_mesh.material = flash_mat
	_flash = MeshInstance3D.new()
	_flash.mesh = flash_mesh
	_flash.position = Vector3(0.22, 1.25, -0.8)
	_flash.visible = false
	_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_flash)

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


func eye_position() -> Vector3:
	return global_position + Vector3(0, EYE_HEIGHT, 0)


func chest_position() -> Vector3:
	return global_position + Vector3(0, CHEST_HEIGHT, 0)


func muzzle_position() -> Vector3:
	return global_position + global_basis * Vector3(0.22, 1.25, -0.8)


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

	var target_vel := wish_dir.limit_length(1.0) * move_speed
	velocity.x = move_toward(velocity.x, target_vel.x, ACCEL * delta)
	velocity.z = move_toward(velocity.z, target_vel.z, ACCEL * delta)
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()

	_update_weapon(delta)


func _process(delta: float) -> void:
	if _tracer_left > 0.0:
		_tracer_left -= delta
		if _tracer_left <= 0.0:
			_tracer.visible = false
			_flash.visible = false


func _update_weapon(delta: float) -> void:
	cooldown = maxf(0.0, cooldown - delta)
	if reloading:
		reload_left -= delta
		if reload_left <= 0.0:
			reloading = false
			ammo = MAG_SIZE
		return
	if trigger_held and cooldown <= 0.0:
		if ammo > 0:
			_fire()
		else:
			start_reload()


func start_reload() -> void:
	if reloading or ammo == MAG_SIZE or not alive:
		return
	reloading = true
	reload_left = RELOAD_TIME


func _fire() -> void:
	ammo -= 1
	cooldown = FIRE_INTERVAL
	protected_until = 0.0  # shooting ends spawn protection

	var from := eye_position()
	var dir: Vector3
	if aim_target_override is Vector3:
		dir = (aim_target_override - from).normalized()
	else:
		dir = aim_direction()
	var horizontal_speed := Vector2(velocity.x, velocity.z).length()
	var spread := BASE_SPREAD_DEG + extra_spread_deg + MOVING_SPREAD_DEG * clampf(horizontal_speed / move_speed, 0.0, 1.0)
	dir = _apply_spread(dir, deg_to_rad(spread))

	var to := from + dir * RANGE
	var query := PhysicsRayQueryParameters3D.create(from, to, 1 | 2, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var end := to
	if not hit.is_empty():
		end = hit.position
		var victim = hit.collider
		if victim is Soldier and victim.alive and victim.team != team:
			var headshot: bool = (hit.position.y - victim.global_position.y) >= HEAD_HIT_Y
			var dmg := BODY_DAMAGE * (HEAD_MULTIPLIER if headshot else 1.0)
			var killed: bool = victim.take_damage(dmg, self, headshot)
			hit_landed.emit(victim, killed, headshot)
	_show_tracer(muzzle_position(), end)
	shot_fired.emit(self)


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
	visible = false
	collision_layer = 0
	died.emit(self, killer, headshot)


func respawn(pos: Vector3, yaw: float) -> void:
	global_position = pos
	aim_yaw = yaw
	aim_pitch = 0.0
	rotation.y = yaw
	velocity = Vector3.ZERO
	health = MAX_HEALTH
	ammo = MAG_SIZE
	reloading = false
	cooldown = 0.0
	alive = true
	visible = true
	collision_layer = 2
	last_attacker = null
	protected_until = _now() + SPAWN_PROTECTION
