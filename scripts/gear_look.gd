class_name GearLook
## Realistic materials for the soldier model: camouflage uniform, nylon vest and pouches, skin,
## a glossy visor, rubber and leather (colour and shininess; the model has no tangents for bump maps). The model has no texture coordinates, so the textures are
## laid on in 3D (triplanar) using where each vertex sits in the model's rest pose. Those rest
## positions are stored in the mesh once, so the cloth pattern moves with the body when it animates
## instead of sliding over it.

## material name in swat.gltf -> [texture set, metres per tile, tint, roughness scale, metallic]
const LOOKS := {
	"Swat": ["camo", 0.45, Color(1.3, 1.3, 1.3), 1.0, 0.0],
	"Swat_Black": ["cordura", 0.4, Color(0.27, 0.28, 0.24), 1.0, 0.0],
	"Skin": ["skin", 0.15, Color(0.80, 0.58, 0.44), 1.0, 0.0],
	"Visor": ["painted_steel", 1.0, Color(0.03, 0.03, 0.035), 0.12, 0.4],
	"Grey": ["cordura", 0.4, Color(0.16, 0.16, 0.16), 0.9, 0.0],
	"Black": ["painted_steel", 1.0, Color(0.06, 0.06, 0.065), 0.8, 0.1],
	"DarkBrown": ["cordura", 0.5, Color(0.17, 0.12, 0.08), 0.7, 0.0],
}
## Camouflage per team: urban greys for blue, desert tans for orange.
const TEAM_CAMO := ["camo_urban", "camo_desert"]

const SHADER := """
shader_type spatial;
render_mode cull_back;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float tile = 1.0;
uniform float rough_scale = 1.0;
uniform float metal = 0.0;
varying vec3 rest_pos;
varying vec3 rest_nrm;
void vertex() {
	rest_pos = vec3(UV.x, UV.y, UV2.x) / tile;
	rest_nrm = COLOR.rgb * 2.0 - 1.0;
}
void fragment() {
	vec3 w = pow(abs(normalize(rest_nrm)), vec3(6.0));
	w /= (w.x + w.y + w.z);
	vec2 ux = rest_pos.zy, uy = rest_pos.xz, uz = rest_pos.xy;
	vec3 col = texture(albedo_tex, ux).rgb * w.x + texture(albedo_tex, uy).rgb * w.y + texture(albedo_tex, uz).rgb * w.z;
	float r = texture(rough_tex, ux).r * w.x + texture(rough_tex, uy).r * w.y + texture(rough_tex, uz).r * w.z;
	ALBEDO = col * tint;
	ROUGHNESS = clamp(r * rough_scale, 0.04, 1.0);
	METALLIC = metal;
}
"""

static var _shader: Shader
static var _meshes := {}      # original mesh -> mesh with rest positions added (shared by all soldiers)
static var _materials := {}


## Gives every part of the soldier model its realistic material.
static func dress(skeleton: Skeleton3D, team: int) -> void:
	for mi in skeleton.find_children("*", "MeshInstance3D", true, false):
		if not mi.visible or mi.mesh == null:
			continue
		var original: Mesh = mi.mesh
		if not _meshes.has(original):
			_meshes[original] = _with_rest_pose(original)
		var mesh: ArrayMesh = _meshes[original]
		mi.mesh = mesh
		for i in mesh.get_surface_count():
			var name := mesh.surface_get_name(i)
			var src: Material = original.surface_get_material(i)
			if src:
				name = src.resource_name
			if LOOKS.has(name):
				mi.set_surface_override_material(i, _material(name, team))


static func _material(name: String, team: int) -> ShaderMaterial:
	var key := "%s_%d" % [name, team]
	if _materials.has(key):
		return _materials[key]
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
	var look: Array = LOOKS[name]
	var set_name: String = look[0]
	if set_name == "camo":
		set_name = TEAM_CAMO[clampi(team, 0, 1)]
	var normal_set := "camo_urban" if set_name.begins_with("camo") else set_name
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("albedo_tex", load("res://assets/textures/%s_albedo.jpg" % set_name))
	m.set_shader_parameter("rough_tex", load("res://assets/textures/%s_rough.jpg" % normal_set))
	m.set_shader_parameter("tile", float(look[1]))
	m.set_shader_parameter("tint", look[2])
	m.set_shader_parameter("rough_scale", float(look[3]))
	m.set_shader_parameter("metal", float(look[4]))
	_materials[key] = m
	return m


## A copy of the mesh with each vertex's rest position in UV (x, y) and UV2 (z), and its rest
## normal in COLOR, so the shader can lay textures on in the body's own space.
static func _with_rest_pose(original: Mesh) -> ArrayMesh:
	var out := ArrayMesh.new()
	for i in original.get_surface_count():
		var arrays: Array = original.surface_get_arrays(i)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var uv := PackedVector2Array()
		var uv2 := PackedVector2Array()
		var colors := PackedColorArray()
		uv.resize(verts.size())
		uv2.resize(verts.size())
		colors.resize(verts.size())
		for v in verts.size():
			var p := verts[v]
			uv[v] = Vector2(p.x, p.y)
			uv2[v] = Vector2(p.z, 0.0)
			var n := normals[v] if v < normals.size() else Vector3.UP
			colors[v] = Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5)
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_TEX_UV2] = uv2
		arrays[Mesh.ARRAY_COLOR] = colors
		var flags: int = original.surface_get_format(i) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		out.add_surface_from_arrays(original.surface_get_primitive_type(i), arrays, [], {}, flags)
		out.surface_set_material(out.get_surface_count() - 1, original.surface_get_material(i))
		out.surface_set_name(out.get_surface_count() - 1, original.surface_get_name(i) if original is ArrayMesh else "")
	return out
