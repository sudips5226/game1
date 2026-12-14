class_name Arena
extends NavigationRegion3D
## The map (Warehouse or Container Yard), built from code: boxes plus real models for containers and tanks.
## Every obstacle is placed twice (the second copy turned 180 degrees around the centre)
## so both teams get exactly the same layout.

## The maps. Obstacles on the blue half: [centre x, centre z, size x, size y, size z, kind, (base height)].
## Each one is mirrored to (-x, -z) for the orange half. "center" obstacles are already symmetric.
const MAPS := {
	"warehouse": {
		"name": "Warehouse",
		"hint": "Indoor, close quarters",
		"half_x": 20.0,          # the floor runs from -20 to 20 on x
		"half_z": 16.0,          # and from -16 to 16 on z
		"wall_height": 7.0,
		"wall_kind": "wall",
		"floor_kind": "floor",
		"roof": true,
		"sky": Color(0.55, 0.62, 0.70),
		"ambient": Color(0.75, 0.78, 0.85),
		"ambient_energy": 0.5,
		"sun_energy": 0.9,
		"overview": [Vector3(14, 13, -22), Vector3(0, 0, 0)],
		"half": [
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
			[12.0, 0.0, 0.6, 7.0, 0.6, "pillar"],
			# big industrial tank in the corner behind the spawn
			[-17.4, -13.4, 3.0, 1.92, 3.3, "tank"],
		],
		"center": [
			[0.0, 0.0, 2.4, 1.2, 2.4, "crate"],
		],
	},
	"yard": {
		"name": "Container Yard",
		"hint": "Outdoor, longer lanes",
		"half_x": 24.0,
		"half_z": 18.0,
		"wall_height": 3.2,
		"wall_kind": "fence",
		"floor_kind": "asphalt",
		"roof": false,
		"sky": Color(0.6, 0.73, 0.88),
		"ambient": Color(0.8, 0.84, 0.9),
		"ambient_energy": 0.6,
		"sun_energy": 1.15,
		"overview": [Vector3(18, 16, -27), Vector3(0, 0, 0)],
		"half": [
			# container stacks, two high: walls you can't see over
			[-12.0, -5.0, 2.5, 2.6, 6.0, "container"],
			[-12.0, -5.0, 2.5, 2.6, 6.0, "container", 2.6],
			[6.0, -4.5, 2.5, 2.6, 6.0, "container"],
			[6.0, -4.5, 2.5, 2.6, 6.0, "container", 2.6],
			# single containers
			[-4.0, -8.0, 6.0, 2.6, 2.5, "container"],
			[14.0, -9.0, 6.0, 2.6, 2.5, "container"],
			[18.5, -2.0, 2.5, 2.6, 6.0, "container"],
			# crates and barriers
			[0.0, -13.0, 4.0, 1.2, 0.6, "barrier"],
			[-8.0, -12.0, 1.2, 1.2, 1.2, "crate"],
			[10.0, -13.5, 1.2, 1.2, 2.4, "crate"],
			[2.0, -3.0, 1.2, 1.2, 1.2, "crate"],
			[-6.0, -2.5, 1.2, 1.2, 1.2, "crate"],
			[-19.0, -10.0, 1.2, 2.4, 1.2, "crate"],
			[-20.2, -10.0, 1.2, 1.2, 1.2, "crate"],
			[20.0, -14.0, 2.4, 1.2, 1.2, "crate"],
			# light poles
			[-15.0, -15.5, 0.3, 6.0, 0.3, "pillar"],
			[15.0, -6.0, 0.3, 6.0, 0.3, "pillar"],
			# fuel tank in the corner
			[-21.0, -15.0, 3.0, 1.92, 3.3, "tank"],
		],
		"center": [
			[0.0, 0.0, 6.0, 2.6, 2.5, "container"],
		],
	},
}
const MAP_ORDER := ["warehouse", "yard"]

## What bullets sound and look like when they hit each kind of thing.
const SURFACES := {
	"rack": "metal", "container": "metal", "pillar": "metal", "tank": "metal", "beam": "metal",
	"crate": "wood", "floor": "concrete", "asphalt": "concrete", "wall": "concrete", "fence": "concrete",
	"barrier": "concrete",
}

const WALL_THICKNESS := 1.0

var map_id := "warehouse"
var info: Dictionary = MAPS.warehouse
var half_x := 20.0
var half_z := 16.0
var wall_height := 7.0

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
	"asphalt": Color(0.22, 0.22, 0.23),
	"fence": Color(0.45, 0.46, 0.44),
	"line": Color(0.85, 0.82, 0.7),
}

## Axis-aligned boxes of all solid obstacles (not walls), used for cover points.
var obstacle_boxes: Array[AABB] = []
## Spots next to obstacles where a soldier can hide. Bots use them to roam and take cover.
var cover_points: Array[Vector3] = []

var _materials := {}


func build(p_map := "warehouse") -> void:
	map_id = p_map if MAPS.has(p_map) else "warehouse"
	info = MAPS[map_id]
	half_x = info.half_x
	half_z = info.half_z
	wall_height = info.wall_height
	_add_floor()
	_add_walls()
	for o in info.half:
		var base: float = o[6] if o.size() > 6 else 0.0
		_add_obstacle(Vector3(o[0], base, o[1]), Vector3(o[2], o[3], o[4]), o[5])
		_add_obstacle(Vector3(-o[0], base, -o[1]), Vector3(o[2], o[3], o[4]), o[5])
	for o in info.center:
		_add_obstacle(Vector3(o[0], 0.0, o[1]), Vector3(o[2], o[3], o[4]), o[5])
	_add_decor()
	_compute_cover_points()
	_bake_navigation()


## Where a team's soldiers appear. Team 0 (blue) starts at -z, team 1 (orange) at +z.
func spawn_points(team: int) -> Array[Vector3]:
	var side := -1.0 if team == 0 else 1.0
	var points: Array[Vector3] = []
	for x in [-6.0, -2.0, 2.0, 6.0, -10.0, 10.0]:
		points.append(Vector3(x * -side, 0.1, (half_z - 1.7) * side))
	return points


func is_inside(pos: Vector3, margin := 0.0) -> bool:
	return absf(pos.x) <= half_x - margin and absf(pos.z) <= half_z - margin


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
		body.set_meta("surface", SURFACES.get(kind, "concrete"))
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
	body.set_meta("surface", SURFACES.get(kind, "metal"))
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
	_add_box(Vector3(0, -0.5, 0), Vector3(half_x * 2 + 2, 1.0, half_z * 2 + 2), info.floor_kind)


func _add_walls() -> void:
	var h := wall_height
	var t := WALL_THICKNESS
	var k: String = info.wall_kind
	_add_box(Vector3(0, h / 2, -half_z - t / 2), Vector3(half_x * 2 + 2 * t, h, t), k)
	_add_box(Vector3(0, h / 2, half_z + t / 2), Vector3(half_x * 2 + 2 * t, h, t), k)
	_add_box(Vector3(-half_x - t / 2, h / 2, 0), Vector3(t, h, half_z * 2), k)
	_add_box(Vector3(half_x + t / 2, h / 2, 0), Vector3(t, h, half_z * 2), k)


func _add_obstacle(ground_center: Vector3, size: Vector3, kind: String) -> void:
	var center := ground_center + Vector3(0, size.y / 2, 0)
	if MODELS.has(kind):
		_add_model(ground_center, size, kind)
	else:
		_add_box(center, size, kind)
	if ground_center.y < 0.5:
		obstacle_boxes.append(AABB(center - size / 2, size))
	if kind == "rack":
		# shelf boards, purely visual, so the racks read as shelving
		for y in [1.5, 3.0]:
			_add_box(Vector3(center.x, y, center.z), Vector3(size.x + 0.3, 0.08, size.z + 0.1), "stripe", false)


func _add_decor() -> void:
	# floor lines marking each spawn zone
	for side in [-1.0, 1.0]:
		_add_box(Vector3(0, 0.01, (half_z - 3.2) * side), Vector3(half_x * 2 - 2, 0.02, 0.15), "stripe", false)
	if info.roof:
		# roof beams
		var x := -half_x + 4.0
		while x < half_x:
			_add_box(Vector3(x, wall_height - 0.3, 0), Vector3(0.4, 0.6, half_z * 2), "beam", false)
			x += 8.0
	else:
		# painted lane markings on the asphalt
		for z in [-9.0, 9.0]:
			var x := -half_x + 3.0
			while x < half_x - 2.0:
				_add_box(Vector3(x, 0.01, z), Vector3(1.6, 0.02, 0.12), "line", false)
				x += 3.2


func _compute_cover_points() -> void:
	cover_points.clear()
	for box in obstacle_boxes:
		if box.size.y < 1.1 or box.position.y > 0.5:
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
	nav.filter_baking_aabb = AABB(Vector3(-half_x - 1, -1.0, -half_z - 1), Vector3(half_x * 2 + 2, 1.6, half_z * 2 + 2))
	navigation_mesh = nav
	bake_navigation_mesh(false)
