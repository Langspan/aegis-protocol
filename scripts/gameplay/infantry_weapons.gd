## Faction-specific infantry weapon selection, shared 1K PBR atlas material, and grip attachment.
class_name InfantryWeapons
extends RefCounted

const WEAPON_LOD0_END := 22.0
const WEAPON_LOD0_MARGIN := 3.0

const WEAPON_PROP_BY_DEF := {
	"rifleman": "weapon_m4a1",
	"rocket_soldier": "weapon_javelin",
	"aa_soldier": "weapon_stinger",
	"sniper": "weapon_m110",
	"delta": "weapon_m4a1",
	"spetsnaz": "weapon_ak12",
}
const SHOULDER_WEAPONS := {
	"weapon_javelin": true,
	"weapon_kornet": true,
	"weapon_stinger": true,
	"weapon_igla": true,
}
const MG_WEAPONS := {
	"weapon_m249": true,
	"weapon_pkm": true,
}
const SNIPER_WEAPONS := {
	"weapon_m110": true,
	"weapon_svd": true,
}

static var _weapon_atlas_mat: StandardMaterial3D


## Releases cached shared material state (for test cleanup).
static func clear_cache() -> void:
	_weapon_atlas_mat = null


## Faction- and role-specific weapon manifest role for one soldier in a squad.
static func role_for(def_id: String, faction: String, soldier_idx: int, squad_size: int) -> String:
	var base_fac := Rules.base_faction_of(faction)
	var is_ru := base_fac == "russia" or base_fac == "iran"
	var def := Rules.get_def(def_id)
	var key := def.base_def_id if (def != null and def.base_def_id != "") else def_id
	var role := str(WEAPON_PROP_BY_DEF.get(key, ""))
	match key:
		"rifleman", "basij_militia", "irgc_infantry":
			if squad_size >= 4 and soldier_idx == 3:
				role = "weapon_pkm" if is_ru else "weapon_m249"
			elif is_ru:
				role = "weapon_ak74m" if (soldier_idx == 2 or soldier_idx == 5) else "weapon_ak12"
			else:
				role = "weapon_m4a1"
		"rocket_soldier", "toophan_team":
			role = "weapon_kornet" if is_ru else "weapon_javelin"
		"aa_soldier":
			role = "weapon_igla" if is_ru else "weapon_stinger"
		"sniper":
			role = "weapon_svd" if is_ru else "weapon_m110"
		"delta":
			role = "weapon_m4a1"
		"spetsnaz", "quds_commando":
			role = "weapon_ak12"
	return role


## Returns the single shared 1K PBR atlas material used by all 11 infantry weapons.
static func shared_material() -> StandardMaterial3D:
	if _weapon_atlas_mat != null:
		return _weapon_atlas_mat
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(1.0, 1.0, 1.0)
	mat.roughness = 0.85
	mat.metallic = 1.0
	var alb := ModelLibrary.texture_path("weapons_atlas", "albedo")
	if alb != "" and ResourceLoader.exists(alb):
		mat.albedo_texture = load(alb) as Texture2D
	var norm := ModelLibrary.texture_path("weapons_atlas", "normal")
	if norm != "" and ResourceLoader.exists(norm):
		mat.normal_enabled = true
		mat.normal_texture = load(norm) as Texture2D
		mat.normal_scale = 0.85
	var rgh := ModelLibrary.texture_path("weapons_atlas", "roughness")
	if rgh != "" and ResourceLoader.exists(rgh):
		mat.roughness_texture = load(rgh) as Texture2D
	var met := ModelLibrary.texture_path("weapons_atlas", "metallic")
	if met != "" and ResourceLoader.exists(met):
		mat.metallic_texture = load(met) as Texture2D
	_weapon_atlas_mat = mat
	return _weapon_atlas_mat


## Wraps an instantiated weapon GLB with grip offset, muzzle marker, LOD0 range, and shared atlas.
static func build_holder(prop: Node3D, prop_role: String, entry: Dictionary) -> Node3D:
	var holder := Node3D.new()
	holder.name = "WeaponHolder"
	var forward := str(entry.get("forward", "+z"))
	if forward == "+x":
		# WHY: map prop +X (barrel) -> bone +Y (aim forward), prop +Y (sights) -> bone -X (up).
		prop.basis = Basis(Vector3(0.0, 1.0, 0.0), Vector3(-1.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0))
	else:
		# WHY: map prop +Z (barrel) -> bone +Y (aim forward), prop +Y (sights) -> bone -X (up).
		prop.basis = Basis(Vector3(0.0, 0.0, -1.0), Vector3(-1.0, 0.0, 0.0), Vector3(0.0, 1.0, 0.0))
	var muzzle := Node3D.new()
	muzzle.name = "Muzzle"
	if SHOULDER_WEAPONS.has(prop_role):
		# WHY: shoulder-fired AT/AA launchers rest over the right shoulder with grip in hand.
		var is_at := prop_role == "weapon_kornet" or prop_role == "weapon_javelin"
		var s := 0.76 if is_at else 0.86
		prop.basis = prop.basis.scaled(Vector3.ONE * s)
		if prop_role == "weapon_javelin":
			prop.position = Vector3(0.06, 0.06, -0.10)
			muzzle.position = Vector3(0.06, 0.58, -0.10)
		else:
			prop.position = Vector3(-0.14, 0.04, -0.02) if is_at else Vector3(-0.10, 0.04, -0.03)
			muzzle.position = Vector3(-0.14, 0.64, -0.02) if is_at else Vector3(-0.10, 0.72, -0.03)
	elif MG_WEAPONS.has(prop_role):
		prop.basis = prop.basis.scaled(Vector3.ONE * 0.92)
		prop.position = Vector3(0.02, 0.04, 0.01)
		muzzle.position = Vector3(-0.04, 0.78, 0.01)
	elif SNIPER_WEAPONS.has(prop_role):
		prop.basis = prop.basis.scaled(Vector3.ONE * 0.92)
		prop.position = Vector3(0.03, 0.04, 0.0)
		muzzle.position = Vector3(-0.04, 0.82, 0.0)
	elif prop_role.begins_with("weapon_"):
		# WHY: origin sits at pistol grip so RightHand holds grip and LeftHand meets handguard.
		prop.basis = prop.basis.scaled(Vector3.ONE * 0.95)
		prop.position = Vector3(0.03, 0.02, 0.0)
		muzzle.position = Vector3(-0.04, 0.64, 0.0)
	else:
		prop.position = Vector3(0.04, 0.10, 0.0)
		muzzle.position = Vector3(-0.04, 0.60, 0.0)
	var shared_mat := shared_material() if prop_role.begins_with("weapon_") else null
	for ch: Node in prop.find_children("*", "GeometryInstance3D", true, false):
		_configure_weapon_mesh(ch as GeometryInstance3D, shared_mat)
	if prop is GeometryInstance3D:
		_configure_weapon_mesh(prop as GeometryInstance3D, shared_mat)
	holder.add_child(prop)
	holder.add_child(muzzle)
	return holder


static func _configure_weapon_mesh(gi: GeometryInstance3D, shared_mat: Material) -> void:
	gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# WHY: weapons show only at LOD0 close range (<= 22 m) so 40 m strategic battles stay >=60 fps.
	gi.visibility_range_begin = 0.0
	gi.visibility_range_end = WEAPON_LOD0_END
	gi.visibility_range_begin_margin = 0.0
	gi.visibility_range_end_margin = WEAPON_LOD0_MARGIN
	gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	if shared_mat != null and gi is MeshInstance3D:
		var mi := gi as MeshInstance3D
		if mi.mesh != null:
			for s: int in mi.mesh.get_surface_count():
				mi.set_surface_override_material(s, shared_mat)
