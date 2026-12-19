class_name Arena
extends NavigationRegion3D
## The map (Warehouse or Container Yard), built from code: boxes plus real models for containers and tanks,
## dressed with realistic materials (see Looks). Collision stays simple boxes; what you see is built
## on top: pallet racks, stacked crates, a roof with skylights and lamps, soft contact shadows.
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
		"overview": [Vector3(17.5, 5.2, -14.0), Vector3(-2.0, 0.5, 2.0)],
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
	"rack": "metal", "container": "metal", "roof": "metal", "pillar": "metal", "tank": "metal", "beam": "metal",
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


## Axis-aligned boxes of all solid obstacles (not walls), used for cover points.
var obstacle_boxes: Array[AABB] = []
## Spots next to obstacles where a soldier can hide. Bots use them to roam and take cover.
var cover_points: Array[Vector3] = []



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

func _material(kind: String) -> Material:
	return Looks.material(kind)


## A box: solid boxes block movement and bullets, the rest are only for looks.
## Returns the visible mesh (null when shown=false: collision only).
func _add_box(center: Vector3, size: Vector3, kind: String, solid := true, shown := true, shadow := false) -> MeshInstance3D:
	var mi: MeshInstance3D = null
	if shown:
		var mesh := BoxMesh.new()
		mesh.size = size
		mesh.material = _material(kind)
		mi = MeshInstance3D.new()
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
		if mi:
			body.add_child(mi)
		add_child(body)
	elif mi:
		mi.position = center
		if not shadow:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	return mi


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
	var look := kind
	if kind == "container":
		look = ["container", "container_b", "container_c"][_model_count % 3]
	for mesh_node in model.find_children("*", "MeshInstance3D", true, false):
		(mesh_node as MeshInstance3D).material_override = _material(look)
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


## Visible surfaces are cut into 4 m tiles: the Mobile renderer lights each mesh with at most
## 8 nearby lamps, so one huge floor would drop lights; tiles also line up with the slab joints.
const TILE := 4.0
## Concrete block up to here, corrugated steel cladding above (warehouse only).
const BLOCK_HEIGHT := 3.0


func _add_floor() -> void:
	var k: String = info.floor_kind
	_add_box(Vector3(0, -0.5, 0), Vector3(half_x * 2 + 2, 1.0, half_z * 2 + 2), k, true, false)
	var x := -half_x - 1.0
	while x < half_x + 1.0 - 0.01:
		var z := -half_z - 1.0
		var w := minf(TILE if x > -half_x - 0.5 else 1.0, half_x + 1.0 - x)
		while z < half_z + 1.0 - 0.01:
			var d := minf(TILE if z > -half_z - 0.5 else 1.0, half_z + 1.0 - z)
			_add_box(Vector3(x + w / 2, -0.05, z + d / 2), Vector3(w, 0.1, d), k, false)
			z += d
		x += w


func _add_walls() -> void:
	var h := wall_height
	var t := WALL_THICKNESS
	var k: String = info.wall_kind
	# collision: four plain boxes
	_add_box(Vector3(0, h / 2, -half_z - t / 2), Vector3(half_x * 2 + 2 * t, h, t), k, true, false)
	_add_box(Vector3(0, h / 2, half_z + t / 2), Vector3(half_x * 2 + 2 * t, h, t), k, true, false)
	_add_box(Vector3(-half_x - t / 2, h / 2, 0), Vector3(t, h, half_z * 2), k, true, false)
	_add_box(Vector3(half_x + t / 2, h / 2, 0), Vector3(t, h, half_z * 2), k, true, false)
	# looks: 4 m panels, block below and cladding above
	var low := minf(h, BLOCK_HEIGHT) if info.roof else h
	for side in [-1.0, 1.0]:
		_wall_run(Vector3(0, 0, (half_z + t / 2) * side), half_x + t, Vector3.RIGHT, t, low, k)
		_wall_run(Vector3((half_x + t / 2) * side, 0, 0), half_z, Vector3.BACK, t, low, k)
		# a dark band of dirt where the walls meet the floor
		_add_contact(Vector3(0, 0, half_z * side), Vector2(half_x, 0.0), 0.9, 0.45)
		_add_contact(Vector3(half_x * side, 0, 0), Vector2(0.0, half_z), 0.9, 0.45)


func _wall_run(center: Vector3, half_len: float, along: Vector3, t: float, low: float, kind: String) -> void:
	var h := wall_height
	var p := -half_len
	while p < half_len - 0.01:
		var seg := minf(TILE, half_len - p)
		var mid := center + along * (p + seg / 2)
		var size := along * seg + Vector3(absf(along.z), 0, absf(along.x)) * t
		_add_box(mid + Vector3(0, low / 2, 0), size + Vector3(0, low, 0), kind, false, true, true)
		if h > low:
			# cladding sits 2 cm proud of the block so the two never flicker against each other
			var proud := Vector3(absf(along.z), 0, absf(along.x)) * 0.04
			_add_box(mid + Vector3(0, low + (h - low) / 2, 0), size + proud + Vector3(0, h - low, 0), "upper_wall", false, true, true)
		p += seg


## A soft dark patch on the floor around a footprint (see Looks.contact_shadow).
func _add_contact(center: Vector3, half: Vector2, spread := 0.7, darkness := 0.5) -> void:
	var plane := PlaneMesh.new()
	plane.size = (half + Vector2(spread, spread)) * 2.0
	var mat: ShaderMaterial = Looks.contact_shadow().duplicate()
	mat.set_shader_parameter("spread", spread)
	mat.set_shader_parameter("darkness", darkness)
	mat.set_shader_parameter("half_size", half)
	plane.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.position = Vector3(center.x, 0.004, center.z)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _add_obstacle(ground_center: Vector3, size: Vector3, kind: String) -> void:
	var center := ground_center + Vector3(0, size.y / 2, 0)
	if MODELS.has(kind):
		_add_model(ground_center, size, kind)
	elif kind == "rack":
		_add_box(center, size, kind, true, false)
		_add_rack(ground_center, size)
	elif kind == "crate":
		_add_box(center, size, kind, true, false)
		_add_crates(ground_center, size)
	else:
		_add_box(center, size, kind)
	if ground_center.y < 0.5:
		obstacle_boxes.append(AABB(center - size / 2, size))
		_add_contact(ground_center, Vector2(size.x, size.z) / 2, 0.6 if size.y > 1.5 else 0.45, 0.55)


## Pallet racking: steel uprights, orange beams and wrapped loads on pallets. A dark backing
## panel down the middle shows that the rack blocks sight and bullets, as its collision box does.
func _add_rack(ground: Vector3, size: Vector3) -> void:
	var along_x := size.x > size.z
	var length := maxf(size.x, size.z)
	var depth := minf(size.x, size.z)
	var ax := Vector3.RIGHT if along_x else Vector3.BACK      # along the rack
	var dx := Vector3.BACK if along_x else Vector3.RIGHT      # across it
	var bays := maxi(1, int(round(length / 2.7)))
	var bay := length / bays
	var levels := [0.0, 1.5, 3.0]
	_add_box(ground + Vector3(0, size.y / 2, 0), ax * (length - 0.1) + dx * 0.04 + Vector3(0, size.y - 0.1, 0), "backing", false, true, true)
	for i in bays + 1:
		var a := -length / 2 + i * bay
		for side in [-1.0, 1.0]:
			_add_box(ground + ax * a + dx * (side * (depth / 2 - 0.05)) + Vector3(0, size.y / 2, 0),
				Vector3(0.09, size.y, 0.09), "rack", false, true, true)
	for level in levels:
		var y: float = level
		if y > 0.0:
			for side in [-1.0, 1.0]:
				_add_box(ground + dx * (side * (depth / 2 - 0.05)) + Vector3(0, y, 0),
					ax * length + dx * 0.06 + Vector3(0, 0.12, 0), "stripe", false, true, true)
		for i in bays:
			var a := -length / 2 + (i + 0.5) * bay
			var top: float = 1.5 - 0.15 if y < 3.0 else size.y - y - 0.05
			var load_h: float = clampf(top - 0.15 - 0.1 * float((i * 7 + int(y * 3)) % 3), 0.6, 1.3)
			var base: Vector3 = ground + ax * a + Vector3(0, y + 0.07, 0)
			_add_box(base + Vector3(0, 0.07, 0), ax * (bay - 0.3) + dx * (depth - 0.15) + Vector3(0, 0.14, 0), "pallet", false)
			var kind: String = "wrap" if (i + int(y)) % 2 == 0 else "cardboard"
			_add_box(base + Vector3(0, 0.14 + load_h / 2, 0), ax * (bay - 0.4) + dx * (depth - 0.25) + Vector3(0, load_h, 0), kind, false, true, true)


## Crates are stacks of 1.2 m wooden crates, so a 2.4 m block reads as two crates, not one giant one.
func _add_crates(ground: Vector3, size: Vector3) -> void:
	var n := Vector3i(maxi(1, int(round(size.x / 1.2))), maxi(1, int(round(size.y / 1.2))), maxi(1, int(round(size.z / 1.2))))
	var cell := Vector3(size.x / n.x, size.y / n.y, size.z / n.z)
	for ix in n.x:
		for iy in n.y:
			for iz in n.z:
				var c := ground + Vector3(-size.x / 2 + (ix + 0.5) * cell.x, (iy + 0.5) * cell.y, -size.z / 2 + (iz + 0.5) * cell.z)
				var mi := _add_box(c, cell - Vector3(0.03, 0.015, 0.03), "crate", false, true, true)
				# turn some crates a quarter so the braces don't all line up
				if (ix + iy * 2 + iz * 3) % 2 == 1 and is_equal_approx(cell.x, cell.z):
					mi.rotation.y = PI / 2


func _add_decor() -> void:
	# floor lines marking each spawn zone
	for side in [-1.0, 1.0]:
		_add_box(Vector3(0, 0.01, (half_z - 3.2) * side), Vector3(half_x * 2 - 2, 0.02, 0.15), "stripe", false)
	if info.roof:
		_add_roof()
	else:
		# painted lane markings on the asphalt
		for z in [-9.0, 9.0]:
			var x := -half_x + 3.0
			while x < half_x - 2.0:
				_add_box(Vector3(x, 0.01, z), Vector3(1.6, 0.02, 0.12), "line", false)
				x += 3.2


## The sun's direction (main.gd points the DirectionalLight3D this way too).
const SUN_ROTATION := Vector3(-55, 35, 0)
## Roof cells (4 m x 4 m, counted from the -x, -z corner) left open as skylights.
const SKYLIGHTS := [Vector2i(2, 2), Vector2i(7, 5), Vector2i(2, 5), Vector2i(7, 2), Vector2i(4, 1), Vector2i(5, 6)]
## High-bay lamps hang over these spots.
const LAMPS_X := [-12.0, -4.0, 4.0, 12.0]
const LAMPS_Z := [-8.0, 0.0, 8.0]
const LAMP_COLOR := Color(1.0, 0.90, 0.76)


static func sun_direction() -> Vector3:
	var r := SUN_ROTATION * PI / 180.0
	return Basis.from_euler(r) * Vector3.FORWARD


## Corrugated roof on steel trusses, with skylights the sun shines through, and high-bay lamps.
func _add_roof() -> void:
	var h := wall_height
	var cells_x := int(round(half_x * 2 / TILE))
	var cells_z := int(round(half_z * 2 / TILE))
	for i in cells_x:
		for j in cells_z:
			var c := Vector3(-half_x + (i + 0.5) * TILE, h + 0.1, -half_z + (j + 0.5) * TILE)
			if Vector2i(i, j) in SKYLIGHTS:
				# a steel frame around the opening
				for side in [-1.0, 1.0]:
					_add_box(c + Vector3(side * (TILE / 2 - 0.08), -0.05, 0), Vector3(0.16, 0.3, TILE), "beam", false, true, true)
					_add_box(c + Vector3(0, -0.05, side * (TILE / 2 - 0.08)), Vector3(TILE, 0.3, 0.16), "beam", false, true, true)
				_add_shaft(c + Vector3(0, -0.2, 0))
			else:
				_add_box(c, Vector3(TILE, 0.2, TILE), "roof", false, true, true)
	# trusses across the room every 8 m, and purlins along it
	var x := -half_x + 4.0
	while x < half_x:
		_add_box(Vector3(x, h - 0.35, 0), Vector3(0.3, 0.7, half_z * 2), "beam", false, true, true)
		x += 8.0
	for z in [-half_z / 2, 0.0, half_z / 2]:
		_add_box(Vector3(0, h - 0.08, z), Vector3(half_x * 2, 0.16, 0.12), "beam", false, true, true)
	for lx in LAMPS_X:
		for lz in LAMPS_Z:
			_add_lamp(Vector3(lx, h, lz))
	_add_bounce_lights()
	_add_probe()


func _add_lamp(at: Vector3) -> void:
	var drop := 1.4
	_add_box(at + Vector3(0, -drop / 2, 0), Vector3(0.02, drop, 0.02), "beam", false)
	var housing := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.12
	cyl.bottom_radius = 0.34
	cyl.height = 0.32
	cyl.radial_segments = 16
	cyl.material = _material("lamp")
	housing.mesh = cyl
	housing.position = at + Vector3(0, -drop - 0.16, 0)
	add_child(housing)
	var lens := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 0.31
	disc.bottom_radius = 0.31
	disc.height = 0.02
	disc.radial_segments = 16
	disc.material = Looks.glow(LAMP_COLOR, 6.0)
	lens.mesh = disc
	lens.position = at + Vector3(0, -drop - 0.33, 0)
	lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lens)
	var spot := SpotLight3D.new()
	spot.position = at + Vector3(0, -drop - 0.35, 0)
	spot.rotation_degrees = Vector3(-90, 0, 0)
	spot.light_color = LAMP_COLOR
	spot.light_energy = 2.8
	spot.spot_range = 10.0
	spot.spot_angle = 62.0
	spot.spot_angle_attenuation = 0.8
	spot.spot_attenuation = 1.0
	spot.light_specular = 0.6
	add_child(spot)


## A beam of sunlight through a skylight, drawn as glowing dust (Looks.light_shaft).
func _add_shaft(top: Vector3) -> void:
	var dir := sun_direction()
	var length := top.y / -dir.y
	var box := BoxMesh.new()
	box.size = Vector3(TILE * 0.92, length, TILE * 0.92 * -dir.y)
	var mat: ShaderMaterial = Looks.light_shaft().duplicate()
	mat.set_shader_parameter("half_size", box.size / 2)
	box.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = box
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	# stand the box along the sun's rays, centred halfway down
	var up := -dir
	var side := up.cross(Vector3.UP).normalized()
	var fwd := side.cross(up).normalized()
	mi.global_transform = Transform3D(Basis(side, up, fwd), top + dir * (length / 2))


## Sunlight landing on the floor would bounce warm light around the room. The Mobile renderer
## can't work that out live, so a soft, shadowless light sits above each sunny patch.
func _add_bounce_lights() -> void:
	var dir := sun_direction()
	for cell in SKYLIGHTS:
		var top := Vector3(-half_x + (cell.x + 0.5) * TILE, wall_height, -half_z + (cell.y + 0.5) * TILE)
		var patch := top + dir * (wall_height / -dir.y)
		patch.x = clampf(patch.x, -half_x + 1.0, half_x - 1.0)
		patch.z = clampf(patch.z, -half_z + 1.0, half_z - 1.0)
		var omni := OmniLight3D.new()
		omni.position = patch + Vector3(0, 1.2, 0)
		omni.light_color = Color(1.0, 0.85, 0.65)
		omni.light_energy = 0.6
		omni.omni_range = 7.0
		omni.omni_attenuation = 1.5
		omni.light_specular = 0.0
		add_child(omni)


## Reflections and soft room lighting, captured once from the finished room when the match loads.
func _add_probe() -> void:
	var probe := ReflectionProbe.new()
	probe.position = Vector3(0, 2.0, 0)
	probe.size = Vector3(half_x * 2 + 0.5, wall_height * 2 + 0.5, half_z * 2 + 0.5)
	probe.origin_offset = Vector3.ZERO
	probe.box_projection = true
	probe.interior = true
	probe.enable_shadows = true
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.ambient_mode = ReflectionProbe.AMBIENT_ENVIRONMENT
	probe.intensity = 1.0
	add_child(probe)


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
