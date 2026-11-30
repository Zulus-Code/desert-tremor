class_name CamoMaterials
extends RefCounted
## Desert/forest procedural 3D camo and tuned PBR material overrides for Chaborz.
## Ported from legacy/threejs/src/buggy/camoMaterials.ts using pre-baked 64^3 noise.

const NOISE_ATLAS_PATH := "res://assets/textures/camo_noise_3d.res"
const CAMO_SHADER_PATH := "res://shaders/camo.gdshader"

const CAMO_CONFIGS := {
	"Tan": {
		"metallic": 0.08, "roughness": 0.68, "scale": 2.9, "strength": 1.0,
		"dust_height": 0.78, "sharpness": 0.075, "seed": 2.1,
		"desert": ["#c8ae80", "#a3804e", "#dfd0ae", "#6c5338", "#d2b98a", 0.36, 0.075],
		"forest": ["#6b7c48", "#42572f", "#949160", "#28301d", "#45402b", 0.30, 0.080],
	},
	"Frame": {
		"metallic": 0.42, "roughness": 0.56, "scale": 2.4, "strength": 0.22,
		"dust_height": 0.78, "sharpness": 0.15, "seed": 2.1,
		"desert": ["#765e41", "#8f7452", "#634d35", "#523f2b", "#cbb283", 0.28, 0.15],
		"forest": ["#3e4a2f", "#505e3c", "#323b25", "#252c1c", "#433d29", 0.24, 0.15],
	},
	"Sand": {
		"metallic": 0.05, "roughness": 0.78, "scale": 3.6, "strength": 0.72,
		"dust_height": 0.78, "sharpness": 0.15, "seed": 23.8,
		"desert": ["#c4ab7f", "#b09366", "#d8c39b", "#8d704a", "#d2b98a", 0.34, 0.15],
		"forest": ["#58663f", "#42512e", "#767d52", "#2e3720", "#45402b", 0.34, 0.15],
	},
	"CorduraKhaki": {
		"metallic": 0.0, "roughness": 0.92, "scale": 5.2, "strength": 0.92,
		"dust_height": 0.78, "sharpness": 0.075, "seed": 11.4,
		"desert": ["#9a8058", "#7b623f", "#b89e72", "#59452d", "#cbb283", 0.34, 0.075],
		"forest": ["#55643c", "#394827", "#747b50", "#252c1b", "#433d29", 0.34, 0.075],
	},
	"Rubber": {
		"metallic": 0.02, "roughness": 0.88, "scale": 6.5, "strength": 0.12,
		"dust_height": 0.55, "sharpness": 0.15, "seed": 2.1,
		"desert": ["#1d1f21", "#26282a", "#171819", "#131415", "#a89268", 0.45, 0.15],
		"forest": ["#1d1f21", "#26282a", "#171819", "#131415", "#3b3626", 0.40, 0.15],
	},
	"Seat": {
		"metallic": 0.0, "roughness": 0.92, "scale": 4.5, "strength": 0.28,
		"dust_height": 0.78, "sharpness": 0.15, "seed": 2.1,
		"desert": ["#26211c", "#322b23", "#1d1915", "#141414", "#9b845e", 0.34, 0.15],
		"forest": ["#1e221b", "#282d23", "#171a14", "#141414", "#353123", 0.34, 0.15],
	},
	"AmmoGreen": {
		"metallic": 0.15, "roughness": 0.58, "scale": 4.0, "strength": 0.45,
		"dust_height": 0.78, "sharpness": 0.15, "seed": 2.1,
		"desert": ["#2f3b20", "#253018", "#3c4a2a", "#1d2414", "#a38e67", 0.34, 0.15],
		"forest": ["#2f3b20", "#253018", "#3c4a2a", "#1d2414", "#353123", 0.34, 0.15],
	},
}

static var _cached_noise_3d: ImageTexture3D
static var _cached_shader: Shader

var _cache: Dictionary = {}
var _camo_materials: Dictionary = {}
var _theme: String = "desert"


func register_mesh(mi: MeshInstance3D) -> void:
	if mi.mesh == null or mi.mesh.get_surface_count() == 0:
		return
	var raw := mi.get_active_material(0)
	if raw == null:
		return
	var source_name := String(raw.resource_name)
	var role := _override_key(String(mi.name), source_name)
	if role.is_empty():
		return

	if _cache.has(role):
		mi.set_surface_override_material(0, _cache[role])
		return

	var mat := _build_material(role, raw)
	if mat != null:
		_cache[role] = mat
		mi.set_surface_override_material(0, mat)


func apply_theme(theme: String) -> void:
	_theme = theme
	var key := "desert" if theme == "desert" else "forest"
	for role in _camo_materials.keys():
		var mat := _camo_materials[role] as ShaderMaterial
		var cfg: Dictionary = CAMO_CONFIGS[role]
		var pal: Array = cfg[key]
		mat.set_shader_parameter("u_color_a", Color.html(pal[0]))
		mat.set_shader_parameter("u_color_b", Color.html(pal[1]))
		mat.set_shader_parameter("u_color_c", Color.html(pal[2]))
		mat.set_shader_parameter("u_color_d", Color.html(pal[3]))
		mat.set_shader_parameter("u_dust_color", Color.html(pal[4]))
		mat.set_shader_parameter("u_dust_strength", pal[5])
		mat.set_shader_parameter("u_sharpness", pal[6])


func is_camo_material(mat: Material) -> bool:
	return mat is ShaderMaterial and (mat as ShaderMaterial).shader == _get_shader()


func set_headlights(on: bool) -> void:
	if _cache.has("Lamp"):
		var lamp := _cache["Lamp"] as StandardMaterial3D
		if lamp != null:
			lamp.emission_energy_multiplier = 3.4 if on else 0.15
	if _cache.has("Glass"):
		var glass := _cache["Glass"] as StandardMaterial3D
		if glass != null:
			var c := glass.albedo_color
			c.a = 0.34 if on else 0.52
			glass.albedo_color = c


func _override_key(mesh_name: String, mat_name: String) -> String:
	if mesh_name.begins_with("mirror_glass") and mat_name == "Glass":
		return "MirrorGlass"
	return mat_name


func _build_material(role: String, raw: Material) -> Material:
	if CAMO_CONFIGS.has(role):
		return _build_camo_material(role)

	var mat := raw.duplicate() as StandardMaterial3D
	if mat == null:
		return null
	mat.resource_name = role

	match role:
		"MirrorGlass":
			mat.albedo_color = Color.html("#cfd8e3")
			mat.metallic = 0.96
			mat.roughness = 0.04
			mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
			mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
		"Glass":
			var c := Color.html("#d8eef8")
			c.a = 0.36
			mat.albedo_color = c
			mat.metallic = 0.1
			mat.roughness = 0.06
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		"Lamp":
			mat.albedo_color = Color.html("#fff5dc")
			mat.emission_enabled = true
			mat.emission = Color.html("#ffe7b3")
			mat.emission_energy_multiplier = 3.2
			mat.roughness = 0.15
		"MarkerRed":
			mat.albedo_color = Color.html("#ff5a1f")
			mat.emission_enabled = true
			mat.emission = Color.html("#ff3c00")
			mat.emission_energy_multiplier = 1.4
			mat.roughness = 0.22
		"TailRed":
			mat.albedo_color = Color.html("#d91818")
			mat.emission_enabled = true
			mat.emission = Color.html("#c40808")
			mat.emission_energy_multiplier = 1.6
			mat.roughness = 0.20
		"DarkMetal":
			mat.albedo_color = Color.html("#1f2321")
			mat.metallic = 0.65
			mat.roughness = 0.42
		"Steel":
			mat.albedo_color = Color.html("#a8aeb6")
			mat.metallic = 0.88
			mat.roughness = 0.28
		_:
			return raw
	return mat


func _build_camo_material(role: String) -> ShaderMaterial:
	var cfg: Dictionary = CAMO_CONFIGS[role]
	var pal: Array = cfg["desert" if _theme == "desert" else "forest"]
	var mat := ShaderMaterial.new()
	mat.shader = _get_shader()
	mat.resource_name = role
	mat.set_shader_parameter("u_noise_3d", _get_noise_3d())
	mat.set_shader_parameter("u_color_a", Color.html(pal[0]))
	mat.set_shader_parameter("u_color_b", Color.html(pal[1]))
	mat.set_shader_parameter("u_color_c", Color.html(pal[2]))
	mat.set_shader_parameter("u_color_d", Color.html(pal[3]))
	mat.set_shader_parameter("u_dust_color", Color.html(pal[4]))
	mat.set_shader_parameter("u_scale", cfg["scale"])
	mat.set_shader_parameter("u_camo_strength", cfg["strength"])
	mat.set_shader_parameter("u_dust_strength", pal[5])
	mat.set_shader_parameter("u_dust_height", cfg["dust_height"])
	mat.set_shader_parameter("u_sharpness", pal[6])
	mat.set_shader_parameter("u_seed_offset", cfg["seed"])
	mat.set_shader_parameter("u_metallic", cfg["metallic"])
	mat.set_shader_parameter("u_roughness", cfg["roughness"])
	_camo_materials[role] = mat
	return mat


static func _get_shader() -> Shader:
	if _cached_shader == null:
		_cached_shader = load(CAMO_SHADER_PATH) as Shader
	return _cached_shader


static func _get_noise_3d() -> ImageTexture3D:
	if _cached_noise_3d != null:
		return _cached_noise_3d
	var atlas := load(NOISE_ATLAS_PATH) as Image
	var size := 64
	var slices: Array[Image] = []
	for z in size:
		slices.append(atlas.get_region(Rect2i(0, z * size, size, size)))
	var tex := ImageTexture3D.new()
	tex.create(Image.FORMAT_RGBA8, size, size, size, false, slices)
	_cached_noise_3d = tex
	return tex
