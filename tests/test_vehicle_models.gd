## Verifies every upgraded vehicle role loads cleanly, has a decimated LOD1,
## fits within 20% of manifest size_m, and builds with VehicleMaterials + LOD1.
extends TestCase

const MAX_SIZE_DRIFT := 0.20
const MAX_LOD0_TRIS := 40000
const PRIORITY_ROLES: Array[String] = [
	"tank_urban",
	"tank_heavy",
	"ifv",
	"aa_vehicle",
	"aa_vehicle_us",
]
const HERO_2K_ROLES: Array[String] = ["tank_urban", "tank_heavy", "ifv"]
const VEHICLES_PREFIX := "res://assets/models/vehicles/"


func test_every_vehicle_role_loads_has_lod_and_matches_size() -> void:
	ModelLibrary.clear_cache()
	var manifest := ModelLibrary.manifest()
	check(not manifest.is_empty(), "manifest.json should load")
	var vehicle_roles := 0
	for role: String in manifest:
		var raw: Variant = manifest[role]
		if not (raw is Dictionary):
			continue
		var entry := raw as Dictionary
		var path := str(entry.get("path", ""))
		if not path.begins_with(VEHICLES_PREFIX):
			continue
		vehicle_roles += 1
		check(ResourceLoader.exists(path), "vehicle[%s] HQ GLB missing: %s" % [role, path])
		var lod1_path := str(entry.get("lod1", ""))
		check(
			lod1_path != "" and ResourceLoader.exists(lod1_path),
			"vehicle[%s] missing lod1 path in manifest: %s" % [role, lod1_path]
		)
		var prefab_path := str(entry.get("prefab", ""))
		check(
			prefab_path != "" and ResourceLoader.exists(prefab_path),
			"vehicle[%s] missing prefab scene in manifest: %s" % [role, prefab_path]
		)
		if not ResourceLoader.exists(path) or not ResourceLoader.exists(lod1_path):
			continue
		var size_arr: Array = entry.get("size_m", [1.0, 1.0, 1.0])
		var expected := Vector3(float(size_arr[0]), float(size_arr[1]), float(size_arr[2]))
		var hq_info := _inspect_glb(role, path, expected)
		var lod_info := _inspect_glb(role + ":lod1", lod1_path, expected)
		var hq_tris := int(hq_info["tris"])
		var lod_tris := int(lod_info["tris"])
		check(
			hq_tris > 0 and lod_tris > 0 and lod_tris < hq_tris,
			"vehicle[%s] LOD1 tris (%d) must be lower than HQ (%d)" % [role, lod_tris, hq_tris]
		)
		var ratio := float(lod_tris) / maxf(float(hq_tris), 1.0)
		check(
			ratio <= 0.60,
			"vehicle[%s] LOD1 ratio %.1f%% should be <= 60%% of HQ" % [role, ratio * 100.0]
		)
		if PRIORITY_ROLES.has(role):
			check(
				hq_tris <= MAX_LOD0_TRIS,
				"priority vehicle[%s] LOD0 tris (%d) must be <= %d" % [role, hq_tris, MAX_LOD0_TRIS]
			)
			check(
				ratio >= 0.35 and ratio <= 0.55,
				"priority vehicle[%s] LOD1 ratio %.1f%% must be in 35-55%%" % [role, ratio * 100.0]
			)
		if ResourceLoader.exists(prefab_path):
			_check_prefab(role, prefab_path)
	check(vehicle_roles >= 20, "expected >= 20 vehicle roles in manifest, got %d" % vehicle_roles)
	ModelLibrary.clear_cache()


func test_model_library_builds_upgraded_vehicles_with_lod1_and_materials() -> void:
	ModelLibrary.clear_cache()
	var checked := 0
	for id: String in Rules.all_ids():
		var def := Rules.get_def(id)
		if def == null or def.category != EntityDef.Category.VEHICLE:
			continue
		var built := ModelLibrary.build(def)
		var lod1 := built.find_child("LOD1", true, false) as Node3D
		check(lod1 != null, "ModelLibrary.build(%s) should attach LOD1 child" % def.id)
		var overridden := 0
		for child: Node in built.find_children("*", "MeshInstance3D", true, false):
			var mi := child as MeshInstance3D
			if mi != null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
				if mi.get_surface_override_material(0) != null:
					overridden += 1
		check(
			overridden >= 2,
			"ModelLibrary.build(%s) should apply VehicleMaterials to LOD0 and LOD1" % def.id
		)
		built.free()
		checked += 1
	check(checked >= 10, "expected >= 10 vehicle defs tested, got %d" % checked)
	ModelLibrary.clear_cache()


func test_priority_vehicles_have_2k_textures_fade_lods_hierarchy_and_variation() -> void:
	ModelLibrary.clear_cache()
	var manifest := ModelLibrary.manifest()
	for role: String in PRIORITY_ROLES:
		var entry: Dictionary = manifest.get(role, {})
		for key: String in ["path", "lod1"]:
			var p := str(entry.get(key, ""))
			var packed := load(p) as PackedScene
			check(packed != null, "priority[%s:%s] should load" % [role, key])
			if packed == null:
				continue
			var inst := packed.instantiate()
			var hull := inst.find_child("Hull", true, false) as MeshInstance3D
			var turret := inst.find_child("Turret", true, false) as MeshInstance3D
			var gun := turret.get_node_or_null("Gun") as MeshInstance3D if turret != null else null
			var muzzle := gun.get_node_or_null("Muzzle") as Node3D if gun != null else null
			check(
				hull != null and turret != null and gun != null and muzzle != null,
				"priority[%s:%s] must preserve Hull/Turret/Gun/Muzzle hierarchy" % [role, key]
			)
			if role == "aa_vehicle_us":
				var wheels := inst.find_children("Wheel_*", "MeshInstance3D", true, false)
				check(
					wheels.size() == 8,
					(
						"M-SHORAD[%s] should keep 8 separate Wheel_* nodes (got %d)"
						% [key, wheels.size()]
					)
				)
			inst.free()

	for hero_role: String in HERO_2K_ROLES:
		check(
			VehicleMaterials.HERO_ROLES.has(hero_role),
			"priority hero role %s must receive 2K PBR textures" % hero_role
		)
	var sim := SimHelpers.new_match(7, [false, false])
	var u1 := sim.spawn_unit("abrams", 0, Vector2i(20, 20))
	var u2 := sim.spawn_unit("abrams", 0, Vector2i(23, 20))
	var ifv_u := sim.spawn_unit("ifv", 0, Vector2i(26, 20))
	var v1 := EntityView.new()
	var v2 := EntityView.new()
	var vifv := EntityView.new()
	v1.setup(u1, null, "usa")
	v2.setup(u2, null, "usa")
	vifv.setup(ifv_u, null, "usa")
	var m1 := v1.model.find_child("Hull", true, false) as MeshInstance3D
	var m2 := v2.model.find_child("Hull", true, false) as MeshInstance3D
	var m_ifv := vifv.model.find_child("Hull", true, false) as MeshInstance3D
	check(m1 != null and m2 != null and m_ifv != null, "hero vehicles should expose Hull mesh")
	if m1 != null and m2 != null and m_ifv != null:
		check(
			m1.visibility_range_fade_mode == GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF,
			"LOD0 should use fade transitions instead of popping"
		)
		var var1: Variant = m1.get_instance_shader_parameter("vehicle_var")
		var var2: Variant = m2.get_instance_shader_parameter("vehicle_var")
		check(
			var1 is Vector4 and var2 is Vector4 and var1 != var2,
			"adjacent vehicles should receive distinct per-instance vehicle_var uniforms"
		)
		var ifv_mat: ShaderMaterial = null
		if m_ifv.mesh != null:
			for s: int in m_ifv.mesh.get_surface_count():
				var cand := m_ifv.get_surface_override_material(s) as ShaderMaterial
				if cand != null and cand.get_shader_parameter("albedo_tex") is Texture2D:
					ifv_mat = cand
					break
		check(ifv_mat != null, "IFV Hull should use vehicle_pbr ShaderMaterial")
		if ifv_mat != null:
			var alb := ifv_mat.get_shader_parameter("albedo_tex") as Texture2D
			var grime := ifv_mat.get_shader_parameter("grime_albedo_tex") as Texture2D
			check(
				alb != null and alb.get_width() >= 2048,
				"IFV hero armor albedo should be 2K (got %d)" % (alb.get_width() if alb else 0)
			)
			check(
				grime != null and grime.get_width() >= 2048,
				"IFV hero mud/dust map should be 2K (got %d)" % (grime.get_width() if grime else 0)
			)
	v1.free()
	v2.free()
	vifv.free()
	ModelLibrary.clear_cache()


func test_realmodels1_vehicles_and_aircraft_meet_budgets_and_hierarchies() -> void:
	ModelLibrary.clear_cache()
	var manifest := ModelLibrary.manifest()
	for role: String in ["t14_armata", "bmpt", "tor_m2", "m109a7"]:
		var entry: Dictionary = manifest.get(role, {})
		var hq_p := str(entry.get("path", ""))
		var l1_p := str(entry.get("lod1", ""))
		var sz: Array = entry.get("size_m", [1.0, 1.0, 1.0])
		var exp_v := Vector3(float(sz[0]), float(sz[1]), float(sz[2]))
		check(ResourceLoader.exists(hq_p) and ResourceLoader.exists(l1_p), "%s GLBs exist" % role)
		check(ResourceLoader.exists(str(entry.get("prefab", ""))), "%s prefab exists" % role)
		var hq_t := int(_inspect_glb(role, hq_p, exp_v)["tris"])
		var l1_t := int(_inspect_glb(role + ":lod1", l1_p, exp_v)["tris"])
		var ratio := float(l1_t) / maxf(float(hq_t), 1.0)
		check(hq_t > 1000 and hq_t <= MAX_LOD0_TRIS, "%s HQ tris %d <= 40k" % [role, hq_t])
		check(ratio >= 0.35 and ratio <= 0.55, "%s LOD1 %.1f%% in 35-55%%" % [role, ratio * 100.0])
		for key: String in ["path", "lod1"]:
			var inst := (load(str(entry.get(key, ""))) as PackedScene).instantiate()
			var turret := inst.find_child("Turret", true, false) as MeshInstance3D
			var gun := turret.get_node_or_null("Gun") as MeshInstance3D if turret != null else null
			var ok_chain := (
				inst.find_child("Hull", true, false) != null
				and turret != null
				and gun != null
				and gun.get_node_or_null("Muzzle") != null
			)
			check(ok_chain, "%s[%s] exposes Hull/Turret/Gun/Muzzle" % [role, key])
			if role == "tor_m2":
				check(inst.find_child("AaRadarBar", true, false) != null, "tor_m2 has AaRadarBar")
			inst.free()
	check(VehicleMaterials.HERO_ROLES.has("t14_armata"), "t14_armata uses 2K hero PBR")
	for role: String in ["su57", "f15ex", "attack_heli_ru", "tb2_bayraktar"]:
		var entry: Dictionary = manifest.get(role, {})
		var hq_p := str(entry.get("path", ""))
		var l1_p := str(entry.get("lod1", ""))
		var sz: Array = entry.get("size_m", [1.0, 1.0, 1.0])
		var exp_v := Vector3(float(sz[0]), float(sz[1]), float(sz[2]))
		check(ResourceLoader.exists(hq_p) and ResourceLoader.exists(l1_p), "%s GLBs exist" % role)
		var hq_t := int(_inspect_glb(role, hq_p, exp_v)["tris"])
		var max_t := 25000 if role == "tb2_bayraktar" else MAX_LOD0_TRIS
		check(hq_t > 1000 and hq_t <= max_t, "%s HQ tris %d <= %d" % [role, hq_t, max_t])
		var linst := (load(l1_p) as PackedScene).instantiate()
		check(linst.find_child("ShadowProxy", true, false) != null, "%s LOD1 ShadowProxy" % role)
		linst.free()
		var hinst := (load(hq_p) as PackedScene).instantiate()
		if role == "attack_heli_ru":
			var has_coax := (
				hinst.find_child("Main_Rotor", true, false) != null
				and hinst.find_child("Main_Rotor_Upper", true, false) != null
			)
			check(has_coax, "Ka-52 exposes coaxial Main_Rotor and Main_Rotor_Upper")
		elif role == "tb2_bayraktar":
			check(hinst.find_child("PusherProp", true, false) != null, "TB2 exposes PusherProp")
		else:
			for wn: String in ["Wheel_Nose", "Wheel_L", "Wheel_R"]:
				check(hinst.find_child(wn, true, false) != null, "%s exposes %s" % [role, wn])
		hinst.free()
	var sim := SimHelpers.new_match(7, [false, false])
	var ka52 := sim.spawn_unit("attack_heli", 1, Vector2i(22, 22))
	ka52.air_state = Entity.AirState.OUTBOUND
	var ka52_v := EntityView.new()
	ka52_v.setup(ka52, null, "russia")
	var r_lo := ka52_v.model.find_child("Main_Rotor", true, false) as Node3D
	var r_hi := ka52_v.model.find_child("Main_Rotor_Upper", true, false) as Node3D
	check(
		(
			ka52_v.model.find_child("MainRotorDisc", true, false) != null
			and ka52_v.model.find_child("MainRotorDiscUpper", true, false) != null
		),
		"Ka-52 HeliAnimator attaches dual coaxial rotor discs"
	)
	if r_lo != null and r_hi != null:
		var y0_lo := r_lo.rotation.y
		var y0_hi := r_hi.rotation.y
		ka52_v.update_from(ka52, 1.0, 0.05, sim)
		check(
			r_lo.rotation.y > y0_lo and r_hi.rotation.y < y0_hi,
			"Ka-52 coaxial rotors counter-rotate"
		)
	ka52_v.free()
	ModelLibrary.clear_cache()


func test_realmodels2_vehicles_meet_budgets_and_hierarchies() -> void:
	ModelLibrary.clear_cache()
	var manifest := ModelLibrary.manifest()
	for role: String in ["type99a", "challenger2", "k2", "s400"]:
		var entry: Dictionary = manifest.get(role, {})
		var hq_p := str(entry.get("path", ""))
		var l1_p := str(entry.get("lod1", ""))
		var sz: Array = entry.get("size_m", [1.0, 1.0, 1.0])
		var exp_v := Vector3(float(sz[0]), float(sz[1]), float(sz[2]))
		check(ResourceLoader.exists(hq_p) and ResourceLoader.exists(l1_p), "%s GLBs" % role)
		check(ResourceLoader.exists(str(entry.get("prefab", ""))), "%s prefab" % role)
		var hq_t := int(_inspect_glb(role, hq_p, exp_v)["tris"])
		var l1_t := int(_inspect_glb(role + ":lod1", l1_p, exp_v)["tris"])
		var ratio := float(l1_t) / maxf(float(hq_t), 1.0)
		check(hq_t > 1000 and hq_t <= MAX_LOD0_TRIS, "%s HQ %d <= 40k" % [role, hq_t])
		check(ratio >= 0.35 and ratio <= 0.55, "%s LOD1 %.1f%%" % [role, ratio * 100.0])
		for key: String in ["path", "lod1"]:
			var inst := (load(str(entry.get(key, ""))) as PackedScene).instantiate()
			var tur := inst.find_child("Turret", true, false) as MeshInstance3D
			var gun := tur.get_node_or_null("Gun") as MeshInstance3D if tur != null else null
			var ok_c := inst.find_child("Hull", true, false) != null and gun != null
			check(ok_c and gun.get_node_or_null("Muzzle") != null, "%s[%s] chain" % [role, key])
			check(key != "lod1" or inst.find_child("ShadowProxy", true, false) != null, "proxy")
			inst.free()
	var heroes := VehicleMaterials.HERO_ROLES
	check(heroes.has("type99a") and heroes.has("challenger2") and heroes.has("k2"), "2K MBTs")
	check(CombatSurface.WHEELED_ROLES.has("s400"), "s400 wheeled")
	ModelLibrary.clear_cache()


func test_vehicle_showcase_scene_loads_and_populates_pairs() -> void:
	var path := "res://scenes/vehicle_showcase.tscn"
	check(ResourceLoader.exists(path), "scenes/vehicle_showcase.tscn should exist")
	var packed := load(path) as PackedScene
	check(packed != null, "vehicle_showcase.tscn should load as PackedScene")
	var showcase := packed.instantiate() as VehicleShowcase
	check(showcase != null, "vehicle_showcase root should be VehicleShowcase")
	tree.root.add_child(showcase)
	await tree.process_frame
	var meshes := showcase.find_children("*", "MeshInstance3D", true, false)
	check(
		meshes.size() >= 30,
		"vehicle_showcase should spawn old + upgraded pairs (>= 30 meshes), got %d" % meshes.size()
	)
	showcase.queue_free()
	await tree.process_frame
	ModelLibrary.clear_cache()


func _inspect_glb(label: String, path: String, expected: Vector3) -> Dictionary:
	var packed := load(path) as PackedScene
	check(packed != null, "%s failed to load PackedScene: %s" % [label, path])
	if packed == null:
		return {"tris": 0}
	var inst := packed.instantiate()
	var bodies := inst.find_children("*", "VehicleBody3D", true, false)
	check(
		bodies.is_empty(),
		"%s should not import as VehicleBody3D (avoid _vehicle node suffix)" % label
	)
	var tris := 0
	var has_box := false
	var box := AABB()
	var stack: Array = [[inst, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var pair: Array = stack.pop_back()
		var node := pair[0] as Node
		var xform: Transform3D = pair[1]
		if node is Node3D:
			xform = xform * (node as Node3D).transform
		if node is MeshInstance3D:
			var mi := node as MeshInstance3D
			if mi.mesh != null:
				var lb := mi.mesh.get_aabb()
				var aabb := AABB(xform * lb.get_endpoint(0), Vector3.ZERO)
				for i: int in range(1, 8):
					aabb = aabb.expand(xform * lb.get_endpoint(i))
				box = aabb if not has_box else box.merge(aabb)
				has_box = true
				var am := mi.mesh as ArrayMesh
				if am != null:
					for s: int in am.get_surface_count():
						var idx_len := am.surface_get_array_index_len(s)
						var cnt := idx_len if idx_len > 0 else am.surface_get_array_len(s)
						tris += int(floor(float(cnt) / 3.0))
		for child: Node in node.get_children():
			stack.append([child, xform])
	inst.free()
	check(has_box, "%s has no MeshInstance3D geometry" % label)
	if has_box:
		var drift := _max_drift(box.size, expected)
		check(
			drift <= MAX_SIZE_DRIFT,
			(
				"%s size %s drifts %.1f%% from manifest size_m %s"
				% [label, box.size, drift * 100.0, expected]
			)
		)
	return {"tris": tris}


func _check_prefab(role: String, prefab_path: String) -> void:
	var packed := load(prefab_path) as PackedScene
	check(packed != null, "prefab[%s] failed to load: %s" % [role, prefab_path])
	if packed == null:
		return
	var node := packed.instantiate() as Node3D
	tree.root.add_child(node)
	var lod0 := node.get_node_or_null("LOD0") as Node3D
	var lod1 := node.get_node_or_null("LOD1") as Node3D
	check(lod0 != null and lod1 != null, "prefab[%s] must contain LOD0 and LOD1" % role)
	if lod0 != null and lod1 != null:
		var g0 := lod0.find_children("*", "GeometryInstance3D", true, false)
		var g1 := lod1.find_children("*", "GeometryInstance3D", true, false)
		check(
			not g0.is_empty() and (g0[0] as GeometryInstance3D).visibility_range_end > 0.0,
			"prefab[%s] LOD0 should configure visibility_range_end" % role
		)
		check(
			not g1.is_empty() and (g1[0] as GeometryInstance3D).visibility_range_begin > 0.0,
			"prefab[%s] LOD1 should configure visibility_range_begin" % role
		)
	node.queue_free()


func _max_drift(actual: Vector3, expected: Vector3) -> float:
	var best := 0.0
	for i: int in 3:
		var denom := maxf(absf(expected[i]), 0.05)
		best = maxf(best, absf(actual[i] - expected[i]) / denom)
	return best
