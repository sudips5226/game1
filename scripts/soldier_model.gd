class_name SoldierModel
extends Node3D
## A low-poly soldier built from boxes, animated in code (no animation files needed):
## legs walk and run with the actual speed and direction, the body bobs and leans,
## crouching bends the knees, the rifle kicks when firing and dips when reloading,
## and the soldier falls over when killed.
##
## Feet are at y = 0 and the soldier faces -z.

const HIP_HEIGHT := 0.92
const CROUCH_HIP := 0.56
const THIGH := 0.44
const SHIN := 0.44

const UNIFORM := Color(0.33, 0.35, 0.27)
const PANTS := Color(0.27, 0.28, 0.23)
const SKIN := Color(0.80, 0.62, 0.48)
const DARK := Color(0.13, 0.13, 0.14)
const BOOT := Color(0.18, 0.16, 0.14)

var hips: Node3D
var spine: Node3D
var head: Node3D
var gun: Node3D
var muzzle: Node3D
var flash: MeshInstance3D
var legs := []       # [{thigh, shin}] left, right
var arms := []       # [{shoulder, elbow}] left, right

var _phase := 0.0
var _kick := 0.0
var _time := 0.0
var _death := 0.0    # 0 alive .. 1 lying on the ground
var _materials := {}


func build(team_color: Color) -> void:
	_materials["team"] = _mat(team_color)
	_materials["team_dark"] = _mat(team_color.darkened(0.35))
	_materials["uniform"] = _mat(UNIFORM)
	_materials["pants"] = _mat(PANTS)
	_materials["skin"] = _mat(SKIN)
	_materials["dark"] = _mat(DARK)
	_materials["boot"] = _mat(BOOT)

	hips = _joint(self, Vector3(0, HIP_HEIGHT, 0))
	_box(hips, Vector3(0.34, 0.16, 0.2), Vector3.ZERO, "pants")

	# legs
	for side in [-1.0, 1.0]:
		var thigh := _joint(hips, Vector3(0.11 * side, -0.04, 0))
		_box(thigh, Vector3(0.15, THIGH, 0.16), Vector3(0, -THIGH / 2, 0), "pants")
		var shin := _joint(thigh, Vector3(0, -THIGH, 0))
		_box(shin, Vector3(0.13, SHIN, 0.14), Vector3(0, -SHIN / 2, 0), "pants")
		_box(shin, Vector3(0.15, 0.09, 0.27), Vector3(0, -SHIN - 0.02, -0.05), "boot")
		_box(thigh, Vector3(0.16, 0.12, 0.17), Vector3(0, -THIGH + 0.04, 0), "dark")  # knee pad
		legs.append({"thigh": thigh, "shin": shin})

	# upper body
	spine = _joint(hips, Vector3(0, 0.08, 0))
	_box(spine, Vector3(0.38, 0.52, 0.22), Vector3(0, 0.26, 0), "uniform")
	_box(spine, Vector3(0.43, 0.38, 0.28), Vector3(0, 0.29, 0), "team")          # plate carrier
	_box(spine, Vector3(0.30, 0.12, 0.06), Vector3(0, 0.2, -0.16), "team_dark")  # pouches
	_box(spine, Vector3(0.3, 0.3, 0.12), Vector3(0, 0.3, 0.17), "dark")          # backpack

	head = _joint(spine, Vector3(0, 0.56, 0))
	_box(head, Vector3(0.19, 0.22, 0.21), Vector3(0, 0.11, 0), "skin")
	_box(head, Vector3(0.25, 0.12, 0.27), Vector3(0, 0.22, 0.01), "team_dark")  # helmet
	_box(head, Vector3(0.2, 0.05, 0.03), Vector3(0, 0.13, -0.11), "dark")       # goggles

	# arms, posed holding the rifle
	for side in [-1.0, 1.0]:
		var shoulder := _joint(spine, Vector3(0.25 * side, 0.47, 0))
		_box(shoulder, Vector3(0.11, 0.3, 0.11), Vector3(0, -0.15, 0), "uniform")
		var elbow := _joint(shoulder, Vector3(0, -0.3, 0))
		_box(elbow, Vector3(0.095, 0.28, 0.095), Vector3(0, -0.14, 0), "uniform")
		_box(elbow, Vector3(0.09, 0.08, 0.1), Vector3(0, -0.3, 0), "dark")  # glove
		arms.append({"shoulder": shoulder, "elbow": elbow})

	# rifle
	gun = _joint(spine, Vector3(0.1, 0.32, -0.3))
	_box(gun, Vector3(0.07, 0.11, 0.62), Vector3(0, 0, -0.05), "dark")    # body
	_box(gun, Vector3(0.05, 0.05, 0.3), Vector3(0, 0.01, -0.5), "dark")   # barrel
	_box(gun, Vector3(0.06, 0.16, 0.08), Vector3(0, -0.12, -0.08), "dark")  # magazine
	_box(gun, Vector3(0.06, 0.1, 0.2), Vector3(0, -0.02, 0.32), "dark")   # stock
	_box(gun, Vector3(0.04, 0.05, 0.12), Vector3(0, 0.09, -0.02), "dark") # sight
	muzzle = _joint(gun, Vector3(0, 0.01, -0.68))

	var flash_mesh := SphereMesh.new()
	flash_mesh.radius = 0.09
	flash_mesh.height = 0.18
	var flash_mat := StandardMaterial3D.new()
	flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_mat.albedo_color = Color(1.0, 0.85, 0.4)
	flash_mesh.material = flash_mat
	flash = MeshInstance3D.new()
	flash.mesh = flash_mesh
	flash.visible = false
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	muzzle.add_child(flash)


func reset() -> void:
	_death = 0.0
	_kick = 0.0
	rotation.x = 0.0
	position = Vector3.ZERO


func kick() -> void:
	_kick = minf(_kick + 0.07, 0.2)


## Called every frame by the soldier.
## local_vel: velocity in this model's frame. crouch: 0..1. reload: -1 when not reloading, else 0..1.
func animate(delta: float, local_vel: Vector3, on_floor: bool, crouch: float, sprinting: bool,
		aim_pitch: float, reload: float, dead: bool, prone := 0.0) -> void:
	_time += delta
	if dead:
		_death = minf(1.0, _death + delta * 3.0)
		rotation.x = ease(_death, 0.5) * PI * 0.47     # fall onto the back
		position.y = sin(_death * PI) * 0.15
		return

	var flat := Vector2(local_vel.x, local_vel.z)
	var speed := flat.length()
	var move := clampf(speed / 5.0, 0.0, 1.5)
	var fwd := -local_vel.z / speed if speed > 0.1 else 0.0
	var side := local_vel.x / speed if speed > 0.1 else 0.0
	var stride := 1.5 if not sprinting else 2.1
	_phase = fmod(_phase + delta * speed / stride * PI, TAU)
	var amp := 0.5 if not sprinting else 0.75

	# legs
	for i in 2:
		var p := _phase + (0.0 if i == 0 else PI)
		var s := sin(p) * amp * minf(move, 1.0)
		var thigh: Node3D = legs[i].thigh
		var shin: Node3D = legs[i].shin
		var lift := (1.0 - cos(p)) * 0.5 * minf(move, 1.0)  # knee bends as the leg swings through
		var thigh_x := s * fwd
		var shin_x := -lift * (0.9 if not sprinting else 1.3)
		var thigh_z := s * side * 0.45
		# crouch: knees bent, hips low
		thigh_x = lerpf(thigh_x, 1.25 + s * 0.3 * fwd, crouch)
		shin_x = lerpf(shin_x, -2.0 + shin_x * 0.3, crouch)
		if not on_floor:
			thigh_x = 0.7 if i == 0 else 0.3
			shin_x = -1.1 if i == 0 else -0.7
		thigh.rotation = Vector3(thigh_x, 0, thigh_z)
		shin.rotation.x = shin_x

	# body: bob with each step, lean into movement, follow the aim a little
	var bob := absf(sin(_phase)) * 0.045 * minf(move, 1.0)
	hips.position.y = lerpf(HIP_HEIGHT, CROUCH_HIP, crouch) + bob
	hips.rotation.y = sin(_phase) * 0.08 * minf(move, 1.0)
	var lean_fwd := -0.08 * move * fwd - (0.18 if sprinting else 0.0) - 0.22 * crouch
	var breathe := sin(_time * 1.7) * 0.012
	_kick = move_toward(_kick, 0.0, delta * 1.2)
	var pitch_follow := 0.0 if sprinting else aim_pitch * 0.45
	spine.rotation = Vector3(lean_fwd + breathe + _kick + pitch_follow, -hips.rotation.y, 0)
	head.rotation.x = (0.0 if sprinting else aim_pitch * 0.4) - lean_fwd * 0.6

	# rifle and arms: aiming pose, lowered when sprinting, dipped while reloading
	var gun_x := -0.55 if sprinting else 0.0
	var gun_z := 0.0
	if reload >= 0.0:
		var r := sin(reload * PI)
		gun_x = -0.5 * r
		gun_z = 0.5 * r
	gun.rotation = gun.rotation.lerp(Vector3(gun_x, 0, gun_z), minf(1.0, delta * 12.0))
	var right: Dictionary = arms[1]
	var left: Dictionary = arms[0]
	var lower := gun.rotation.x  # arms follow the rifle down
	right.shoulder.rotation = Vector3(1.05 + lower, 0, -0.15)
	right.elbow.rotation = Vector3(0.95, 0, 0)
	left.shoulder.rotation = Vector3(1.35 + lower, 0, 0.45)
	left.elbow.rotation = Vector3(0.35 + (sin(reload * PI) * 0.9 if reload >= 0.0 else 0.0), 0, 0)

	# prone: lie on the belly with the hips over the feet position, head up, rifle forward
	rotation.x = -1.42 * prone
	position = Vector3(0, 0.2 * prone, 0.9 * prone)
	if prone > 0.01:
		head.rotation.x += 1.1 * prone
		spine.rotation.x += 0.25 * prone
		for leg in legs:
			leg.thigh.rotation.x *= 1.0 - 0.7 * prone
			leg.shin.rotation.x *= 1.0 - 0.7 * prone


func _joint(parent: Node3D, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	parent.add_child(n)
	return n


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: String) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = _materials[mat]
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	parent.add_child(mi)


func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	return m
