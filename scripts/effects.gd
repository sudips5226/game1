class_name Effects
extends Node3D
## Visual effects in the world, pooled so they stay cheap on a phone:
## - bullet impacts: sparks off metal, dust off concrete and wood, a puff when a soldier is hit,
##   and bullet holes left on walls, crates and the floor
## - grenade explosions (fireball, smoke, a flash of light) and flashbang pops
## - smoke grenade clouds, which also block line of sight for bots and aim assist (see Los)

## The scene's effects node (one per match).
static var instance: Effects
## Active smoke clouds: [centre, radius, time it clears] (GameClock time).
static var smokes: Array = []

## An explosion or flash happened: cameras nearby shake.
signal shockwave(pos: Vector3, power: float)

const BURSTS := 24
const HOLES := 70
const SMOKE_RADIUS := 3.6
const SMOKE_TIME := 16.0

const SURFACE_COLORS := {
	"metal": Color(1.0, 0.78, 0.4),
	"wood": Color(0.52, 0.4, 0.27),
	"concrete": Color(0.62, 0.62, 0.6),
	"flesh": Color(0.5, 0.04, 0.04),
}

var _bursts: Array[CPUParticles3D] = []
var _next_burst := 0
var _holes: Array[MeshInstance3D] = []
var _next_hole := 0
var _fire: Array[CPUParticles3D] = []
var _smoke_puffs: Array[CPUParticles3D] = []
var _lights: Array[OmniLight3D] = []
var _next_big := 0
var _clouds: Array = []          # [node, end time, puffs]


func _ready() -> void:
	instance = self
	smokes.clear()
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.set_color(1, Color(1, 1, 1, 0))
	for i in BURSTS:
		var p := _make_emitter(10, 0.35, 0.05, fade)
		_bursts.append(p)
	var hole_mesh := QuadMesh.new()
	hole_mesh.size = Vector2(0.09, 0.09)
	var hole_mat := StandardMaterial3D.new()
	hole_mat.albedo_color = Color(0.05, 0.05, 0.05, 0.85)
	hole_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hole_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hole_mesh.material = hole_mat
	for i in HOLES:
		var h := MeshInstance3D.new()
		h.mesh = hole_mesh
		h.visible = false
		h.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		h.top_level = true
		add_child(h)
		_holes.append(h)
	for i in 3:
		var f := _make_emitter(26, 0.45, 0.6, fade)
		f.initial_velocity_min = 3.0
		f.initial_velocity_max = 7.0
		f.gravity = Vector3(0, 2.0, 0)
		f.spread = 180.0
		f.damping_min = 6.0
		f.damping_max = 9.0
		_fire.append(f)
		var s := _make_emitter(18, 1.8, 1.1, fade)
		s.initial_velocity_min = 1.0
		s.initial_velocity_max = 3.0
		s.gravity = Vector3(0, 0.8, 0)
		s.spread = 180.0
		s.damping_min = 1.5
		s.damping_max = 2.5
		_smoke_puffs.append(s)
		var l := OmniLight3D.new()
		l.omni_range = 9.0
		l.light_energy = 0.0
		l.visible = false
		l.top_level = true
		add_child(l)
		_lights.append(l)


func _exit_tree() -> void:
	if instance == self:
		instance = null
	smokes.clear()


func _make_emitter(amount: int, lifetime: float, size: float, fade: Gradient) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.one_shot = true
	p.amount = amount
	p.lifetime = lifetime
	p.explosiveness = 1.0
	p.local_coords = false
	p.top_level = true
	p.direction = Vector3(0, 0, 1)
	p.spread = 35.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 6.0
	p.gravity = Vector3(0, -9.8, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.2
	p.color_ramp = fade
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	quad.material = mat
	p.mesh = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p


## Where a bullet hit something. surface: "metal", "wood", "concrete" or "flesh".
func bullet_impact(pos: Vector3, normal: Vector3, surface: String) -> void:
	var p := _bursts[_next_burst]
	_next_burst = (_next_burst + 1) % _bursts.size()
	var n := normal if normal.length() > 0.1 else Vector3.UP
	p.global_position = pos + n * 0.03
	p.direction = Vector3(0, 0, 1)
	p.global_basis = _facing(n)
	p.color = SURFACE_COLORS.get(surface, SURFACE_COLORS.concrete)
	match surface:
		"metal":      # quick bright sparks
			p.amount = 8
			p.lifetime = 0.22
			p.initial_velocity_min = 3.0
			p.initial_velocity_max = 8.0
			p.gravity = Vector3(0, -12, 0)
			p.scale_amount_min = 0.3
			p.scale_amount_max = 0.7
		"flesh":
			p.amount = 8
			p.lifetime = 0.3
			p.initial_velocity_min = 0.8
			p.initial_velocity_max = 2.0
			p.gravity = Vector3(0, -3, 0)
			p.scale_amount_min = 1.0
			p.scale_amount_max = 2.0
		_:            # dust and chips
			p.amount = 10
			p.lifetime = 0.5
			p.initial_velocity_min = 1.0
			p.initial_velocity_max = 3.5
			p.gravity = Vector3(0, -4, 0)
			p.scale_amount_min = 0.8
			p.scale_amount_max = 1.8
	p.restart()
	if surface != "flesh":
		_bullet_hole(pos, n)


func _bullet_hole(pos: Vector3, normal: Vector3) -> void:
	var h := _holes[_next_hole]
	_next_hole = (_next_hole + 1) % _holes.size()
	h.global_transform = Transform3D(_facing(normal), pos + normal * 0.012)
	h.rotate_object_local(Vector3.BACK, randf() * TAU)
	h.visible = true


## A basis whose +Z points along n (QuadMesh faces +Z).
static func _facing(n: Vector3) -> Basis:
	var up := Vector3.UP if absf(n.normalized().y) < 0.9 else Vector3.FORWARD
	return Basis.looking_at(-n, up)


## Frag grenade going off.
func explosion(pos: Vector3) -> void:
	var i := _next_big
	_next_big = (_next_big + 1) % _fire.size()
	var f := _fire[i]
	f.global_position = pos + Vector3(0, 0.3, 0)
	f.color = Color(1.0, 0.62, 0.22)
	f.restart()
	var s := _smoke_puffs[i]
	s.global_position = pos + Vector3(0, 0.5, 0)
	s.color = Color(0.28, 0.27, 0.26)
	s.restart()
	_flash_light(i, pos, Color(1.0, 0.7, 0.35), 6.0)
	shockwave.emit(pos, 1.0)


## Flashbang going off: a blinding white pop.
func flash_pop(pos: Vector3) -> void:
	var i := _next_big
	_next_big = (_next_big + 1) % _fire.size()
	var f := _fire[i]
	f.global_position = pos + Vector3(0, 0.2, 0)
	f.color = Color(1, 1, 0.95)
	f.restart()
	_flash_light(i, pos, Color(1, 1, 1), 10.0)
	shockwave.emit(pos, 0.4)


func _flash_light(i: int, pos: Vector3, color: Color, energy: float) -> void:
	var l := _lights[i]
	l.global_position = pos + Vector3(0, 1.0, 0)
	l.light_color = color
	l.light_energy = energy
	l.visible = true
	var tw := create_tween()
	tw.tween_property(l, "light_energy", 0.0, 0.35)
	tw.tween_callback(func(): l.visible = false)


## A smoke grenade cloud that hides everything inside and behind it for a while.
func smoke_cloud(pos: Vector3) -> void:
	var root := Node3D.new()
	root.top_level = true
	add_child(root)
	root.global_position = pos
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.78, 0.79, 0.8, 0.0)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED     # still foggy from inside the cloud
	var puffs: Array = []
	for k in 11:
		var sphere := SphereMesh.new()
		var r := randf_range(1.3, 2.0)
		sphere.radius = r
		sphere.height = r * 2.0
		sphere.radial_segments = 12
		sphere.rings = 6
		sphere.material = mat
		var mi := MeshInstance3D.new()
		mi.mesh = sphere
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var a := randf() * TAU
		var d := randf_range(0.0, SMOKE_RADIUS - 1.4)
		mi.position = Vector3(cos(a) * d, randf_range(0.8, 2.3), sin(a) * d)
		mi.scale = Vector3.ONE * 0.2
		root.add_child(mi)
		puffs.append(mi)
	var end := GameClock.now + SMOKE_TIME
	_clouds.append([root, end, puffs, mat, GameClock.now])
	smokes.append([pos + Vector3(0, 1.2, 0), SMOKE_RADIUS, end])


func _process(_delta: float) -> void:
	var now := GameClock.now
	for c in _clouds:
		var age: float = now - c[4]
		var left: float = c[1] - now
		var grow := clampf(age / 1.6, 0.0, 1.0)
		var alpha := 0.93 * grow * clampf(left / 2.5, 0.0, 1.0)
		var mat: StandardMaterial3D = c[3]
		mat.albedo_color.a = alpha
		for mi in c[2]:
			mi.scale = Vector3.ONE * lerpf(0.2, 1.0, ease(grow, 0.4))
	for c in _clouds.filter(func(c): return c[1] <= now):
		c[0].queue_free()
	_clouds = _clouds.filter(func(c): return c[1] > now)
	smokes = smokes.filter(func(s): return s[2] > now)


## Does the line from a to b pass through a smoke cloud?
static func smoke_blocks(a: Vector3, b: Vector3) -> bool:
	for s in smokes:
		var c: Vector3 = s[0]
		var r: float = s[1] * 0.85
		var ab := b - a
		var len2 := ab.length_squared()
		var t := 0.0 if len2 < 0.0001 else clampf((c - a).dot(ab) / len2, 0.0, 1.0)
		if (a + ab * t).distance_to(c) < r:
			return true
	return false
