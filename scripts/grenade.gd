class_name Grenade
extends RigidBody3D
## A thrown grenade:
## - frag: explodes after its fuse and hurts everyone nearby who isn't behind cover (you too!)
## - smoke: a thick cloud that hides you; bots can't see through it either
## - flash: blinds anyone close who can see it, more if they're looking at it
## Frags start their fuse when you pull the pin (hold the button), like PUBG, so you can cook them.

const KINDS := ["frag", "smoke", "flash"]
const LABELS := {"frag": "FRAG", "smoke": "SMOKE", "flash": "FLASH"}
const FUSE := {"frag": 3.5, "smoke": 1.8, "flash": 1.6}
const START_COUNT := {"frag": 2, "smoke": 1, "flash": 1}
const THROW_SPEED := 15.0
const THROW_UP := 3.0
const MAX_SPEED := 20.0
const FRAG_RADIUS := 7.0
const FRAG_DAMAGE := 180.0
const FLASH_RANGE := 20.0
const GRAVITY := 9.8
const COLORS := {"frag": Color(0.25, 0.3, 0.18), "smoke": Color(0.55, 0.57, 0.6), "flash": Color(0.12, 0.12, 0.13)}

## Live frags, so bots can run away from them.
static var live: Array = []
## Called with (kind, position, thrower) when a grenade goes off; the network code listens.
static var on_detonate: Callable

var kind := "frag"
var thrower: Soldier
var fuse_left := 3.5
var net_id := -1
## A copy on a joining phone: it flies the same way, but the host decides when and where it goes off.
var visual_only := false
var _last_bounce := -1.0


## Creates and launches a grenade. Returns it.
static func spawn(parent: Node, p_kind: String, pos: Vector3, vel: Vector3, fuse: float, p_thrower: Soldier,
		p_visual_only := false) -> Grenade:
	var g := Grenade.new()
	g.kind = p_kind
	g.thrower = p_thrower
	g.fuse_left = fuse
	g.visual_only = p_visual_only
	parent.add_child(g)
	g.global_position = pos
	g.linear_velocity = vel
	g.angular_velocity = Vector3(randf_range(-8, 8), randf_range(-8, 8), randf_range(-8, 8))
	return g


func _ready() -> void:
	collision_layer = 0
	collision_mask = 1
	mass = 0.4
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 2
	# no air drag, so it flies exactly along the arc shown on screen
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 3.0
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.35
	pm.friction = 0.7
	physics_material_override = pm
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.07
	shape.shape = sphere
	add_child(shape)
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.055
	mesh.height = 0.16
	var mat := StandardMaterial3D.new()
	mat.albedo_color = COLORS[kind]
	mat.roughness = 0.7
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	add_child(mi)
	body_entered.connect(_on_bounce)
	if kind == "frag":
		live.append(self)


func _exit_tree() -> void:
	live.erase(self)


func _on_bounce(_body: Node) -> void:
	if linear_velocity.length() > 1.5 and GameClock.now - _last_bounce > 0.15:
		_last_bounce = GameClock.now
		Sfx.play_at(get_parent(), global_position, Sfx.BOUNCE, -8.0, 18.0)


func _physics_process(delta: float) -> void:
	fuse_left -= delta
	if global_position.y < -20.0:
		queue_free()
		return
	if fuse_left <= 0.0:
		if visual_only:
			# the host says when it goes off; if that message never comes, just disappear
			if fuse_left < -1.5:
				queue_free()
			return
		var pos := global_position
		var parent := get_parent()
		queue_free()
		detonate(parent, kind, pos, thrower, true)
		if on_detonate.is_valid():
			on_detonate.call(kind, pos, thrower, net_id)


## Effects (and, when apply is true, damage) of a grenade going off at pos.
## Runs on every phone in a multiplayer match; only the host applies damage.
static func detonate(parent: Node, p_kind: String, pos: Vector3, p_thrower: Soldier, apply: bool) -> void:
	var fx := Effects.instance
	match p_kind:
		"frag":
			if fx:
				fx.explosion(pos)
			Sfx.play_at(parent, pos, Sfx.EXPLOSION, 6.0, 90.0)
			if apply:
				_frag_damage(parent, pos, p_thrower)
		"smoke":
			if fx:
				fx.smoke_cloud(pos)
			Sfx.play_at(parent, pos, Sfx.SMOKE, -2.0, 30.0)
		"flash":
			if fx:
				fx.flash_pop(pos)
			Sfx.play_at(parent, pos, Sfx.FLASHBANG, 4.0, 70.0)
			for s in _soldiers(parent):
				if s.alive and s.simulated_here():
					s.apply_flash(pos)


static func _soldiers(parent: Node) -> Array:
	var out: Array = []
	for n in parent.get_children():
		if n is Soldier:
			out.append(n)
	return out


static func _frag_damage(parent: Node, pos: Vector3, p_thrower: Soldier) -> void:
	var origin := pos + Vector3(0, 0.35, 0)
	for s in _soldiers(parent):
		if not s.alive:
			continue
		if p_thrower and s != p_thrower and s.team == p_thrower.team:
			continue   # no friendly fire, but your own frag can still get you
		var d := origin.distance_to(s.chest_position())
		if d > FRAG_RADIUS:
			continue
		# blocked by cover unless some part of the body is exposed
		if not (Los.solid_clear(origin, s.chest_position()) or Los.solid_clear(origin, s.eye_position())
				or Los.solid_clear(origin, s.global_position + Vector3(0, 0.3, 0))):
			continue
		var dmg := FRAG_DAMAGE * pow(1.0 - d / FRAG_RADIUS, 1.5)
		if dmg < 1.0:
			continue
		var killed: bool = s.take_damage(dmg, p_thrower, false, "frag")
		if p_thrower and s != p_thrower:
			p_thrower.hit_landed.emit(s, killed, false)


## The launch velocity for throwing along dir (dir doesn't need to be normalised).
static func throw_velocity(dir: Vector3) -> Vector3:
	return dir.normalized() * THROW_SPEED + Vector3.UP * THROW_UP


## A launch velocity that lands the grenade at target (used by bots).
static func velocity_to_hit(from: Vector3, target: Vector3) -> Vector3:
	var flat := Vector2(target.x - from.x, target.z - from.z).length()
	var t := clampf(flat / 11.0, 0.45, 1.6)
	var v := (target - from) / t
	v.y += 0.5 * GRAVITY * t
	return v.limit_length(MAX_SPEED)


## Where a grenade thrown with this velocity flies, up to the first thing it hits.
## Used to draw the throwing arc on screen.
static func predict_arc(space: PhysicsDirectSpaceState3D, from: Vector3, vel: Vector3, steps := 45, dt := 0.045) -> PackedVector3Array:
	var pts := PackedVector3Array()
	var p := from
	var v := vel
	pts.append(p)
	for i in steps:
		var next := p + v * dt
		v.y -= GRAVITY * dt
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p, next, 1))
		if not hit.is_empty():
			pts.append(hit.position)
			break
		pts.append(next)
		p = next
	return pts
