class_name Look
## Things several surfaces share: the procedural noise pictures, and the material for people (figure.gdshader).

static var _grit: NoiseTexture2D
static var _cells: NoiseTexture2D


## Soft cloudy noise: weathering, ripples, haze.
static func grit() -> Texture2D:
	if _grit == null:
		var nz := FastNoiseLite.new()
		nz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		nz.frequency = 0.016
		nz.fractal_octaves = 4
		nz.seed = 5
		_grit = _picture(nz)
	return _grit


## A net of cells, bright on the lines: caustics.
static func cells() -> Texture2D:
	if _cells == null:
		var nz := FastNoiseLite.new()
		nz.noise_type = FastNoiseLite.TYPE_CELLULAR
		nz.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_DIV
		nz.fractal_type = FastNoiseLite.FRACTAL_NONE
		nz.domain_warp_enabled = true
		nz.domain_warp_amplitude = 12.0
		nz.domain_warp_frequency = 0.02
		nz.frequency = 0.035
		nz.seed = 3
		_cells = _picture(nz)
	return _cells


static func _picture(nz: FastNoiseLite) -> NoiseTexture2D:
	var t := NoiseTexture2D.new()
	t.width = 256
	t.height = 256
	t.seamless = true
	t.noise = nz
	return t


static var _mipped := {}


## A picture that comes embedded in a glTF can lack the smaller sizes: a fine weave then turns into wavy moire further away.
static func with_mipmaps(t: Texture2D, normals := false) -> Texture2D:
	if not (t is ImageTexture):
		return t
	if not _mipped.has(t):
		var img := t.get_image()
		if img != null and not img.has_mipmaps() and not img.is_compressed():
			img.generate_mipmaps(normals)
			_mipped[t] = ImageTexture.create_from_image(img)
		else:
			_mipped[t] = t
	return _mipped[t]


const FLESH := ["Skin", "SkinShade", "Lips"]


## The figure version of a glTF material, or the material itself where that has something of its own (glass, lamps, chrome).
static func figure(mat: Material) -> Material:
	var b := mat as BaseMaterial3D
	if b == null or b.emission_enabled or b.metallic > 0.5 or b.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		return mat
	var bump := b.normal_enabled and b.normal_texture != null
	var m := ShaderMaterial.new()
	m.resource_name = b.resource_name
	m.shader = load("res://scripts/figure_bump.gdshader" if bump else "res://scripts/figure.gdshader")
	m.set_shader_parameter("colour", b.albedo_color)
	if b.albedo_texture:
		m.set_shader_parameter("albedo_tex", with_mipmaps(b.albedo_texture))
	if bump:
		m.set_shader_parameter("normal_tex", with_mipmaps(b.normal_texture, true))
		m.set_shader_parameter("bump", b.normal_scale)
	m.set_shader_parameter("rough", b.roughness)
	m.set_shader_parameter("metal", b.metallic)
	m.set_shader_parameter("spec", b.metallic_specular)
	m.set_shader_parameter("uv_scale", b.uv1_scale)
	if b.resource_name.get_slice("_", 0) in FLESH:
		m.set_shader_parameter("through", Vector3(0.75, 0.3, 0.2))
	elif b.resource_name.begins_with("Hair"):
		m.set_shader_parameter("through", Vector3(0.45, 0.35, 0.25))
	return m


## Cloth, petals, ice cream: the sun shines through (BaseMaterial3D's own backlight).
static func let_through(b: BaseMaterial3D, how_much: float) -> void:
	b.backlight_enabled = true
	var c := b.albedo_color
	b.backlight = Color(c.r * how_much, c.g * how_much, c.b * how_much)


## The bosses keep their own materials (they are hit, blown apart and repainted): the engine's rim light.
static func edge(b: BaseMaterial3D, how_much := 0.35) -> void:
	b.rim_enabled = true
	b.rim = how_much
	b.rim_tint = 0.4
