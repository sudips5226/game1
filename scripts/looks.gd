class_name Looks
## Realistic surface materials for the maps: PBR textures (colour, bumps, shininess) made by
## tools/make_textures.py, mapped in world space so a texture is the same real size on every box.

## kind: [texture set, metres one texture tile covers, tint]
const SURFACES := {
	"floor": ["concrete_floor", 4.0, Color(1, 1, 1)],
	"wall": ["block_wall", 4.0, Color(0.86, 0.87, 0.88)],
	"upper_wall": ["corrugated", 1.0, Color(0.78, 0.80, 0.82)],
	"roof": ["corrugated", 1.0, Color(0.62, 0.64, 0.66)],
	"rack": ["painted_steel", 1.0, Color(0.12, 0.25, 0.55)],          # blue pallet-rack uprights
	"stripe": ["painted_steel", 1.0, Color(0.95, 0.42, 0.06)],        # orange rack beams, floor lines
	"beam": ["painted_steel", 1.0, Color(0.30, 0.31, 0.33)],          # roof trusses
	"pillar": ["painted_steel", 1.0, Color(0.95, 0.72, 0.10)],        # safety-yellow column
	"barrier": ["concrete_floor", 2.0, Color(1.25, 1.22, 1.15)],      # poured concrete
	"tank": ["painted_steel", 2.0, Color(0.78, 0.80, 0.80)],
	"container": ["corrugated", 1.0, Color(0.85, 0.26, 0.15)],
	"container_b": ["corrugated", 1.0, Color(0.22, 0.45, 0.72)],
	"container_c": ["corrugated", 1.0, Color(0.48, 0.70, 0.45)],
	"cardboard": ["cardboard", 1.0, Color(1, 1, 1)],
	"wrap": ["wrap_film", 1.0, Color(1, 1, 1)],
	"pallet": ["plywood", 1.2, Color(0.85, 0.80, 0.72)],
	"backing": ["painted_steel", 1.0, Color(0.10, 0.10, 0.11)],
	"lamp": ["painted_steel", 1.0, Color(0.35, 0.36, 0.38)],
	"asphalt": ["asphalt", 4.0, Color(1, 1, 1)],
	"fence": ["block_wall", 4.0, Color(0.72, 0.72, 0.70)],
	"line": ["painted_steel", 1.0, Color(0.95, 0.92, 0.80)],
}

static var _cache := {}


static func material(kind: String) -> StandardMaterial3D:
	if _cache.has(kind):
		return _cache[kind]
	var m := StandardMaterial3D.new()
	if kind == "crate":
		# a wooden crate: the texture holds one framed panel per box face (BoxMesh UV layout)
		_textures(m, "crate")
	else:
		var look: Array = SURFACES.get(kind, SURFACES.wall)
		_textures(m, look[0])
		m.albedo_color = look[2]
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_triplanar_sharpness = 8.0
		m.uv1_scale = Vector3.ONE / float(look[1])
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_cache[kind] = m
	return m


static func _textures(m: StandardMaterial3D, set_name: String) -> void:
	var base := "res://assets/textures/" + set_name
	m.albedo_texture = load(base + "_albedo.jpg")
	m.normal_enabled = true
	m.normal_texture = load(base + "_normal.png")
	m.roughness = 1.0
	m.roughness_texture = load(base + "_rough.jpg")
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.metallic = 0.0
	m.metallic_specular = 0.5


## A glowing surface: lamp lenses and the like.
static func glow(color: Color, energy: float) -> StandardMaterial3D:
	var key := "glow_%s_%s" % [color.to_html(), energy]
	if _cache.has(key):
		return _cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	_cache[key] = m
	return m


## Soft darkening on the floor around things that stand on it. The Mobile renderer has no ambient
## occlusion, so this does the job of the contact shadows you'd see in real life: a see-through
## dark plane a bit bigger than the footprint, darkest at the footprint's edge. (Not multiply
## blending: the Mobile renderer stores colours at half brightness, so multiplying darkens too much.)
## Each plane gets its own copy of the material, with its footprint in "half_size".
static func contact_shadow() -> ShaderMaterial:
	if _cache.has("contact"):
		return _cache.contact
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled, fog_disabled, cull_back;
uniform vec2 half_size = vec2(0.5);
uniform float spread = 0.7;
uniform float darkness = 0.5;
varying vec2 local;
void vertex() {
	local = VERTEX.xz;
}
void fragment() {
	vec2 q = abs(local) - half_size;
	float d = length(max(q, vec2(0.0)));
	float a = 1.0 - smoothstep(0.0, spread, d);
	ALBEDO = vec3(0.0);
	ALPHA = darkness * a * a;
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	m.render_priority = -1
	_cache.contact = m
	return m


## Dust lit up in a beam of sunlight from a skylight.
static func light_shaft() -> ShaderMaterial:
	if _cache.has("shaft"):
		return _cache.shaft
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform vec3 tint : source_color = vec3(1.0, 0.86, 0.62);
uniform float strength = 0.09;
uniform vec3 half_size = vec3(2.0, 4.0, 2.0);
varying float along;
varying vec2 lateral;
varying float x_face;
void vertex() {
	along = VERTEX.y / half_size.y * 0.5 + 0.5;   // 0 at the floor end, 1 at the skylight
	lateral = vec2(VERTEX.x / half_size.x, VERTEX.z / half_size.z);
	x_face = abs(NORMAL.x) > 0.5 ? 1.0 : 0.0;
}
void fragment() {
	float d = length(VERTEX);                          // distance from the camera
	float near_fade = smoothstep(1.0, 6.0, d);         // don't wash out the screen when standing in it
	float ends = smoothstep(0.0, 0.35, along) * smoothstep(1.0, 0.8, along);
	float across = mix(abs(lateral.x), abs(lateral.y), x_face);  // 0 mid-face, 1 at its side edges
	float sides = 1.0 - smoothstep(0.2, 1.0, across);   // no hard box edges
	ALBEDO = tint * strength * near_fade * ends * sides;
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	_cache.shaft = m
	return m
