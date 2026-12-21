## Cached national uniform camo ShaderMaterials and close-up headgear accents
## layered onto the rigged Grab3D soldier models via NationalUniformSpecs.
class_name NationalUniforms
extends RefCounted

const TEX_DIR := "res://assets/textures/infantry/"
const LOD0_ZONES_TEX := "soldier_lod0_zones.png"
const LOD1_ZONES_TEX := "soldier_lod1_zones.png"
const HEADGEAR_LOD0_END := 22.0
const HEAD_PITCH_ALIGN := -0.6435

static var _textures: Dictionary[String, Texture2D] = {}
static var _mats: Dictionary[String, ShaderMaterial] = {}
static var _headgear_meshes: Dictionary[String, Mesh] = {}
static var _headgear_mats: Dictionary[String, StandardMaterial3D] = {}


## Releases cached national uniform materials, textures, and headgear meshes.
static func clear_cache() -> void:
	_textures.clear()
	_mats.clear()
	_headgear_meshes.clear()
	_headgear_mats.clear()


## True when `role` is a configured national infantry variant.
static func is_national_role(role: String) -> bool:
	return NationalUniformSpecs.SPECS.has(role)


## Returns all configured national soldier variant role names.
static func all_roles() -> Array[String]:
	var out: Array[String] = []
	for k: String in NationalUniformSpecs.SPECS:
		out.append(k)
	return out


## Returns the spec dictionary for a national soldier role (empty if unknown).
static func spec_for(role: String) -> Dictionary:
	return NationalUniformSpecs.SPECS.get(role, {}) as Dictionary


## Returns a regional skin tone preset Vector4 if defined for `role`, else null.
static func skin_preset_for(role: String, idx: int) -> Variant:
	var spec := spec_for(role)
	if spec.is_empty():
		return null
	var group := str(spec.get("skin_group", ""))
	if not NationalUniformSpecs.REGIONAL_SKIN_PRESETS.has(group):
		return null
	var list: Array = NationalUniformSpecs.REGIONAL_SKIN_PRESETS[group]
	return list[absi(idx) % list.size()]


## Returns the shared cached ShaderMaterial for a national uniform variant (LOD0 or LOD1).
static func material_for(
	role: String,
	src: StandardMaterial3D,
	shader: Shader,
	weave_tex: Texture2D,
	biome: String,
	is_lod1: bool
) -> ShaderMaterial:
	var spec := spec_for(role)
	if spec.is_empty() or src == null or src.albedo_texture == null or shader == null:
		return null
	var key := "%s:%s:%s" % [role, biome, "lod1" if is_lod1 else "lod0"]
	if _mats.has(key):
		return _mats[key]
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("albedo_tex", src.albedo_texture)
	if src.normal_texture != null:
		mat.set_shader_parameter("normal_tex", src.normal_texture)
	var orm := src.roughness_texture if src.roughness_texture != null else src.ao_texture
	if orm != null:
		mat.set_shader_parameter("orm_tex", orm)
	mat.set_shader_parameter("weave_normal_tex", weave_tex)
	mat.set_shader_parameter("weave_uv_scale", 12.0 if is_lod1 else 26.0)
	mat.set_shader_parameter("weave_strength", 0.0 if is_lod1 else 0.34)
	mat.set_shader_parameter("normal_strength", 0.85 if is_lod1 else 1.0)
	mat.set_shader_parameter("woodland_mix", 0.0)
	mat.set_shader_parameter("preserve_skin", 1.0 if is_lod1 else 0.0)
	mat.set_shader_parameter("national_mix", 1.0)
	mat.set_shader_parameter("camo_tex", _tex(str(spec["camo_tex"])))
	mat.set_shader_parameter("zone_mask_tex", _tex(LOD1_ZONES_TEX if is_lod1 else LOD0_ZONES_TEX))
	mat.set_shader_parameter("camo_uv_scale", float(spec["camo_scale"]))
	mat.set_shader_parameter("helmet_color", spec["helmet_color"] as Color)
	mat.set_shader_parameter("helmet_camo_mix", float(spec["helmet_camo_mix"]))
	mat.set_shader_parameter("kit_color", spec["kit_color"] as Color)
	mat.set_shader_parameter("kit_camo_mix", float(spec["kit_camo_mix"]))
	mat.set_shader_parameter("boot_color", spec["boot_color"] as Color)
	mat.set_shader_parameter("civilian_mix", float(spec["civilian_mix"]))
	mat.set_shader_parameter(
		"dust_color",
		(
			InfantryMaterials.DUST_COLOR_TEMPERATE
			if biome == "temperate"
			else InfantryMaterials.DUST_COLOR_DESERT_RU
		)
	)
	_mats[key] = mat
	return mat


## Attaches close-up (<= 22 m) national headgear accent meshes to the soldier's Head bone.
static func ensure_headgear(soldier: Node3D, skel: Skeleton3D, role: String) -> void:
	var spec := spec_for(role)
	var style := str(spec.get("headgear", ""))
	if style == "" or skel == null:
		return
	if skel.get_node_or_null("NationalHeadgearAttachment") != null:
		return
	if skel.find_bone("Head") < 0:
		return
	var att := BoneAttachment3D.new()
	att.name = "NationalHeadgearAttachment"
	att.bone_name = "Head"
	var inv := 1.0 / maxf(_ancestor_scale(skel, soldier), 0.001)
	var holder := Node3D.new()
	holder.name = "NationalHeadgear"
	holder.rotation.x = HEAD_PITCH_ALIGN
	holder.scale = Vector3.ONE * inv
	var col := spec.get("headgear_color", Color(0.26, 0.30, 0.22)) as Color
	_populate_headgear(holder, role, style, col)
	att.add_child(holder)
	skel.add_child(att)


static func _populate_headgear(holder: Node3D, role: String, style: String, col: Color) -> void:
	var mat := _headgear_material(role, col, style == "steel_pot")
	match style:
		"steel_pot":
			# WHY: rounded Soviet/KPA SSh-68 steel dome sits smoothly over the modern railed helmet.
			var dome := _hg_mesh_instance(
				"SteelDome", _mesh_sphere("steel_dome", 0.124, 0.192), mat
			)
			dome.position = Vector3(0.0, 0.128, 0.012)
			dome.scale = Vector3(1.01, 0.86, 1.12)
			holder.add_child(dome)
			var rim := _hg_mesh_instance(
				"SteelRim", _mesh_band("steel_rim", 0.122, 0.129, 0.026), mat
			)
			rim.position = Vector3(0.0, 0.100, 0.010)
			rim.scale = Vector3(1.02, 1.0, 1.13)
			holder.add_child(rim)
		"patka":
			# WHY: iconic Indian Army Patka padded wrap hugs lower helmet while camo crown shows above.
			var band := _hg_mesh_instance(
				"PatkaBand", _mesh_band("patka", 0.122, 0.126, 0.058), mat
			)
			band.position = Vector3(0.0, 0.114, 0.012)
			band.scale = Vector3(1.02, 1.0, 1.13)
			holder.add_child(band)
		"nvg_ops":
			# WHY: dual-tube night-vision goggles mounted on the front brow of Quds Force helmets.
			var mount := _hg_mesh_instance(
				"NvgMount", _mesh_box("nvg_mnt", 0.062, 0.032, 0.042), mat
			)
			mount.position = Vector3(0.0, 0.122, 0.142)
			holder.add_child(mount)
			var lens_mat := _headgear_material("nvg_lens", Color(0.06, 0.22, 0.16), true)
			for side: float in [-0.028, 0.028]:
				var tube := _hg_mesh_instance(
					"NvgTube", _mesh_cyl("nvg_tube", 0.015, 0.015, 0.064), lens_mat
				)
				tube.rotation.x = PI * 0.5
				tube.position = Vector3(side, 0.110, 0.168)
				holder.add_child(tube)
		"militia_band":
			# WHY: woven cloth headband on brow + muted neck shemagh distinguish Basij irregulars.
			var hb := _hg_mesh_instance(
				"MilitiaBand", _mesh_band("militia_band", 0.119, 0.121, 0.030), mat
			)
			hb.position = Vector3(0.0, 0.116, 0.012)
			hb.scale = Vector3(1.01, 1.0, 1.12)
			holder.add_child(hb)
			var scarf_mat := _headgear_material("basij_scarf", Color(0.24, 0.21, 0.16), false)
			var scarf := _hg_mesh_instance(
				"ShemaghCollar", _mesh_band("shemagh", 0.088, 0.098, 0.056), scarf_mat
			)
			scarf.position = Vector3(0.0, -0.038, 0.010)
			holder.add_child(scarf)


static func _hg_mesh_instance(node_name: String, mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# WHY: hide close-up headgear at >= 22 m so strategic TeamHelmetCover reads cleanly at 40 m.
	mi.visibility_range_begin = 0.0
	mi.visibility_range_end = HEADGEAR_LOD0_END
	mi.visibility_range_end_margin = 2.5
	mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	return mi


static func _headgear_material(key: String, col: Color, semi_gloss: bool) -> StandardMaterial3D:
	if not _headgear_mats.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = col
		mat.roughness = 0.54 if semi_gloss else 0.86
		mat.metallic = 0.12 if semi_gloss else 0.0
		_headgear_mats[key] = mat
	return _headgear_mats[key]


static func _mesh_band(key: String, r_top: float, r_bot: float, h: float) -> CylinderMesh:
	if not _headgear_meshes.has(key):
		var m := CylinderMesh.new()
		m.top_radius = r_top
		m.bottom_radius = r_bot
		m.height = h
		m.radial_segments = 16
		m.rings = 1
		m.cap_top = false
		m.cap_bottom = false
		_headgear_meshes[key] = m
	return _headgear_meshes[key] as CylinderMesh


static func _mesh_cyl(key: String, r_top: float, r_bot: float, h: float) -> CylinderMesh:
	if not _headgear_meshes.has(key):
		var m := CylinderMesh.new()
		m.top_radius = r_top
		m.bottom_radius = r_bot
		m.height = h
		m.radial_segments = 14
		m.rings = 1
		_headgear_meshes[key] = m
	return _headgear_meshes[key] as CylinderMesh


static func _mesh_sphere(key: String, r: float, h: float) -> SphereMesh:
	if not _headgear_meshes.has(key):
		var m := SphereMesh.new()
		m.radius = r
		m.height = h
		m.radial_segments = 14
		m.rings = 7
		_headgear_meshes[key] = m
	return _headgear_meshes[key] as SphereMesh


static func _mesh_box(key: String, sx: float, sy: float, sz: float) -> BoxMesh:
	if not _headgear_meshes.has(key):
		var m := BoxMesh.new()
		m.size = Vector3(sx, sy, sz)
		_headgear_meshes[key] = m
	return _headgear_meshes[key] as BoxMesh


static func _ancestor_scale(node: Node3D, stop_at: Node3D) -> float:
	var total := 1.0
	var cur: Node = node
	while cur != null and cur != stop_at:
		if cur is Node3D:
			total *= (cur as Node3D).scale.x
		cur = cur.get_parent()
	return total


static func _tex(file_name: String) -> Texture2D:
	if not _textures.has(file_name):
		var path := TEX_DIR + file_name
		if ResourceLoader.exists(path):
			_textures[file_name] = load(path) as Texture2D
	return _textures.get(file_name, null)
