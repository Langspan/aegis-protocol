## Verifies the readability pass: Presentation blend t at 14/22/40/80 m, team color
## on vehicle/building/infantry materials, LOD1 skinning & dead-zone fix, Game Bible scale
## constants and silhouettes, 3D order markers, and economy/production status indicators.
extends TestCase


func test_presentation_blend_curves_and_entity_scale() -> void:
	Presentation.reset()
	check(
		is_equal_approx(Presentation.compute_t(14.0), 0.0),
		"blend t at 14 m close zoom should be 0.0"
	)
	check(
		is_equal_approx(Presentation.compute_t(4.0), 0.0), "blend t below 14 m should clamp to 0.0"
	)
	var t22 := Presentation.compute_t(22.0)
	check(
		t22 > 0.1 and t22 < 0.5,
		"blend t at 22 m should smoothstep between 0 and 1 (got %.3f)" % t22
	)
	check(
		is_equal_approx(Presentation.compute_t(40.0), 1.0),
		"blend t at 40 m strategic zoom should be 1.0"
	)
	check(
		is_equal_approx(Presentation.compute_t(80.0), 1.0),
		"blend t at 80 m overview zoom should be 1.0"
	)

	check(is_equal_approx(Presentation.compute_unit_scale(14.0), 1.0), "14 m scale == 1.0")
	var s22 := Presentation.compute_unit_scale(22.0)
	check(
		s22 > 1.0 and s22 < Presentation.UNIT_SCALE_STRATEGIC,
		"22 m scale should blend between 1.0 and strategic scale (got %.3f)" % s22
	)
	check(
		is_equal_approx(Presentation.compute_unit_scale(40.0), Presentation.UNIT_SCALE_STRATEGIC),
		"40 m scale == UNIT_SCALE_STRATEGIC"
	)
	check(
		is_equal_approx(Presentation.compute_unit_scale(80.0), Presentation.UNIT_SCALE_OVERVIEW),
		"80 m scale == UNIT_SCALE_OVERVIEW"
	)

	var notified := [0]
	var cb := func(_t: float, _z: float) -> void: notified[0] = int(notified[0]) + 1
	Presentation.notifier().changed.connect(cb)
	Presentation.update_from_zoom(14.0)
	var close_team := Presentation.team_color_strength()
	var close_ring := Presentation.ring_opacity()
	var close_smoke := Presentation.vfx_smoke_opacity()
	Presentation.update_from_zoom(40.0)
	var strat_team := Presentation.team_color_strength()
	var strat_ring := Presentation.ring_opacity()
	var strat_smoke := Presentation.vfx_smoke_opacity()
	Presentation.notifier().changed.disconnect(cb)

	check(notified[0] >= 2, "Presentation should emit changed signal on zoom updates")
	check(is_equal_approx(close_team, 0.0), "team color strength should be 0 close up (14 m)")
	check(strat_team >= 0.85, "team color strength should be high at strategic zoom")
	check(strat_ring > close_ring * 2.0, "ground ring opacity should grow at strategic zoom")
	check(strat_smoke < close_smoke * 0.6, "smoke opacity should thin at strategic zoom")

	ModelLibrary.clear_cache()
	var sim := SimHelpers.new_match(7, [false, false])
	var tank := sim.spawn_unit("abrams", 0, Vector2i(20, 20))
	var bld := sim.spawn_building("power_plant", 0, Vector2i(24, 20))
	var tv := EntityView.new()
	var bv := EntityView.new()
	Presentation.update_from_zoom(14.0)
	tv.setup(tank, null, "usa")
	bv.setup(bld, null, "usa")
	check(is_equal_approx(tv.model.scale.x, 1.0), "unit model stays 1.0x at 14 m")
	Presentation.update_from_zoom(40.0)
	tv.update_from(tank, 0.0, 0.016, sim)
	bv.update_from(bld, 0.0, 0.016, sim)
	check(
		is_equal_approx(tv.model.scale.x, Presentation.UNIT_SCALE_STRATEGIC),
		"unit model boosts to strategic scale at 40 m"
	)
	check(is_equal_approx(bv.model.scale.x, 1.0), "building model stays 1.0x at 40 m")
	Presentation.update_from_zoom(80.0)
	tv.update_from(tank, 0.0, 0.016, sim)
	check(
		is_equal_approx(tv.model.scale.x, Presentation.UNIT_SCALE_OVERVIEW),
		"unit model boosts to overview scale at 80 m"
	)
	tv.free()
	bv.free()
	Presentation.reset()
	ModelLibrary.clear_cache()


func test_team_color_materials_and_lod1_visibility() -> void:
	ModelLibrary.clear_cache()
	Presentation.reset()
	check(
		(
			is_equal_approx(VehicleMaterials.LOD0_END, VehicleMaterials.LOD1_BEGIN)
			and is_equal_approx(VehicleMaterials.LOD0_MARGIN, 0.0)
		),
		"vehicle LOD0/LOD1 transition must not leave a hysteresis dead zone at 40 m"
	)

	var sim := SimHelpers.new_match(7, [false, false])
	var u0 := sim.spawn_unit("abrams", 0, Vector2i(20, 20))
	var u1 := sim.spawn_unit("abrams", 1, Vector2i(24, 20))
	var v0 := EntityView.new()
	var v1 := EntityView.new()
	v0.setup(u0, null, "usa")
	v1.setup(u1, null, "russia")
	var m0 := _first_team_shader(v0.model)
	var m1 := _first_team_shader(v1.model)
	check(m0 != null and m1 != null, "vehicles should apply team-tinted vehicle_pbr shader")
	if m0 != null and m1 != null:
		check(float(m0.get_shader_parameter("team_strength")) > 0.5, "team_strength > 0 on paint")
		var c0: Color = m0.get_shader_parameter("team_color")
		var c1: Color = m1.get_shader_parameter("team_color")
		check(c0 != c1, "team 0 and team 1 vehicles should have distinct team_color uniforms")
		check(c0.b > c0.r and c1.r > c1.b, "team 0 should be blue and team 1 should be red")
		Presentation.update_from_zoom(14.0)
		TeamVisuals.sync_presentation()
		var close_t := float(m0.get_shader_parameter("team_blend_t"))
		Presentation.update_from_zoom(40.0)
		TeamVisuals.sync_presentation()
		var strat_t := float(m0.get_shader_parameter("team_blend_t"))
		check(is_equal_approx(close_t, 0.0), "close zoom vehicle shader team_blend_t == 0")
		check(strat_t >= 0.85, "strategic zoom vehicle shader team_blend_t >= 0.85")
	v0.free()
	v1.free()

	var b0 := sim.spawn_building("war_factory", 0, Vector2i(20, 26))
	var b1 := sim.spawn_building("war_factory", 1, Vector2i(26, 26))
	var bv0 := EntityView.new()
	var bv1 := EntityView.new()
	bv0.setup(b0, null, "usa")
	bv1.setup(b1, null, "russia")
	var trim0 := bv0.model.find_child("TeamFlagBanner", true, false) as MeshInstance3D
	var trim1 := bv1.model.find_child("TeamFlagBanner", true, false) as MeshInstance3D
	check(trim0 != null and trim1 != null, "buildings should attach grounded team trim banners")
	if trim0 != null and trim1 != null:
		var bm0 := trim0.material_override as StandardMaterial3D
		var bm1 := trim1.material_override as StandardMaterial3D
		check(
			bm0 != null and bm1 != null and bm0.albedo_color != bm1.albedo_color,
			"team 0 and team 1 buildings should have distinct team trim materials"
		)
	bv0.free()
	bv1.free()

	var inf0 := sim.spawn_unit("rifleman", 0, Vector2i(22, 22))
	var inf1 := sim.spawn_unit("rifleman", 1, Vector2i(24, 22))
	var iv0 := EntityView.new()
	var iv1 := EntityView.new()
	iv0.setup(inf0, null, "usa")
	iv1.setup(inf1, null, "russia")
	var caps0 := iv0.model.find_children("TeamHelmetCover", "MeshInstance3D", true, false)
	var caps1 := iv1.model.find_children("TeamHelmetCover", "MeshInstance3D", true, false)
	check_eq(caps0.size(), 6, "US rifle squad should attach 6 team helmet covers")
	check_eq(caps1.size(), 6, "RU rifle squad should attach 6 team helmet covers")
	if not caps0.is_empty() and not caps1.is_empty():
		var cm0 := (caps0[0] as MeshInstance3D).material_override as StandardMaterial3D
		var cm1 := (caps1[0] as MeshInstance3D).material_override as StandardMaterial3D
		check(
			cm0 != null and cm1 != null and cm0.albedo_color != cm1.albedo_color,
			"infantry team helmet covers should use distinct team colors"
		)
	var lod1s := iv0.model.find_children("LOD1", "MeshInstance3D", true, false)
	check_eq(lod1s.size(), 6, "rifle squad should keep 6 LOD1 meshes")
	for lnode: Node in lod1s:
		var lmi := lnode as MeshInstance3D
		check_eq(
			lmi.skeleton,
			NodePath(".."),
			"infantry LOD1 must bind skeleton = '..' so soldiers render past 28 m"
		)
	iv0.free()
	iv1.free()
	Presentation.reset()
	ModelLibrary.clear_cache()


func test_scale_constants_and_silhouettes_match_game_bible() -> void:
	ModelLibrary.clear_cache()
	check(
		ModelLibrary.BUILDING_FILL <= 0.85,
		"BUILDING_FILL must be <= 0.85 per Game Bible (got %.2f)" % ModelLibrary.BUILDING_FILL
	)
	check(
		is_equal_approx(ModelLibrary.INFANTRY_HEIGHT, 1.1),
		"INFANTRY_HEIGHT must match Game Bible 1.1 m (got %.2f)" % ModelLibrary.INFANTRY_HEIGHT
	)
	check(
		(
			is_equal_approx(float(ModelLibrary.VEHICLE_LENGTH["abrams"]), 2.6)
			and is_equal_approx(float(ModelLibrary.VEHICLE_LENGTH["t90m"]), 2.6)
		),
		"MBTs must be 1.3 cells = 2.6 m"
	)
	check(
		is_equal_approx(float(ModelLibrary.VEHICLE_LENGTH["scout_car"]), 1.8),
		"scout car must be 0.9 cells = 1.8 m"
	)
	for arty_id: String in ["rocket_artillery", "howitzer", "tos1"]:
		var l := float(ModelLibrary.VEHICLE_LENGTH[arty_id])
		check(
			l >= 2.6 and l <= 2.8,
			"%s length %.2f m should be 1.3-1.4 cells (2.6-2.8 m)" % [arty_id, l]
		)
	for jet_id: String in ["f35", "su34"]:
		var jl := float(ModelLibrary.VEHICLE_LENGTH[jet_id])
		check(jl >= 3.5 and jl <= 3.8, "%s jet length %.2f m should be ~1.8 cells" % [jet_id, jl])

	var abrams_m := ModelLibrary.build(Rules.get_def("abrams"), "usa")
	var ifv_m := ModelLibrary.build(Rules.get_def("ifv"), "usa")
	var pantsir_m := ModelLibrary.build(Rules.get_def("pantsir"), "russia")
	var mshorad_m := ModelLibrary.build(Rules.get_def("mshorad"), "usa")
	var howitzer_m := ModelLibrary.build(Rules.get_def("howitzer"), "russia")
	var a_gun := abrams_m.find_child("Gun", true, false) as Node3D
	var i_gun := ifv_m.find_child("Gun", true, false) as Node3D
	var h_gun := howitzer_m.find_child("Gun", true, false) as Node3D
	check(
		a_gun != null and i_gun != null and i_gun.scale.z < a_gun.scale.z,
		"IFV gun should be shorter than tank gun for silhouette separation"
	)
	check(
		h_gun != null and h_gun.scale.z > a_gun.scale.z and absf(h_gun.rotation.x) > 0.1,
		"howitzer should exaggerate elevated long gun tube"
	)
	check(
		not pantsir_m.find_children("AaRadarBar", "Node3D", true, false).is_empty(),
		"Pantsir should attach distinct AA search radar bar"
	)
	check(
		not mshorad_m.find_children("AaRadarBar", "Node3D", true, false).is_empty(),
		"M-SHORAD should attach distinct AA search radar bar"
	)
	for n: Node3D in [abrams_m, ifv_m, pantsir_m, mshorad_m, howitzer_m]:
		n.free()
	ModelLibrary.clear_cache()


func test_order_markers_spawn_and_expire() -> void:
	var markers := OrderMarkers.new()
	tree.root.add_child(markers)
	markers.show_move(Vector3(10.0, 0.0, 10.0))
	check_eq(markers.active_count(), 1, "move order spawns ground marker")
	check_eq(markers.last_kind(), "move", "move marker kind recorded")
	markers.show_attack_move(Vector3(14.0, 0.0, 12.0))
	check_eq(markers.active_count(), 2, "attack-move order spawns marker")
	check_eq(markers.last_kind(), "attack_move", "attack_move marker kind recorded")
	markers.show_attack_target(Vector3(18.0, 0.0, 14.0), 1.5, 42)
	check_eq(markers.active_count(), 3, "attack order spawns target flash marker")
	check_eq(markers.last_kind(), "attack", "attack marker kind recorded")
	markers.update_from(null, 0.0, 0.3)
	check_eq(markers.active_count(), 3, "markers remain visible briefly after spawn")
	markers.update_from(null, 0.0, 1.0)
	check_eq(markers.active_count(), 0, "order markers fade out and clean up cleanly")
	markers.queue_free()
	await tree.process_frame


func test_economy_status_indicators() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	for e: Entity in sim.entities.values():
		if e.def.id != "oil_derrick":
			e.dead = true
	sim.step()
	var cy := sim.spawn_building("construction_yard", 0, Vector2i(16, 16))
	var ref := sim.spawn_building("refinery", 0, Vector2i(20, 16))
	var wf := sim.spawn_building("war_factory", 0, Vector2i(16, 20))
	var rad := sim.spawn_building("radar", 0, Vector2i(20, 20))
	SimEconomy.refresh_owned(sim)

	sim.players[0].credits = 2000
	sim.players[0].queue(EntityDef.Category.VEHICLE).append("abrams")
	var build_t := Rules.get_def("abrams").build_ticks
	sim.players[0].progress[EntityDef.Category.VEHICLE] = Fx.div(build_t * 50, 100) * 100

	var working := sim.spawn_unit("tanker", 0, Vector2i(14, 18))
	working.order = Entity.Order.HARVEST
	working.harvest_state = Entity.HarvestState.PUMPING
	working.cargo = 10
	var idle := sim.spawn_unit("tanker", 0, Vector2i(14, 20))
	idle.order = Entity.Order.IDLE

	var well_idxs: Array[int] = []
	for idx: int in sim.map.oil_max.size():
		if sim.map.oil_max[idx] > 0:
			well_idxs.append(idx)
	check(well_idxs.size() >= 2, "map should contain oil wells")
	sim.map.oil[well_idxs[0]] = 0
	sim.map.oil[well_idxs[1]] = Fx.div(sim.map.oil_max[well_idxs[1]], 2)

	var info := StatusOverlay.collect_indicators(sim, -1)
	var unpowered: Array[int] = info["unpowered"]
	check(unpowered.has(ref.id), "Refinery shows unpowered icon when power is low")
	check(unpowered.has(wf.id), "War Factory shows unpowered icon when power is low")
	check(unpowered.has(rad.id), "Radar shows unpowered icon when power is low")
	check(not unpowered.has(cy.id), "Construction Yard (power producer) is not flagged unpowered")

	var producing: Dictionary[int, float] = info["producing"]
	check(producing.has(wf.id), "War Factory shows production progress when building a vehicle")
	check(
		producing.get(wf.id, 0.0) >= 0.45 and producing.get(wf.id, 0.0) <= 0.55,
		"War Factory production progress should read ~50%% (got %.2f)" % producing.get(wf.id, 0.0)
	)

	var idle_t: Array[int] = info["idle_tankers"]
	var work_t: Array[int] = info["working_tankers"]
	check(idle_t.has(idle.id), "idle tanker should be flagged idle")
	check(work_t.has(working.id), "pumping tanker should be flagged working")

	check(
		is_equal_approx(StatusOverlay.well_fill_ratio(sim.map, well_idxs[0]), 0.0),
		"dry well should report 0.0 fill ratio"
	)
	var half_r := StatusOverlay.well_fill_ratio(sim.map, well_idxs[1])
	check(half_r > 0.45 and half_r < 0.55, "half-depleted well should report ~0.5 fill ratio")

	sim.spawn_building("power_plant", 0, Vector2i(24, 16))
	sim.spawn_building("power_plant", 0, Vector2i(24, 20))
	SimEconomy.refresh_owned(sim)
	var after_info := StatusOverlay.collect_indicators(sim, -1)
	check(
		(after_info["unpowered"] as Array[int]).is_empty(),
		"unpowered icons clear once power plants restore grid"
	)


func _first_team_shader(root_node: Node3D) -> ShaderMaterial:
	for ch: Node in root_node.find_children("*", "MeshInstance3D", true, false):
		var mi := ch as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		for s: int in mi.mesh.get_surface_count():
			var sm := mi.get_surface_override_material(s) as ShaderMaterial
			if sm != null and float(sm.get_shader_parameter("team_strength")) > 0.0:
				return sm
	return null
