## Verifies all 24 vetted Sketchfab CC-BY 4.0 roster models and infantry weapons:
## manifest paths, LOD0/LOD1 tri budgets, Hull/Turret/Gun/Muzzle/Wheel/Rotor/Prop nodes,
## faction-specific model mapping, shared 1K weapon atlas material, hand-bone attachment,
## and LOD0-only (<= 22 m) weapon visibility.
extends TestCase

const MAX_VEHICLE_LOD0_TRIS := 40000
const MAX_MQ9_LOD0_TRIS := 25000
const MAX_WEAPON_LOD0_TRIS := 4000
const VEHICLE_ROLES: Array[String] = [
	"ifv",
	"ifv_ru",
	"tos1a",
	"rocket_artillery",
	"ballistic_launcher",
	"sam_launcher",
	"aa_vehicle",
	"recon_ru",
]
const TURRETED_ROLES: Array[String] = [
	"ifv",
	"ifv_ru",
	"tos1a",
	"rocket_artillery",
	"sam_launcher",
	"aa_vehicle",
	"recon_ru",
]
const WHEELED_COUNTS := {
	"rocket_artillery": 6,
	"ballistic_launcher": 8,
	"aa_vehicle": 8,
	"recon_ru": 4,
}
const AIRCRAFT_ROLES: Array[String] = [
	"transport_helicopter",
	"transport_heli_ru",
	"attack_drone",
	"loitering_munition",
	"tomahawk",
]
const WEAPON_NAMES: Array[String] = [
	"m4a1",
	"ak74m",
	"ak12",
	"javelin",
	"kornet",
	"stinger",
	"igla",
	"svd",
	"m110",
	"pkm",
	"m249",
]


func test_sketchfab_vehicles_and_aircraft_meet_budgets_and_node_hierarchies() -> void:
	ModelLibrary.clear_cache()
	var manifest := ModelLibrary.manifest()
	for role: String in VEHICLE_ROLES:
		check(manifest.has(role), "manifest missing vehicle role: %s" % role)
		var entry: Dictionary = manifest.get(role, {})
		var hq_path := str(entry.get("path", ""))
		var lod1_path := str(entry.get("lod1", ""))
		var prefab_path := str(entry.get("prefab", ""))
		check(ResourceLoader.exists(hq_path), "%s HQ missing: %s" % [role, hq_path])
		check(ResourceLoader.exists(lod1_path), "%s LOD1 missing: %s" % [role, lod1_path])
		check(ResourceLoader.exists(prefab_path), "%s prefab missing: %s" % [role, prefab_path])
		var hq_info := _inspect_scene(hq_path)
		var lod1_info := _inspect_scene(lod1_path)
		check(not bool(hq_info["has_vehicle_body"]), "%s HQ must not import VehicleBody3D" % role)
		var hq_tris := int(hq_info["tris"])
		var lod1_tris := int(lod1_info["tris"])
		check(
			hq_tris > 1000 and hq_tris <= MAX_VEHICLE_LOD0_TRIS,
			"%s LOD0 tris %d must be <= %d" % [role, hq_tris, MAX_VEHICLE_LOD0_TRIS]
		)
		var ratio := float(lod1_tris) / maxf(float(hq_tris), 1.0)
		check(
			ratio >= 0.35 and ratio <= 0.55,
			"%s LOD1 ratio %.1f%% must be in 35-55%%" % [role, ratio * 100.0]
		)
		check(bool(hq_info["has_hull"]), "%s HQ must have Hull node" % role)
		if TURRETED_ROLES.has(role):
			check(
				bool(hq_info["has_turret_chain"]) and bool(lod1_info["has_turret_chain"]),
				"%s HQ and LOD1 must expose Hull/Turret/Gun/Muzzle" % role
			)
		if role == "aa_vehicle":
			check(bool(hq_info["has_aa_radar"]), "Pantsir HQ must expose AaRadarBar node")
		if WHEELED_COUNTS.has(role):
			var want_w := int(WHEELED_COUNTS[role])
			check_eq(
				int(hq_info["wheels"]),
				want_w,
				"%s HQ should have %d separate Wheel_* nodes" % [role, want_w]
			)

	for role: String in AIRCRAFT_ROLES:
		check(manifest.has(role), "manifest missing aircraft/missile role: %s" % role)
		var entry: Dictionary = manifest.get(role, {})
		var path := str(entry.get("path", ""))
		check(ResourceLoader.exists(path), "%s GLB missing: %s" % [role, path])
		var info := _inspect_scene(path)
		var tris := int(info["tris"])
		var max_tris := MAX_MQ9_LOD0_TRIS if role == "attack_drone" else MAX_VEHICLE_LOD0_TRIS
		check(
			tris > 500 and tris <= max_tris,
			"%s LOD0 tris %d must be <= %d" % [role, tris, max_tris]
		)
		if role == "transport_helicopter" or role == "transport_heli_ru":
			check(
				bool(info["has_rotors"]),
				"%s must expose separate Main_Rotor and Tail_Rotor nodes" % role
			)
			var lod1_p := str(entry.get("lod1", ""))
			check(ResourceLoader.exists(lod1_p), "%s LOD1 missing: %s" % [role, lod1_p])
		if role == "attack_drone":
			check(bool(info["has_prop"]), "MQ-9 Reaper must expose spinning rear Prop node")
			var lod1_d := str(entry.get("lod1", ""))
			check(ResourceLoader.exists(lod1_d), "MQ-9 Reaper LOD1 missing: %s" % lod1_d)
			var lod1_d_info := _inspect_scene(lod1_d)
			check(
				bool(lod1_d_info["has_shadow_proxy"]),
				"MQ-9 Reaper LOD1 must expose a ShadowProxy mesh"
			)
		if role == "loitering_munition":
			check(bool(info["has_pusher_prop"]), "Geran-2 must expose PusherProp node")
	ModelLibrary.clear_cache()


func test_faction_specific_model_roles_map_distinct_us_and_russia_assets() -> void:
	ModelLibrary.clear_cache()
	check_eq(ModelLibrary.role_for_def("ifv", "usa"), "ifv", "US IFV uses Bradley")
	check_eq(ModelLibrary.role_for_def("ifv", "russia"), "ifv_ru", "Russia IFV uses BMP-3")
	check_eq(ModelLibrary.role_for_def("scout_car", "usa"), "recon", "US scout uses JLTV")
	check_eq(ModelLibrary.role_for_def("scout_car", "russia"), "recon_ru", "Russia scout uses Tigr")
	check_eq(
		ModelLibrary.role_for_def("transport_heli", "usa"),
		"transport_helicopter",
		"US transport heli uses UH-60"
	)
	check_eq(
		ModelLibrary.role_for_def("transport_heli", "russia"),
		"transport_heli_ru",
		"Russia transport heli uses Mi-8"
	)
	check_eq(
		ModelLibrary.role_for_def("tos1", "russia"), "tos1a", "TOS-1A uses dedicated tracked model"
	)
	check_eq(ModelLibrary.role_for_def("sam_site", "usa"), "sam_launcher", "US SAM uses Patriot")
	check_eq(ModelLibrary.role_for_def("sam_site", "russia"), "sam_site", "Russia SAM keeps S-400")

	var sim := SimHelpers.new_match(7, [false, false])
	for def_id: String in ["ifv", "scout_car", "transport_heli"]:
		var us_u := sim.spawn_unit(def_id, 0, Vector2i(20, 20))
		var ru_u := sim.spawn_unit(def_id, 1, Vector2i(24, 20))
		var us_v := EntityView.new()
		var ru_v := EntityView.new()
		us_v.setup(us_u, null, "usa")
		ru_v.setup(ru_u, null, "russia")
		var us_hull := us_v.model.find_child("Hull", true, false) as MeshInstance3D
		var ru_hull := ru_v.model.find_child("Hull", true, false) as MeshInstance3D
		check(
			us_hull != null and ru_hull != null and us_hull.mesh != ru_hull.mesh,
			"%s US and Russia views must instantiate distinct faction Hull meshes" % def_id
		)
		if def_id == "transport_heli":
			var ru_disc := ru_v.model.find_child("MainRotorDisc", true, false) as MeshInstance3D
			check(ru_disc != null, "Russian Mi-8 should attach motion-blurred MainRotorDisc")
		us_v.free()
		ru_v.free()

	var b2_m := ModelLibrary.build(Rules.get_def("b2"), "usa")
	var geran_m := ModelLibrary.build(Rules.get_def("geran"), "russia")
	var reaper_u := sim.spawn_unit("reaper", 0, Vector2i(22, 22))
	var reaper_v := EntityView.new()
	reaper_v.setup(reaper_u, null, "usa")
	var reaper_prop := reaper_v.model.find_child("Prop", true, false) as Node3D
	check(reaper_prop != null, "MQ-9 Reaper view should expose rear Prop node")
	var prop_z0 := reaper_prop.rotation.z if reaper_prop != null else 0.0
	reaper_v.update_from(reaper_u, 1.0, 0.1, sim)
	check(
		reaper_prop != null and not is_equal_approx(reaper_prop.rotation.z, prop_z0),
		"MQ-9 Reaper Prop node should spin on EntityView.update_from"
	)
	reaper_v.free()
	check(
		b2_m.find_child("B2Spirit", true, false) != null,
		"B-2 superweapon should build the procedural B-2 Spirit model"
	)
	check(
		geran_m.find_child("PusherProp", true, false) != null,
		"Geran-2 should build imported Shahed/Geran model with spinning PusherProp"
	)
	b2_m.free()
	geran_m.free()
	ModelLibrary.clear_cache()


func test_infantry_weapons_meet_budget_share_1k_atlas_and_attach_to_hand_bone() -> void:
	ModelLibrary.clear_cache()
	var manifest := ModelLibrary.manifest()
	for wname: String in WEAPON_NAMES:
		var role := "weapon_" + wname
		check(manifest.has(role), "manifest missing weapon role: %s" % role)
		var path := "res://assets/models/weapons/%s.glb" % wname
		check(ResourceLoader.exists(path), "weapon GLB missing: %s" % path)
		var info := _inspect_scene(path)
		var tris := int(info["tris"])
		check(
			tris > 200 and tris <= MAX_WEAPON_LOD0_TRIS,
			"weapon %s tris %d must be <= %d" % [wname, tris, MAX_WEAPON_LOD0_TRIS]
		)

	var shared_mat := SquadAnimator.shared_weapon_material()
	check(shared_mat != null, "shared weapon atlas material should build")
	check(
		shared_mat.albedo_texture != null and shared_mat.albedo_texture.get_width() == 1024,
		"shared weapon atlas should be 1024px"
	)

	check_eq(SquadAnimator.weapon_role_for("rifleman", "usa", 0, 6), "weapon_m4a1", "US rifle M4A1")
	check_eq(SquadAnimator.weapon_role_for("rifleman", "usa", 3, 6), "weapon_m249", "US MG M249")
	check_eq(SquadAnimator.weapon_role_for("rifleman", "russia", 0, 6), "weapon_ak12", "RU AK-12")
	check_eq(SquadAnimator.weapon_role_for("rifleman", "russia", 2, 6), "weapon_ak74m", "RU AK-74M")
	check_eq(SquadAnimator.weapon_role_for("rifleman", "russia", 3, 6), "weapon_pkm", "RU MG PKM")
	check_eq(
		SquadAnimator.weapon_role_for("rocket_soldier", "usa", 0, 3),
		"weapon_javelin",
		"US AT Javelin"
	)
	check_eq(
		SquadAnimator.weapon_role_for("rocket_soldier", "russia", 0, 3),
		"weapon_kornet",
		"RU Kornet"
	)
	check_eq(
		SquadAnimator.weapon_role_for("aa_soldier", "usa", 0, 3), "weapon_stinger", "US Stinger"
	)
	check_eq(
		SquadAnimator.weapon_role_for("aa_soldier", "russia", 0, 3), "weapon_igla", "Russia Igla"
	)
	check_eq(SquadAnimator.weapon_role_for("sniper", "usa", 0, 3), "weapon_m110", "US M110")
	check_eq(SquadAnimator.weapon_role_for("sniper", "russia", 0, 3), "weapon_svd", "Russia SVD")

	var sim := SimHelpers.new_match(7, [false, false])
	var mat_ids: Dictionary[int, bool] = {}
	for pair: Array in [
		["rifleman", 0, "usa", 6],
		["rifleman", 1, "russia", 6],
		["rocket_soldier", 0, "usa", 3],
		["rocket_soldier", 1, "russia", 3],
		["aa_soldier", 0, "usa", 3],
		["aa_soldier", 1, "russia", 3],
		["sniper", 0, "usa", 3],
		["sniper", 1, "russia", 3],
	]:
		var unit := sim.spawn_unit(str(pair[0]), int(pair[1]), Vector2i(20, 20))
		var view := EntityView.new()
		view.setup(unit, null, str(pair[2]))
		var atts := view.model.find_children("WeaponAttachment", "BoneAttachment3D", true, false)
		check_eq(
			atts.size(),
			int(pair[3]),
			"%s (%s) should attach weapons to right hand bone" % [pair[0], pair[2]]
		)
		for att_n: Node in atts:
			var att := att_n as BoneAttachment3D
			check(att.bone_name != "", "WeaponAttachment must bind a skeleton hand bone")
			for mi_n: Node in att.find_children("*", "MeshInstance3D", true, false):
				var mi := mi_n as MeshInstance3D
				if mi.name == "MuzzleFlash":
					continue
				check(
					mi.visibility_range_end > 0.0 and mi.visibility_range_end <= 22.0,
					"weapon mesh must hide past LOD0 range (<= 22 m)"
				)
				var mat := mi.get_active_material(0)
				if mat != null:
					mat_ids[mat.get_instance_id()] = true
		view.free()
	check_eq(mat_ids.size(), 1, "all 11 infantry weapons must share 1 single 1K atlas material")
	ModelLibrary.clear_cache()


func _inspect_scene(path: String) -> Dictionary:
	var packed := load(path) as PackedScene
	if packed == null:
		return {"tris": 0}
	var inst := packed.instantiate()
	var tris := 0
	var wheels := 0
	for n: Node in inst.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.name.begins_with("ShadowProxy") or mi.name.begins_with("TurretShadowProxy"):
			continue
		if mi.name.begins_with("Wheel_"):
			wheels += 1
		var am := mi.mesh as ArrayMesh
		if am != null:
			for s: int in am.get_surface_count():
				var il := am.surface_get_array_index_len(s)
				var cnt := il if il > 0 else am.surface_get_array_len(s)
				tris += Fx.div(cnt, 3)
	var hull := inst.find_child("Hull", true, false)
	var turret := inst.find_child("Turret", true, false)
	var gun := turret.get_node_or_null("Gun") if turret != null else null
	var muzzle := gun.get_node_or_null("Muzzle") if gun != null else null
	var main_r := inst.find_child("Main_Rotor", true, false)
	var tail_r := inst.find_child("Tail_Rotor", true, false)
	var out := {
		"tris": tris,
		"wheels": wheels,
		"has_vehicle_body": not inst.find_children("*", "VehicleBody3D", true, false).is_empty(),
		"has_hull": hull != null,
		"has_turret_chain": hull != null and turret != null and gun != null and muzzle != null,
		"has_aa_radar": inst.find_child("AaRadarBar", true, false) != null,
		"has_rotors": main_r != null and tail_r != null,
		"has_pusher_prop": inst.find_child("PusherProp", true, false) != null,
		"has_prop": inst.find_child("Prop", true, false) != null,
		"has_shadow_proxy": inst.find_child("ShadowProxy", true, false) != null,
	}
	inst.free()
	return out
