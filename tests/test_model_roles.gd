## Data-driven checks that every unit's model role matches its simulation class
## (infantry/vehicle/heli/jet/drone/building), batch/loitering munitions are small,
## and armed AA vehicles never fall back to unarmed utility trucks.
extends TestCase

const UNARMED_UTILITY_ROLES := {"light_utility": true, "cargo_truck": true}


## Verifies every unit/building across all 13 nations resolves to a role of matching class.
func test_every_unit_model_role_class_matches_data_class() -> void:
	ModelLibrary.clear_cache()
	var manifest := ModelLibrary.manifest()
	var all_ids := Rules.all_ids()
	check(all_ids.size() >= 150, "expected >= 150 defs in roster, got %d" % all_ids.size())
	for did: String in all_ids:
		var def := Rules.get_def(did)
		check(def != null, "def '%s' exists" % did)
		if def == null:
			continue
		var factions_to_check: Array[String] = ["usa", "russia", "iran"]
		if def.faction != "":
			factions_to_check = [def.faction]
		var data_class := ModelRoles.unit_class_of(def)
		for fac: String in factions_to_check:
			var role := ModelLibrary.role_for_def(did, fac)
			var role_class := ModelRoles.role_class_of(role)
			check(
				role_class != "",
				(
					"def '%s' (%s) resolved role '%s' missing from ModelRoles.ROLE_CLASS"
					% [did, fac, role]
				)
			)
			check(
				ModelRoles.role_matches_unit_class(role, def),
				(
					"def '%s' (%s) data class '%s' mismatches role '%s' (class '%s')"
					% [did, fac, data_class, role, role_class]
				)
			)
			var resolved_manifest := str(ModelLibrary.FALLBACK_ROLE.get(role, role))
			check(
				manifest.has(resolved_manifest) or role == "b2",
				"def '%s' (%s) role '%s' missing from manifest.json" % [did, fac, resolved_manifest]
			)
		var sample_fac := factions_to_check[0]
		var built := ModelLibrary.build(def, sample_fac)
		check(built != null and built.get_child_count() > 0, "def '%s' builds 3D model" % did)
		if built != null:
			var has_soldier := built.get_node_or_null("Soldier_0") != null
			check_eq(
				has_soldier,
				data_class == "infantry",
				(
					"def '%s' (class '%s') Soldier_0 presence matches infantry class"
					% [did, data_class]
				)
			)
			built.free()
	ModelLibrary.clear_cache()


## Verifies every kamikaze / batch air munition uses a small loitering-drone role and scale.
func test_loitering_and_batch_munitions_use_small_drone_models() -> void:
	ModelLibrary.clear_cache()
	var min_jet_len := 999.0
	var checked_loitering := 0
	for did: String in Rules.all_ids():
		var def := Rules.get_def(did)
		if def != null and def.is_jet():
			min_jet_len = minf(min_jet_len, ModelRoles.length_for_def(def))
	check(min_jet_len >= 3.0, "jets should be >= 3.0 m long (min=%.2f)" % min_jet_len)

	for did: String in Rules.all_ids():
		var def := Rules.get_def(did)
		if def == null or not ModelRoles.is_loitering_munition(def):
			continue
		checked_loitering += 1
		var fac := def.faction if def.faction != "" else "usa"
		var role := ModelLibrary.role_for_def(did, fac)
		check(
			ModelRoles.LOITERING_ROLES.has(role),
			"loitering/batch munition '%s' must use a loitering role, got '%s'" % [did, role]
		)
		var target_len := ModelRoles.length_for_def(def)
		check(
			target_len > 0.4 and target_len <= ModelRoles.MAX_LOITERING_LENGTH,
			(
				"loitering munition '%s' length %.2f m must be in (0.4, %.2f]"
				% [did, target_len, ModelRoles.MAX_LOITERING_LENGTH]
			)
		)
		check(
			target_len < min_jet_len * 0.45,
			(
				"loitering munition '%s' (%.2f m) must be much smaller than jets (%.2f m)"
				% [did, target_len, min_jet_len]
			)
		)
		var built := ModelLibrary.build(def, fac)
		var box := _measure_world_aabb(built)
		built.free()
		check(
			box.size.z <= ModelRoles.MAX_LOITERING_LENGTH + 0.15,
			(
				"loitering munition '%s' built 3D Z-size %.2f m must stay small (<= %.2f m)"
				% [did, box.size.z, ModelRoles.MAX_LOITERING_LENGTH + 0.15]
			)
		)
	check(
		checked_loitering >= 6,
		"expected >= 6 loitering/batch munitions, got %d" % checked_loitering
	)
	ModelLibrary.clear_cache()


## Verifies class scale bands and armed AA vehicles never fall back to unarmed utility trucks.
func test_model_role_scales_and_combat_vehicle_classes() -> void:
	ModelLibrary.clear_cache()
	for did: String in Rules.all_ids():
		var def := Rules.get_def(did)
		if def == null or def.is_building() or def.category == EntityDef.Category.INFANTRY:
			continue
		var fac := def.faction if def.faction != "" else "usa"
		var role := ModelLibrary.role_for_def(did, fac)
		var length := ModelRoles.length_for_def(def)
		if def.is_jet():
			check(
				length >= 3.0 and length <= 4.5, "jet '%s' len %.2f in [3.0, 4.5]" % [did, length]
			)
		elif def.is_heli():
			check(
				length >= 3.0 and length <= 5.0, "heli '%s' len %.2f in [3.0, 5.0]" % [did, length]
			)
		elif def.is_drone() and not ModelRoles.is_loitering_munition(def):
			check(
				length >= 1.1 and length <= 2.2, "UCAV '%s' len %.2f in [1.1, 2.2]" % [did, length]
			)
		elif def.category == EntityDef.Category.VEHICLE:
			check(
				length >= 1.5 and length <= 3.2,
				"vehicle '%s' len %.2f in [1.5, 3.2]" % [did, length]
			)
			if def.hits_air and def.has_weapon():
				check(
					not UNARMED_UTILITY_ROLES.has(role),
					"anti-air vehicle '%s' must not use unarmed utility role '%s'" % [did, role]
				)
	ModelLibrary.clear_cache()


## Verifies unit-to-role mappings for the 8 realmodels1 vehicles and aircraft.
func test_realmodels1_unit_to_role_mappings() -> void:
	ModelLibrary.clear_cache()
	check_eq(ModelLibrary.role_for_def("t14_armata", "russia"), "t14_armata", "T-14 Armata")
	check_eq(ModelLibrary.role_for_def("bmpt", "russia"), "bmpt", "BMPT Terminator")
	check_eq(ModelLibrary.role_for_def("tor_m2", "russia"), "tor_m2", "Tor-M2")
	check_eq(ModelLibrary.role_for_def("m109a7", "usa"), "m109a7", "M109A7 Paladin")
	for sph_id: String in ["raad2", "as90", "firtina", "k9_vajra", "krab"]:
		var def := Rules.get_def(sph_id)
		check(def != null, "tracked SPH def '%s' exists" % sph_id)
		if def != null:
			check_eq(
				ModelLibrary.role_for_def(sph_id, def.faction),
				"m109a7",
				"tracked 155 mm SPH '%s' uses m109a7 model" % sph_id
			)
	check_eq(
		ModelLibrary.role_for_def("caesar_sph", "france"),
		"g6",
		"wheeled CAESAR SPH uses wheeled g6 SPH"
	)
	check_eq(ModelLibrary.role_for_def("su57", "russia"), "su57", "Su-57 Felon")
	check_eq(ModelLibrary.role_for_def("f15ex", "usa"), "f15ex", "F-15EX Eagle II")
	check_eq(ModelLibrary.role_for_def("tb2_bayraktar", "turkey"), "tb2_bayraktar", "Bayraktar TB2")
	check_eq(ModelLibrary.role_for_def("ababil3", "iran"), "tb2_bayraktar", "Ababil-3 Drone")
	check_eq(
		ModelLibrary.role_for_def("attack_heli", "russia"),
		"attack_heli_ru",
		"Russia attack_heli uses Ka-52"
	)
	check_eq(
		ModelLibrary.role_for_def("attack_heli", "belarus"),
		"attack_heli_ru",
		"Belarus Russian-kit attack_heli inherits Ka-52"
	)
	check_eq(
		ModelLibrary.role_for_def("attack_heli", "north_korea"),
		"attack_heli_ru",
		"North Korea Russian-kit attack_heli inherits Ka-52"
	)
	for apache_fac: String in ["usa", "iran", "china", "india", "uk", "poland", "turkey"]:
		check_eq(
			ModelLibrary.role_for_def("attack_heli", apache_fac),
			"attack_helicopter",
			"%s attack_heli keeps Apache/single-rotor model" % apache_fac
		)
	ModelLibrary.clear_cache()


## Verifies unit-to-role mappings for the 5 realmodels3 heavy ground vehicles.
func test_realmodels3_heavy_vehicles_unit_to_role_mappings() -> void:
	ModelLibrary.clear_cache()
	check_eq(ModelLibrary.role_for_def("altay", "turkey"), "altay", "Turkey Altay MBT")
	check_eq(ModelLibrary.role_for_def("leclerc_xlr", "france"), "leclerc", "France Leclerc XLR")
	check_eq(ModelLibrary.role_for_def("t84_oplot", "ukraine"), "oplot", "Ukraine BM Oplot-M")
	check_eq(ModelLibrary.role_for_def("pzh2000", "germany"), "pzh2000", "Germany PzH 2000 SPH")
	check_eq(ModelLibrary.role_for_def("buk_mb3k", "belarus"), "buk", "Belarus Buk-MB3K SAM")
	check_eq(ModelLibrary.role_for_def("akash_sam", "india"), "buk", "India Akash SAM stand-in")
	check_eq(
		ModelLibrary.role_for_def("kirpi", "turkey"),
		"typhoon_mrap",
		"Turkey Kirpi uses typhoon_mrap MRAP stand-in"
	)
	ModelLibrary.clear_cache()


## Verifies unit-to-role mappings for the 4 realmodels2 aircraft (AH-1Z, Mi-28NM, J-20, Su-22).
func test_realmodels2_aircraft_unit_to_role_mappings() -> void:
	ModelLibrary.clear_cache()
	check_eq(ModelLibrary.role_for_def("ah1z", "usa"), "ah1z", "AH-1Z Viper")
	check_eq(ModelLibrary.role_for_def("mi28nm", "russia"), "mi28nm", "Mi-28NM Havoc")
	check_eq(ModelLibrary.role_for_def("j20", "china"), "j20", "Chengdu J-20 Mighty Dragon")
	check_eq(ModelLibrary.role_for_def("su22_ir", "iran"), "su22", "Su-22 Fitter (IRGC)")
	check_eq(ModelLibrary.role_for_def("f35", "usa"), "stealth_fighter", "F-35A keeps stealth")
	check_eq(ModelLibrary.role_for_def("su34", "russia"), "fighter_alt", "Su-34 keeps fighter_alt")
	ModelLibrary.clear_cache()


## Verifies unit-to-role mappings for the 7 realmodels3 wheeled vehicles and aircraft.
func test_realmodels3_b_unit_to_role_mappings() -> void:
	ModelLibrary.clear_cache()
	check_eq(
		ModelLibrary.role_for_def("stryker_dragoon", "usa"), "stryker_dragoon", "US Stryker Dragoon"
	)
	check_eq(ModelLibrary.role_for_def("rosomak", "poland"), "rosomak", "Poland KTO Rosomak")
	check_eq(ModelLibrary.role_for_def("btr4", "ukraine"), "btr4", "Ukraine BTR-4 Bucephalus")
	check_eq(
		ModelLibrary.role_for_def("akinci_ucav", "turkey"),
		"akinci_ucav",
		"Turkey Bayraktar Akinci UCAV"
	)
	check_eq(ModelLibrary.role_for_def("rafale", "france"), "rafale", "France Dassault Rafale")
	check_eq(
		ModelLibrary.role_for_def("tiger_had", "france"), "tiger_had", "France Eurocopter Tiger HAD"
	)
	check_eq(
		ModelLibrary.role_for_def("tejas_mk1a", "india"),
		"fighter_alt",
		"India HAL Tejas stays on fighter_alt (source licence unclear)"
	)
	check_eq(ModelLibrary.role_for_def("vbci", "france"), "ifv_wheeled", "VBCI keeps ifv_wheeled")
	ModelLibrary.clear_cache()


## Verifies unit-to-role mappings for the 5 realmodels4 aircraft and drones.
func test_realmodels4_b_unit_to_role_mappings() -> void:
	ModelLibrary.clear_cache()
	check_eq(
		ModelLibrary.role_for_def("typhoon_uk", "uk"), "typhoon", "UK Eurofighter Typhoon FGR4"
	)
	check_eq(ModelLibrary.role_for_def("mohajer6", "iran"), "mohajer6", "Iran Qods Mohajer-6")
	check_eq(ModelLibrary.role_for_def("lancet3", "russia"), "lancet3", "Russia ZALA Lancet-3")
	check_eq(
		ModelLibrary.role_for_def("fpv_swarm", "ukraine"), "fpv_swarm", "Ukraine FPV Drone Swarm"
	)
	check_eq(ModelLibrary.role_for_def("arash2", "iran"), "arash2", "Iran Arash-2 Strike Drone")
	check_eq(
		ModelLibrary.role_for_def("geran", "russia"),
		"loitering_munition",
		"Russia Geran-2 keeps loitering_munition"
	)
	check_eq(
		ModelLibrary.role_for_def("shahed136", "iran"),
		"loitering_munition",
		"Iran Shahed-136 keeps loitering_munition"
	)
	ModelLibrary.clear_cache()


func _measure_world_aabb(root_node: Node3D) -> AABB:
	var has_box := false
	var world_box := AABB()
	var stack: Array = [[root_node, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var pair: Array = stack.pop_back()
		var node := pair[0] as Node
		var xform: Transform3D = pair[1]
		if node is Node3D:
			xform = xform * (node as Node3D).transform
		if node is MeshInstance3D:
			var mi := node as MeshInstance3D
			if mi.mesh != null and not mi.name.begins_with("ShadowProxy"):
				var lb := mi.mesh.get_aabb()
				var wb := AABB(xform * lb.get_endpoint(0), Vector3.ZERO)
				for i: int in range(1, 8):
					wb = wb.expand(xform * lb.get_endpoint(i))
				world_box = wb if not has_box else world_box.merge(wb)
				has_box = true
		for ch: Node in node.get_children():
			stack.append([ch, xform])
	return world_box


## Verifies unit-to-role mappings for the 4 realmodels2 ground vehicles.
func test_realmodels2_vehicles_unit_to_role_mappings() -> void:
	ModelLibrary.clear_cache()
	check_eq(ModelLibrary.role_for_def("type99a", "china"), "type99a", "China Type 99A MBT")
	check_eq(ModelLibrary.role_for_def("challenger3", "uk"), "challenger2", "UK Challenger 3 MBT")
	check_eq(ModelLibrary.role_for_def("k2pl", "poland"), "k2", "Poland K2PL Black Panther")
	for sam_id: String in ["bavar373", "pongae5", "sayyad_sam"]:
		var def := Rules.get_def(sam_id)
		check(def != null, "truck SAM def '%s' exists" % sam_id)
		if def != null:
			check_eq(
				ModelLibrary.role_for_def(sam_id, def.faction),
				"s400",
				"truck-mounted SAM '%s' uses s400 TEL model" % sam_id
			)
	check_eq(ModelLibrary.role_for_def("sam_site", "russia"), "sam_site", "Russia SAM keeps site")
	check_eq(ModelLibrary.role_for_def("sam_site", "usa"), "sam_launcher", "US SAM keeps Patriot")
	var hq9_built := ModelLibrary.build(Rules.get_def("hq9"), "china")
	var hq9_ok := (
		hq9_built.find_child("Turret", true, false) != null
		and hq9_built.find_child("Muzzle", true, false) != null
	)
	check(hq9_ok, "HQ-9B building builds s400 TEL with Turret/Muzzle")
	hq9_built.free()
	ModelLibrary.clear_cache()
