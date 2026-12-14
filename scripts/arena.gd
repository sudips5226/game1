class_name Arena
extends NavigationRegion3D
## The warehouse map, built from code as gray boxes.
## Every obstacle is placed twice (the second copy turned 180 degrees around the centre)
## so both teams get exactly the same layout.

const HALF_X := 20.0          # the floor runs from -20 to 20 on x
const HALF_Z := 16.0          # and from -16 to 16 on z
const WALL_HEIGHT := 7.0
const WALL_THICKNESS := 1.0

## Obstacles on the blue half: [centre x, centre z, size x, size y, size z, kind].
## Each one is mirrored to (-x, -z) for the orange half.
const HALF_LAYOUT := [
	# tall shelving racks (block sight, split the lanes)
	[-8.0, -6.0, 1.4, 4.5, 8.0, "rack"],
	[8.0, -8.0, 1.4, 4.5, 6.0, "rack"],
	# shipping containers
	[-15.0, -3.0, 2.5, 2.6, 6.0, "container"],
	[14.0, -11.0, 6.0, 2.6, 2.5, "container"],
	# crates: 1.2 m tall ones can be shot over, 2.4 m ones can't
	[3.0, -4.0, 1.2, 1.2, 1.2, "crate"],
	[4.2, -4.0, 1.2, 2.4, 1.2, "crate"],
	[-3.0, -9.0, 1.2, 1.2, 1.2, "crate"],
	[-12.0, -10.0, 2.4, 1.2, 1.2, "crate"],
	[-4.0, -3.0, 1.2, 1.2, 2.4, "crate"],
	# low wall shielding the spawn
	[0.0, -11.5, 6.0, 1.2, 0.6, "barrier"],
	# steel column
	[12.0, 0.0, 0.6, WALL_HEIGHT, 0.6, "pillar"],
	# big industrial tank in the corner behind the spawn
	[-17.4, -13.4, 3.0, 1.92, 3.3, "tank"],
]

## Obstacles that sit on the centre and are already symmetric.
const CENTER_LAYOUT := [
	[0.0, 0.0, 2.4, 1.2, 2.4, "crate"],
]

## Real models (Kenney City Kit Industrial, CC0) used in place of plain boxes.
const MODELS := {
	"container": [preload("res://assets/props/shipping-container-a.glb"), preload("res://assets/props/shipping-container-b.glb")],
	"tank": [preload("res://assets/props/detail-tank-large.glb")],
}

const COLORS := {
	"floor": Color(0.25, 0.25, 0.26),
	"wall": Color(0.32, 0.33, 0.35),
	"rack": Color(0.17, 0.24, 0.34),      # steel-blue pallet racking uprights
	"container": Color(0.62, 0.22, 0.18),
	"tank": Color(0.5, 0.5, 0.5),
	"crate": Color(0.46, 0.37, 0.26),     # cardboard / plywood
	"barrier": Color(0.5, 0.5, 0.47),     # concrete
	"pillar": Color(0.20, 0.20, 0.22),
	"stripe": Color(0.78, 0.42, 0.1),     # orange rack beams and floor lines
	"beam": Color(0.18, 0.18, 0.20),
}

## Axis-aligned boxes of all solid obstacles (not walls), used for cover points.
var obstacle_boxes: Array[AABB] = []
## Spots next to obstacles where a soldier can hide. Bots use them to roam and take cover.
var cover_points: Array[Vector3] = []

var _materials := {}


func build() -> void:
	_add_floor()
	_add_walls()
	for o in HALF_LAYOUT:
		_add_obstacle(Vector3(o[0], 0.0, o[1]), Vector3(o[2], o[3], o[4]), o[5])
		_add_obstacle(Vector3(-o[0], 0.0, -o[1]), Vector3(o[2], o[3], o[4]), o[5])
	for o in CENTER_LAYOUT:
		_add_obstacle(Vector3(o[0], 0.0, o[1]), Vector3(o[2], o[3], o[4]), o[5])
	_add_decor()
	_compute_cover_points()
	_bake_navigation()


## Where a team's soldiers appear. Team 0 (blue) starts at -z, team 1 (orange) at +z.
func spawn_points(team: int) -> Array[Vector3]:
	var side := -1.0 if team == 0 else 1.0
	var points: Array[Vector3] = []
	for x in [-6.0, -2.0, 2.0, 6.0, -10.0, 10.0]:
		points.append(Vector3(x * -side, 0.1, 14.3 * side))
	return points


func is_inside(pos: Vector3, margin := 0.0) -> bool:
	return absf(pos.x) <= HALF_X - margin and absf(pos.z) <= HALF_Z - margin


# --- building ---------------------------------------------------------------

func _material(kind: String) -> StandardMaterial3D:
	if not _materials.has(kind):
		var m := StandardMaterial3D.new()
		m.albedo_color = COLORS[kind]
		m.roughness = 0.85
		_materials[kind] = m
	return _materials[kind]


func _add_box(center: Vector3, size: Vector3, kind: String, solid := true) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = _material(kind)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	if solid:
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		body.position = center
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		body.add_child(shape)
		body.add_child(mi)
		add_child(body)
	else:
		mi.position = center
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)


## A solid box for collision, shown as a real model stretched to the same size.
func _add_model(ground_center: Vector3, size: Vector3, kind: String) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = ground_center + Vector3(0, size.y / 2, 0)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	add_child(body)
	var variants: Array = MODELS[kind]
	var model: Node3D = variants[_model_count % variants.size()].instantiate()
	_model_count += 1
	# a holder node takes the rotation; the model inside gets stretched to the exact box size
	var holder := Node3D.new()
	body.add_child(holder)
	holder.add_child(model)
	var along_x := size.x > size.z
	holder.rotation.y = PI / 2 if along_x else 0.0
	var fit := Vector3(size.z, size.y, size.x) if along_x else size
	var b := _local_bounds(model)
	model.scale = Vector3(fit.x / b.size.x, fit.y / b.size.y, fit.z / b.size.z)
	var center := b.get_center() * model.scale
	model.position = Vector3(-center.x, -size.y / 2 - b.position.y * model.scale.y, -center.z)


var _model_count := 0


## Bounding box of all meshes in a model, in the model's own space (before any scaling).
func _local_bounds(model: Node3D) -> AABB:
	var inv := model.global_transform.affine_inverse()
	var out := AABB()
	var first := true
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = (inv * mi.global_transform) * mi.get_aabb()
		out = b if first else out.merge(b)
		first = false
	return out


func _add_floor() -> void:
	_add_box(Vector3(0, -0.5, 0), Vector3(HALF_X * 2 + 2, 1.0, HALF_Z * 2 + 2), "floor")


func _add_walls() -> void:
	var h := WALL_HEIGHT
	var t := WALL_THICKNESS
	_add_box(Vector3(0, h / 2, -HALF_Z - t / 2), Vector3(HALF_X * 2 + 2 * t, h, t), "wall")
	_add_box(Vector3(0, h / 2, HALF_Z + t / 2), Vector3(HALF_X * 2 + 2 * t, h, t), "wall")
	_add_box(Vector3(-HALF_X - t / 2, h / 2, 0), Vector3(t, h, HALF_Z * 2), "wall")
	_add_box(Vector3(HALF_X + t / 2, h / 2, 0), Vector3(t, h, HALF_Z * 2), "wall")


func _add_obstacle(ground_center: Vector3, size: Vector3, kind: String) -> void:
	var center := ground_center + Vector3(0, size.y / 2, 0)
	if MODELS.has(kind):
		_add_model(ground_center, size, kind)
	else:
		_add_box(center, size, kind)
	obstacle_boxes.append(AABB(center - size / 2, size))
	if kind == "rack":
		# shelf boards, purely visual, so the racks read as shelving
		for y in [1.5, 3.0]:
			_add_box(Vector3(center.x, y, center.z), Vector3(size.x + 0.3, 0.08, size.z + 0.1), "stripe", false)


func _add_decor() -> void:
	# yellow floor lines marking each spawn zone
	for side in [-1.0, 1.0]:
		_add_box(Vector3(0, 0.01, 12.8 * side), Vector3(HALF_X * 2 - 2, 0.02, 0.15), "stripe", false)
	# roof beams
	var x := -HALF_X + 4.0
	while x < HALF_X:
		_add_box(Vector3(x, WALL_HEIGHT - 0.3, 0), Vector3(0.4, 0.6, HALF_Z * 2), "beam", false)
		x += 8.0


func _compute_cover_points() -> void:
	cover_points.clear()
	for box in obstacle_boxes:
		if box.size.y < 1.1:
			continue
		var c := box.get_center()
		var half := box.size / 2
		# walk along each of the four sides, one point roughly every 2 m
		for axis in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
			var along: Vector3 = Vector3(absf(axis.z), 0, absf(axis.x))
			var extent: float = half.x if along.x > 0 else half.z
			var out: float = (half.x if axis.x != 0 else half.z) + 0.7
			var steps: int = maxi(1, int(round(extent * 2 / 2.0)))
			for i in steps:
				var t: float = (float(i) + 0.5) / steps * 2.0 - 1.0
				var p: Vector3 = Vector3(c.x, 0.0, c.z) + axis * out + along * (t * extent)
				if _is_free(p):
					cover_points.append(p)


func _is_free(p: Vector3) -> bool:
	if not is_inside(p, 1.0):
		return false
	for box in obstacle_boxes:
		var grown := box.grow(0.5)
		if p.x > grown.position.x and p.x < grown.end.x and p.z > grown.position.z and p.z < grown.end.z:
			return false
	return true


func _bake_navigation() -> void:
	var nav := NavigationMesh.new()
	nav.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav.geometry_collision_mask = 1
	nav.cell_size = 0.25
	nav.cell_height = 0.25
	nav.agent_radius = 0.5
	nav.agent_height = 2.0
	nav.agent_max_climb = 0.25
	# only bake the floor level, not the tops of racks and containers
	nav.filter_baking_aabb = AABB(Vector3(-HALF_X - 1, -1.0, -HALF_Z - 1), Vector3(HALF_X * 2 + 2, 1.6, HALF_Z * 2 + 2))
	navigation_mesh = nav
	bake_navigation_mesh(false)
