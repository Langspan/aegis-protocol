## Palette-atlas LOD1 shader materials, shared PBR recipe tables, and voxel shadow-proxy setup
## for Aegis Protocol vehicles (1 shared ShaderMaterial per team across all 21 vehicle roles).
class_name VehicleLod1Materials
extends RefCounted

const LOD1_SHADER_PATH := "res://scripts/gameplay/vehicle_lod1.gdshader"
const LOD1_PALETTE_SIZE := 32
const LOD0_END := 28.0
const LOD1_BEGIN := 28.0
const LOD1_END := 260.0
const LOD_FADE_HALF := 2.2

## Must match PALETTE_ORDER in tools/blender/optimize_vehicle_lod1.py.
const LOD1_PALETTE_ORDER: Array[String] = [
	"Paint_Tan",
	"Paint_Sand",
	"Paint_Olive",
	"Paint_Green",
	"Paint_Forest",
	"Paint_GreyGreen",
	"Paint_Drab",
	"Paint_Grey",
	"Paint_Yellow",
	"Paint_Block",
	"Radar",
	"Jerrycan",
	"Rocket_White",
	"Shell_Olive",
	"Steel_Dark",
	"Gun_Metal",
	"Rocket_Dark",
	"Brass",
	"Copper_Band",
	"Track",
	"Rubber",
	"Canvas",
	"Canvas_Tan",
	"Lens",
	"Window",
	"Lamp",
	"Lamp_Red",
	"Bore",
	"Band_Yellow",
	"Charge_Black",
]

## Accent specs: [albedo, metallic, roughness, specular, clearcoat, emission, energy]
const ACCENT_RECIPES := {
	"Lens": [Color(0.05, 0.14, 0.17), 0.35, 0.06, 0.50, 0.85, Color.BLACK, 0.0],
	"Window": [Color(0.05, 0.08, 0.11), 0.08, 0.36, 0.28, 0.0, Color.BLACK, 0.0],
	"Lamp": [Color(0.92, 0.89, 0.78), 0.15, 0.14, 0.50, 0.0, Color(0.95, 0.88, 0.68), 0.45],
	"Lamp_Red": [Color(0.60, 0.06, 0.05), 0.05, 0.22, 0.50, 0.0, Color(0.75, 0.08, 0.05), 0.35],
	"Bore": [Color(0.03, 0.03, 0.03), 0.0, 0.92, 0.20, 0.0, Color.BLACK, 0.0],
	"Band_Yellow": [Color(0.62, 0.48, 0.14), 0.0, 0.68, 0.32, 0.0, Color.BLACK, 0.0],
	"Charge_Black": [Color(0.07, 0.07, 0.07), 0.0, 0.78, 0.30, 0.0, Color.BLACK, 0.0],
}

static var _lod1_shader: Shader
static var _lod1_palette: ImageTexture
static var _shadow_proxy_mat: StandardMaterial3D
static var _lod1_mats: Dictionary[int, ShaderMaterial] = {}
static var _team_mats: Array[ShaderMaterial] = []
static var _recipes: Dictionary = {}
static var _wreck_scenes: Dictionary[String, PackedScene] = {}


static func clear_cache() -> void:
	_lod1_shader = null
	_lod1_palette = null
	_shadow_proxy_mat = null
	_lod1_mats.clear()
	_team_mats.clear()
	_recipes.clear()
	_wreck_scenes.clear()


static func sync_presentation() -> void:
	var strength := _team_color_strength()
	for mat: ShaderMaterial in _team_mats:
		mat.set_shader_parameter("team_blend_t", strength)


## Lightweight single-LOD vehicle/aircraft husk for Wrecks (avoids loading full LOD0 mid-battle).
static func build_wreck(def: EntityDef) -> Node3D:
	var role: String = ModelLibrary.role_for_def(def.id, def.faction)
	var manifest := ModelLibrary.manifest()
	if not manifest.has(role):
		role = ModelLibrary.FALLBACK_ROLE.get(role, role)
	var entry: Dictionary = manifest.get(role, {})
	var lod1_path := str(entry.get("lod1", AircraftMaterials.lod1_path_for(role)))
	if lod1_path == "" or not ResourceLoader.exists(lod1_path):
		return ModelLibrary.build(def)
	if not _wreck_scenes.has(lod1_path):
		_wreck_scenes[lod1_path] = load(lod1_path) as PackedScene
	var packed: PackedScene = _wreck_scenes[lod1_path]
	if packed == null:
		return ModelLibrary.build(def)
	var root := Node3D.new()
	root.name = "Model"
	var husk: Node3D = packed.instantiate()
	var size: Array = entry.get("size_m", [1.0, 1.0, 1.0])
	var target: float = ModelRoles.length_for_def(def)
	husk.scale = Vector3.ONE * (target / maxf(float(size[2]), 0.01))
	if str(entry.get("forward", "")) == "+z":
		husk.rotation.y = PI
	if def.category == EntityDef.Category.VEHICLE:
		_tune_vehicle_silhouette(husk, def.id)
	root.add_child(husk)
	return root


## Configures LOD1 visible meshes to delegate shadow casting to compact voxel shadow proxies.
static func configure_lod1_shadows(lod1_root: Node3D) -> void:
	var has_proxy := false
	var meshes: Array[MeshInstance3D] = []
	for child: Node in lod1_root.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null:
			continue
		meshes.append(mi)
		if mi.name.begins_with("ShadowProxy") or mi.name.begins_with("TurretShadowProxy"):
			has_proxy = true
	if not has_proxy:
		return
	# WHY: LOD1 visible meshes skip shadows when compact voxel shadow proxies carry them instead.
	for mi: MeshInstance3D in meshes:
		if mi.name.begins_with("ShadowProxy") or mi.name.begins_with("TurretShadowProxy"):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		else:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Returns the single shared palette-atlas LOD1 ShaderMaterial for `owner_id`.
static func get_lod1_material(
	owner_id: int, detail_tex: Texture2D, grime_tex: Texture2D
) -> ShaderMaterial:
	if _lod1_mats.has(owner_id):
		return _lod1_mats[owner_id]
	if _lod1_shader == null:
		_lod1_shader = load(LOD1_SHADER_PATH) as Shader
	var mat := ShaderMaterial.new()
	mat.shader = _lod1_shader
	mat.set_shader_parameter("palette_tex", _get_lod1_palette())
	mat.set_shader_parameter("detail_tex", detail_tex)
	mat.set_shader_parameter("grime_tex", grime_tex)
	if owner_id >= 0:
		mat.set_shader_parameter("team_color", team_paint_color(owner_id))
		mat.set_shader_parameter("team_blend_t", _team_color_strength())
		_team_mats.append(mat)
	else:
		mat.set_shader_parameter("team_blend_t", 0.0)
	_lod1_mats[owner_id] = mat
	return mat


static func _team_color_strength() -> float:
	if not ResourceLoader.exists("res://scripts/gameplay/presentation.gd"):
		return 1.0
	var pres := load("res://scripts/gameplay/presentation.gd") as GDScript
	if pres != null:
		return float(pres.call("team_color_strength"))
	return 1.0


static func _tune_vehicle_silhouette(husk: Node3D, def_id: String) -> void:
	if not ResourceLoader.exists("res://scripts/gameplay/vehicle_silhouettes.gd"):
		return
	var sil := load("res://scripts/gameplay/vehicle_silhouettes.gd") as GDScript
	if sil != null:
		sil.call("tune", husk, def_id)


static func get_shadow_proxy_material() -> StandardMaterial3D:
	if _shadow_proxy_mat == null:
		_shadow_proxy_mat = StandardMaterial3D.new()
		_shadow_proxy_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_shadow_proxy_mat.albedo_color = Color(0.1, 0.1, 0.1)
	return _shadow_proxy_mat


static func team_strength_for(mat_name: String) -> float:
	if mat_name.begins_with("Paint_") or mat_name == "Radar":
		return 0.86
	if mat_name.begins_with("Canvas"):
		return 0.62
	return 0.0


static func team_paint_color(owner_id: int) -> Color:
	if owner_id == 0:
		return Color(0.14, 0.37, 0.78)
	if owner_id == 1:
		return Color(0.76, 0.14, 0.12)
	var c := WorldSpace.player_color(owner_id)
	return Color.from_hsv(c.h, clampf(c.s * 1.15, 0.0, 1.0), clampf(c.v * 0.78, 0.0, 1.0))


static func pbr_recipes() -> Dictionary:
	if not _recipes.is_empty():
		return _recipes
	_recipes = {
		"Paint_Tan": _paint(Color(0.55, 0.49, 0.36), Color(0.32, 0.31, 0.28), 0.56, 0.42),
		"Paint_Sand": _paint(Color(0.57, 0.51, 0.38), Color(0.33, 0.32, 0.29), 0.54, 0.40),
		"Paint_Olive": _paint(Color(0.25, 0.29, 0.19), Color(0.34, 0.35, 0.32), 0.62, 0.48),
		"Paint_Green": _paint(Color(0.21, 0.28, 0.19), Color(0.32, 0.34, 0.31), 0.60, 0.48),
		"Paint_Forest": _paint(Color(0.19, 0.26, 0.18), Color(0.31, 0.33, 0.30), 0.62, 0.48),
		"Paint_GreyGreen": _paint(Color(0.26, 0.30, 0.24), Color(0.35, 0.36, 0.34), 0.62, 0.46),
		"Paint_Drab": _paint(Color(0.32, 0.31, 0.22), Color(0.36, 0.35, 0.31), 0.58, 0.46),
		"Paint_Grey": _paint(Color(0.32, 0.34, 0.35), Color(0.42, 0.43, 0.44), 0.58, 0.46),
		"Paint_Yellow": _paint(Color(0.68, 0.50, 0.14), Color(0.32, 0.31, 0.28), 0.62, 0.44),
		"Paint_Block": _paint(Color(0.24, 0.27, 0.22), Color(0.38, 0.39, 0.36), 0.64, 0.48),
		"Radar": _paint(Color(0.44, 0.45, 0.43), Color(0.30, 0.31, 0.30), 0.30, 0.15, 0.0),
		"Jerrycan": _paint(Color(0.27, 0.30, 0.20), Color(0.34, 0.34, 0.32), 0.48, 0.30, 0.0),
		"Rocket_White": _paint(Color(0.75, 0.74, 0.71), Color(0.48, 0.48, 0.47), 0.22, 0.12, 0.0),
		"Shell_Olive": _paint(Color(0.24, 0.28, 0.18), Color(0.32, 0.33, 0.30), 0.32, 0.20, 0.0),
		"Steel_Dark": _metal("steel", Color(0.18, 0.19, 0.20), Color(0.42, 0.43, 0.44), 0.76, 0.36),
		"Gun_Metal": _metal("steel", Color(0.20, 0.21, 0.23), Color(0.48, 0.50, 0.52), 0.86, 0.26),
		"Rocket_Dark":
		_metal("steel", Color(0.20, 0.21, 0.23), Color(0.40, 0.41, 0.42), 0.58, 0.40),
		"Brass": _metal("steel", Color(0.68, 0.54, 0.24), Color(0.80, 0.68, 0.36), 0.90, 0.22),
		"Copper_Band":
		_metal("steel", Color(0.74, 0.36, 0.22), Color(0.84, 0.50, 0.34), 0.86, 0.26),
		"Track": _metal("track", Color(0.20, 0.19, 0.17), Color(0.46, 0.44, 0.41), 0.72, 0.34),
		"Rubber":
		{
			"family": "rubber",
			"base_color": Color(0.08, 0.085, 0.09),
			"edge_color": Color(0.16, 0.16, 0.16),
			"uv_scale": 1.65,
			"normal_strength": 0.95,
			"roughness_min": 0.82,
			"roughness_max": 0.96,
			"metallic_base": 0.0,
			"metallic_tex_weight": 0.0,
			"tex_albedo_mix": 0.32,
			"detail_contrast": 0.34,
			"edge_wear_strength": 0.08,
			"dirt_height": 0.18,
			"dirt_strength": 0.22,
			"top_dust_strength": 0.03,
		},
		"Canvas": _canvas(Color(0.45, 0.41, 0.31), Color(0.54, 0.49, 0.38)),
		"Canvas_Tan": _canvas(Color(0.52, 0.46, 0.34), Color(0.58, 0.52, 0.40)),
	}
	return _recipes


static func _get_lod1_palette() -> ImageTexture:
	if _lod1_palette != null:
		return _lod1_palette
	var img := Image.create(LOD1_PALETTE_SIZE, 4, false, Image.FORMAT_RGBAF)
	var recipes := pbr_recipes()
	for i: int in LOD1_PALETTE_ORDER.size():
		var mat_name := LOD1_PALETTE_ORDER[i]
		var base_col := Color(0.25, 0.25, 0.24)
		var edge_col := Color(0.38, 0.38, 0.36)
		var metal := 0.2
		var rough_mid := 0.72
		var team_str := team_strength_for(mat_name)
		var wear := 0.25
		var dirt := 0.30
		var top_dust := 0.12
		var dirt_h := 0.34
		var emit_lin := Color(0.0, 0.0, 0.0)
		if recipes.has(mat_name):
			var spec: Dictionary = recipes[mat_name]
			base_col = spec.get("base_color", base_col) as Color
			edge_col = spec.get("edge_color", edge_col) as Color
			metal = float(spec.get("metallic_base", metal))
			var r_min := float(spec.get("roughness_min", 0.55))
			var r_max := float(spec.get("roughness_max", 0.90))
			rough_mid = (r_min + r_max) * 0.5
			wear = float(spec.get("edge_wear_strength", wear))
			dirt = float(spec.get("dirt_strength", dirt))
			top_dust = float(spec.get("top_dust_strength", top_dust))
			dirt_h = float(spec.get("dirt_height", dirt_h))
		elif ACCENT_RECIPES.has(mat_name):
			var acc: Array = ACCENT_RECIPES[mat_name]
			base_col = acc[0] as Color
			edge_col = base_col
			metal = float(acc[1])
			rough_mid = float(acc[2])
			wear = 0.0
			dirt = 0.08
			top_dust = 0.04
			dirt_h = 0.15
			var energy := float(acc[6])
			if energy > 0.0:
				var ec := (acc[5] as Color).srgb_to_linear()
				emit_lin = Color(ec.r * energy, ec.g * energy, ec.b * energy)
		var base_lin := base_col.srgb_to_linear()
		var edge_lin := edge_col.srgb_to_linear()
		img.set_pixel(i, 0, Color(base_lin.r, base_lin.g, base_lin.b, metal))
		img.set_pixel(i, 1, Color(edge_lin.r, edge_lin.g, edge_lin.b, rough_mid))
		img.set_pixel(i, 2, Color(team_str, wear, dirt, top_dust))
		img.set_pixel(i, 3, Color(emit_lin.r, emit_lin.g, emit_lin.b, dirt_h))
	_lod1_palette = ImageTexture.create_from_image(img)
	return _lod1_palette


static func _paint(
	base: Color, edge: Color, wear: float, dirt: float, metallic := 0.0
) -> Dictionary:
	return {
		"family": "armor",
		"base_color": base,
		"edge_color": edge,
		"uv_scale": 0.68,
		"normal_strength": 0.95,
		"roughness_min": 0.62,
		"roughness_max": 0.92,
		"metallic_base": metallic,
		"metallic_tex_weight": 0.0,
		"tex_albedo_mix": 0.32,
		"detail_contrast": 0.50,
		"edge_wear_strength": wear,
		"dirt_height": 0.38,
		"dirt_strength": dirt,
		"top_dust_strength": 0.16,
	}


static func _metal(
	family: String, base: Color, edge: Color, metallic: float, r_min: float
) -> Dictionary:
	return {
		"family": family,
		"base_color": base,
		"edge_color": edge,
		"uv_scale": 1.15 if family == "steel" else 1.35,
		"normal_strength": 0.90,
		"roughness_min": r_min,
		"roughness_max": r_min + (0.42 if family == "track" else 0.30),
		"metallic_base": metallic,
		"metallic_tex_weight": 0.40,
		"tex_albedo_mix": 0.44,
		"detail_contrast": 0.40,
		"edge_wear_strength": 0.46,
		"dirt_height": 0.52 if family == "track" else 0.32,
		"dirt_strength": 0.54 if family == "track" else 0.34,
		"top_dust_strength": 0.08,
	}


static func _canvas(base: Color, edge: Color) -> Dictionary:
	return {
		"family": "canvas",
		"base_color": base,
		"edge_color": edge,
		"uv_scale": 1.40,
		"normal_strength": 0.90,
		"roughness_min": 0.84,
		"roughness_max": 0.97,
		"metallic_base": 0.0,
		"metallic_tex_weight": 0.0,
		"tex_albedo_mix": 0.55,
		"detail_contrast": 0.30,
		"edge_wear_strength": 0.06,
		"dirt_height": 0.34,
		"dirt_strength": 0.32,
		"top_dust_strength": 0.16,
	}
