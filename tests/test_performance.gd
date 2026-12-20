## Regression tests for 200-unit RTS rendering performance: vehicle LOD1 material budget,
## LOD0 visibility cutoffs, shadow proxies, shared aircraft materials, LOD1 wrecks, and shadows.
extends TestCase

const MAX_LOD1_MATERIALS_PER_VEHICLE := 2
const MAX_LOD0_END_M := 31.0
const STRATEGIC_FOREGROUND_M := 33.0


func test_vehicle_lod1_uses_at_most_two_materials_and_hides_lod0_at_strategic_range() -> void:
	ModelLibrary.clear_cache()
	_set_pres_zoom(RtsCamera.DEFAULT_ZOOM)
	var sim := SimHelpers.new_match(7, [false, false])
	var shared_team0_mats: Dictionary = {}
	var checked := 0
	for def_id: String in Rules.all_ids():
		var def := Rules.get_def(def_id)
		if def == null or def.category != EntityDef.Category.VEHICLE:
			continue
		var unit := sim.spawn_unit(def_id, 0, Vector2i(20 + (checked % 10) * 2, 20))
		var view := EntityView.new()
		view.setup(unit, null, "usa")
		var lod1 := view.model.find_child("LOD1", true, false) as Node3D
		check(lod1 != null, "%s should attach LOD1 node" % def_id)
		if lod1 != null:
			var lod1_vis_mats: Dictionary = {}
			var proxy_count := 0
			var vis_count := 0
			for child: Node in lod1.find_children("*", "MeshInstance3D", true, false):
				var mi := child as MeshInstance3D
				if mi == null or mi.mesh == null:
					continue
				if _is_shadow_proxy(mi):
					proxy_count += 1
					check_eq(
						mi.cast_shadow,
						GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY,
						"%s LOD1 proxy %s should cast shadows only" % [def_id, mi.name]
					)
				else:
					vis_count += 1
					check_eq(
						mi.mesh.get_surface_count(),
						1,
						"%s LOD1 mesh %s should merge into 1 surface" % [def_id, mi.name]
					)
					check_eq(
						mi.cast_shadow,
						GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
						"%s LOD1 visible mesh %s should delegate shadow casting" % [def_id, mi.name]
					)
					var mat := mi.get_active_material(0)
					if mat != null:
						lod1_vis_mats[mat.get_instance_id()] = mat
						shared_team0_mats[mat.get_instance_id()] = mat
				check(
					mi.visibility_range_begin < STRATEGIC_FOREGROUND_M,
					"%s LOD1 %s should engage before strategic foreground" % [def_id, mi.name]
				)
			check(vis_count >= 1, "%s LOD1 should have visible geometry" % def_id)
			check(proxy_count >= 1, "%s LOD1 should include compact shadow proxy" % def_id)
			check(
				(
					lod1_vis_mats.size() >= 1
					and lod1_vis_mats.size() <= MAX_LOD1_MATERIALS_PER_VEHICLE
				),
				(
					"%s LOD1 should use <= %d materials (got %d)"
					% [def_id, MAX_LOD1_MATERIALS_PER_VEHICLE, lod1_vis_mats.size()]
				)
			)
		var lod0_checked := 0
		for child: Node in view.model.find_children("*", "MeshInstance3D", true, false):
			var mi := child as MeshInstance3D
			if mi == null or _is_inside_lod1(mi):
				continue
			if mi.visibility_range_end > 0.0:
				lod0_checked += 1
				check(
					mi.visibility_range_end <= MAX_LOD0_END_M,
					(
						"%s LOD0 %s end %.1f m must hide before 40 m foreground (<= %.1f m)"
						% [def_id, mi.name, mi.visibility_range_end, MAX_LOD0_END_M]
					)
				)
		check(lod0_checked >= 1, "%s should configure LOD0 visibility cutoff" % def_id)
		view.free()
		checked += 1
	check(checked >= 10, "expected >= 10 vehicle defs checked, got %d" % checked)
	check_eq(
		shared_team0_mats.size(),
		1,
		"all team-0 vehicle LOD1 meshes should share 1 single atlas ShaderMaterial"
	)
	_reset_pres()
	ModelLibrary.clear_cache()


func test_turreted_vehicles_keep_separate_lod1_turret_and_gun_nodes() -> void:
	ModelLibrary.clear_cache()
	for def_id: String in ["abrams", "t90m", "ifv", "pantsir", "mshorad", "howitzer"]:
		var built := ModelLibrary.build(Rules.get_def(def_id), "usa")
		var lod1 := built.find_child("LOD1", true, false) as Node3D
		check(lod1 != null, "%s should have LOD1" % def_id)
		if lod1 != null:
			var turret := lod1.find_child("Turret", true, false) as Node3D
			var gun := turret.get_node_or_null("Gun") as Node3D if turret != null else null
			check(
				turret != null and gun != null,
				"%s LOD1 must keep separate Turret and Gun nodes for aiming" % def_id
			)
		built.free()
	ModelLibrary.clear_cache()


func test_helicopters_share_materials_and_attach_single_surface_lod1() -> void:
	ModelLibrary.clear_cache()
	var sim := SimHelpers.new_match(7, [false, false])
	var def := Rules.get_def("attack_heli")
	var v1 := EntityView.new()
	var v2 := EntityView.new()
	v1.setup(sim.spawn_unit("attack_heli", 0, Vector2i(20, 20)), null, "usa")
	v2.setup(sim.spawn_unit("attack_heli", 0, Vector2i(24, 20)), null, "usa")
	var lod1_a := v1.model.find_child("LOD1", true, false) as Node3D
	var lod1_b := v2.model.find_child("LOD1", true, false) as Node3D
	check(lod1_a != null and lod1_b != null, "attack helicopters should attach LOD1 fuselage")
	if lod1_a != null and lod1_b != null:
		var mat_a: Material = null
		var mat_b: Material = null
		for ch: Node in lod1_a.find_children("*", "MeshInstance3D", true, false):
			var mi := ch as MeshInstance3D
			if not _is_shadow_proxy(mi):
				check_eq(mi.mesh.get_surface_count(), 1, "heli LOD1 fuselage should have 1 surface")
				mat_a = mi.get_active_material(0)
		for ch: Node in lod1_b.find_children("*", "MeshInstance3D", true, false):
			var mi := ch as MeshInstance3D
			if not _is_shadow_proxy(mi):
				mat_b = mi.get_active_material(0)
		check(
			mat_a != null and mat_a == mat_b,
			"same-team helicopters should share 1 LOD1 material instance"
		)
	var hull_a := v1.model.find_child("Attack_Helicopter", true, false) as MeshInstance3D
	var hull_b := v2.model.find_child("Attack_Helicopter", true, false) as MeshInstance3D
	if hull_a != null and hull_b != null:
		check(
			hull_a.mesh == hull_b.mesh,
			"helicopters should share base Mesh without per-instance duplication"
		)
	check(def != null, "attack_heli def exists")
	v1.free()
	v2.free()
	ModelLibrary.clear_cache()


func test_wrecks_use_compact_lod1_and_rubble_uses_multimesh() -> void:
	ModelLibrary.clear_cache()
	var assets := VfxAssets.new()
	var wr := WreckageFx.new()
	wr.setup(assets)
	wr.add_wreck(Rules.get_def("abrams"), Vector3(10.0, 0.0, 10.0), 0.3)
	var wreck := wr.get_node_or_null("Wreck_abrams_1") as Node3D
	check(wreck != null, "Abrams wreck should spawn")
	if wreck != null:
		var vis_surfs := 0
		for ch: Node in wreck.find_children("*", "MeshInstance3D", true, false):
			var mi := ch as MeshInstance3D
			if not _is_shadow_proxy(mi) and mi.mesh != null:
				vis_surfs += mi.mesh.get_surface_count()
		check(
			vis_surfs > 0 and vis_surfs <= 4,
			"Abrams wreck should use compact LOD1 surfaces (<= 4, got %d)" % vis_surfs
		)
	if wr.has_method("add_building_rubble"):
		wr.call("add_building_rubble", Rules.get_def("war_factory"), Vector3(20.0, 0.0, 20.0))
		var rubble := wr.get_node_or_null("Rubble_war_factory_2") as Node3D
		check(rubble != null, "building rubble should spawn")
		if rubble != null:
			var mms := rubble.find_children("*", "MultiMeshInstance3D", true, false)
			check_eq(mms.size(), 1, "building rubble slabs should batch into 1 MultiMeshInstance3D")
	wr.free()
	ModelLibrary.clear_cache()


func test_strategic_sun_shadows_use_two_unblended_splits_within_budget() -> void:
	var wl := load("res://scripts/gameplay/world_look.gd") as GDScript
	if wl == null or not wl.has_method("apply_presentation"):
		return
	var env := Environment.new()
	var sun := DirectionalLight3D.new()
	wl.call("apply_presentation", env, sun, 1.0, 0.0)
	check_eq(
		sun.directional_shadow_mode,
		DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
		"strategic zoom should use 2 shadow splits"
	)
	check(
		not sun.directional_shadow_blend_splits,
		"strategic zoom should disable shadow split blending"
	)
	check(
		sun.directional_shadow_max_distance <= 95.0, "strategic shadow distance should stay <= 95 m"
	)
	wl.call("apply_presentation", env, sun, 0.0, 0.0)
	check_eq(
		sun.directional_shadow_mode,
		DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS,
		"close zoom should use 4 shadow splits"
	)
	check(sun.directional_shadow_blend_splits, "close zoom should blend shadow splits")
	sun.free()


func _pres_script() -> GDScript:
	const PRES_PATH := "res://scripts/gameplay/presentation.gd"
	return load(PRES_PATH) as GDScript if ResourceLoader.exists(PRES_PATH) else null


func _set_pres_zoom(zoom_m: float) -> void:
	var pres := _pres_script()
	if pres != null:
		pres.call("update_from_zoom", zoom_m)


func _reset_pres() -> void:
	var pres := _pres_script()
	if pres != null:
		pres.call("reset")


func _is_shadow_proxy(mi: MeshInstance3D) -> bool:
	return mi.name.begins_with("ShadowProxy") or mi.name.begins_with("TurretShadowProxy")


func _is_inside_lod1(node: Node) -> bool:
	var cur: Node = node
	while cur != null:
		if cur.name == "LOD1":
			return true
		cur = cur.get_parent()
	return false
