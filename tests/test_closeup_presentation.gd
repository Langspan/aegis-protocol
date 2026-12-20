## Regression tests for the close-up (4-15 m) presentation pass:
## soft billowing smoke shader & caps, feathered rotor discs & rotor-wash timing,
## pinpoint HDR flares with continuous ribbon trails, helicopter vehicle_pbr materials,
## natural non-striped oil-field terrain, and thin selective 40 m range circles.
extends TestCase


func test_closeup_smoke_and_vfx_emitters_are_soft_and_capped() -> void:
	Presentation.reset()
	var assets := VfxAssets.new()
	check(assets.billow_noise_tex != null, "seamless billow noise texture is generated")
	check(assets.soft_smoke_mat is ShaderMaterial, "soft_smoke_mat uses custom billow shader")
	check(assets.soft_dark_smoke_mat is ShaderMaterial, "soft_dark_smoke_mat uses billow shader")
	check(
		float(assets.soft_smoke_mat.get_shader_parameter("proximity_fade_distance")) > 0.2,
		"soft smoke enables depth proximity fade"
	)
	check(assets.smoke_mat.proximity_fade_enabled, "legacy smoke_mat enables proximity fade")
	var smoke_img := assets.smoke_tex.get_image()
	check(
		smoke_img.get_pixel(0, 0).a <= 0.01 and smoke_img.get_pixel(64, 0).a <= 0.01,
		"smoke sprite texture thins cleanly to zero at the quad edges"
	)

	var vfx := CombatVfx.new()
	tree.root.add_child(vfx)
	vfx.setup(assets)
	Presentation.update_from_zoom(4.0)
	for i: int in 6:
		vfx.spawn_smoke_screen(Vector3(float(i) * 4.0, 0.0, 0.0), 1.0)
	var smoke_nodes := vfx.find_children("SmokeScreen_*", "GPUParticles3D", false, false)
	check_eq(smoke_nodes.size(), CombatVfx.SMOKE_SCREEN_POOL, "smoke screen pool stays capped")
	for n: Node in smoke_nodes:
		var p := n as GPUParticles3D
		check(p.amount <= 24, "smoke screen uses fewer large overlapping puffs (got %d)" % p.amount)
		check(p.material_override is ShaderMaterial, "smoke screen uses soft billow ShaderMaterial")

	var flare_info := vfx.flare_core_info()
	var core_r := float(flare_info["radius"])
	var core_hdr: Color = flare_info["hdr_color"]
	check(core_r > 0.0 and core_r <= 0.05, "flare core is a tiny pinpoint (r=%.3f)" % core_r)
	check(
		core_hdr.r > 8.0 and core_hdr.g > 6.0,
		"flare core uses high HDR white-yellow luminance for ACES bloom"
	)
	vfx.spawn_flares(Vector3(0.0, 3.0, 0.0), Vector3.RIGHT)
	for step_i: int in 12:
		vfx._process(0.05)
	var ribbon_mi := vfx.find_child("FlareSmokeRibbons", true, false) as MeshInstance3D
	check(
		ribbon_mi != null and (ribbon_mi.mesh as ImmediateMesh).get_surface_count() > 0,
		"flares generate continuous white smoke trail ribbons as they arc"
	)
	vfx.queue_free()
	await tree.process_frame
	Presentation.reset()


func test_rotor_disc_and_wash_have_zero_rim_alpha_and_linger_fade() -> void:
	Presentation.reset()
	var rim_a := HeliAnimator.rotor_disc_rim_alpha()
	check(rim_a <= 0.01, "rotor disc outer rim alpha must fade to zero (got %.3f)" % rim_a)
	var disc_tex := HeliAnimator.rotor_disc_texture()
	check(disc_tex != null, "motion-blurred rotor disc texture builds cleanly")
	var img := disc_tex.get_image()
	var mid_sample := img.get_pixel(Fx.div(img.get_width(), 2) + 28, Fx.div(img.get_height(), 2))
	check(
		mid_sample.a > 0.05 and mid_sample.a < 0.75,
		"rotor disc sweep is semi-transparent (got %.2f)" % mid_sample.a
	)

	var assets := VfxAssets.new()
	var wash := RotorWashFx.new()
	tree.root.add_child(wash)
	wash.setup(assets)
	Presentation.update_from_zoom(4.0)
	for i: int in 6:
		wash.pulse(100 + i, Vector3(float(i) * 5.0, 0.0, 0.0), 1.0)
	check(
		wash.active_wash_count() <= RotorWashFx.MAX_ACTIVE_WASH,
		"concurrent rotor washes stay capped at %d" % RotorWashFx.MAX_ACTIVE_WASH
	)
	check(
		RotorWashFx.LINGER_HOLD_SEC >= 9.0 and RotorWashFx.LINGER_HOLD_SEC <= 10.5,
		"rotor wash lingers ~9-10 s after liftoff"
	)
	check(
		RotorWashFx.FADE_OUT_SEC >= 9.0 and RotorWashFx.FADE_OUT_SEC <= 11.0,
		"rotor wash fades over ~10 s after linger"
	)
	var slot_em := wash.find_children("*", "GPUParticles3D", true, false)
	check(not slot_em.is_empty(), "rotor wash creates dust emitters")
	for em_n: Node in slot_em:
		var gp := em_n as GPUParticles3D
		check(gp.amount <= 50, "rotor wash emitter respects particle cap (got %d)" % gp.amount)
		check(gp.material_override is ShaderMaterial, "rotor wash uses soft billow dust shader")
	wash.queue_free()
	await tree.process_frame
	Presentation.reset()


func test_helicopters_use_vehicle_pbr_pipeline_with_panel_lines() -> void:
	ModelLibrary.clear_cache()
	Presentation.reset()
	var sim := SimHelpers.new_match(7, [false, false])
	for def_id: String in ["transport_heli", "attack_heli"]:
		var u := sim.spawn_unit(def_id, 0, Vector2i(24, 24))
		var v := EntityView.new()
		v.setup(u, null, "usa")
		var pbr_mats := 0
		var has_panel_uniform := false
		for ch: Node in v.model.find_children("*", "MeshInstance3D", true, false):
			var mi := ch as MeshInstance3D
			if mi == null or mi.mesh == null or mi.name.contains("RotorDisc"):
				continue
			for s: int in mi.mesh.get_surface_count():
				var sm := mi.get_surface_override_material(s) as ShaderMaterial
				if sm != null and sm.shader != null:
					if sm.shader.resource_path.ends_with("vehicle_pbr.gdshader"):
						pbr_mats += 1
						if float(sm.get_shader_parameter("panel_contrast")) > 1.0:
							has_panel_uniform = true
		check(pbr_mats >= 2, "%s should apply vehicle_pbr.gdshader (got %d)" % [def_id, pbr_mats])
		check(has_panel_uniform, "%s should enable panel line seams on fuselage" % def_id)
		var main_disc := v.model.find_child("MainRotorDisc", true, false) as MeshInstance3D
		check(
			main_disc != null and not (main_disc.mesh is CylinderMesh),
			"%s MainRotorDisc must not use CylinderMesh (UV rim bug)" % def_id
		)
		v.free()
	ModelLibrary.clear_cache()


func test_temperate_terrain_avoids_striped_mud_and_range_circles_are_thin_and_selective() -> void:
	ModelLibrary.clear_cache()
	Presentation.reset()
	var temp_patch: Array = TerrainView.TEMPERATE_SURFACES["patch"]
	check(
		not temp_patch.has("temperate_mud"),
		"temperate terrain must not use striped ploughed temperate_mud texture"
	)
	check(
		TerrainView.TEMPERATE_SURFACES.has("gravel"),
		"temperate terrain includes natural gravel blend slot"
	)

	var sim := SimHelpers.new_match(7, [false, false])
	var terrain := TerrainView.new()
	tree.root.add_child(terrain)
	terrain.build(sim.map, "temperate")
	var ground := terrain.get_node_or_null("Ground") as MeshInstance3D
	check(
		ground != null and ground.material_override is ShaderMaterial, "ground uses ShaderMaterial"
	)
	if ground != null:
		var gm := ground.material_override as ShaderMaterial
		check(
			gm.get_shader_parameter("gravel_tex") != null,
			"ground shader binds gravel_tex for natural grass/dirt/gravel variation"
		)
	terrain.queue_free()

	check(
		TacticalOverlay3D.range_line_width() <= 0.14,
		(
			"range circle line width stays thin (1-2 px look, got %.3f m)"
			% TacticalOverlay3D.range_line_width()
		)
	)
	check(
		TacticalOverlay3D.RANGE_ALPHA <= 0.28,
		"range circle stays faint (alpha=%.2f)" % TacticalOverlay3D.RANGE_ALPHA
	)
	var abrams := sim.spawn_unit("abrams", 0, Vector2i(30, 30))
	var hawk := sim.spawn_unit("transport_heli", 0, Vector2i(32, 30))
	var rifle := sim.spawn_unit("rifleman", 0, Vector2i(34, 30))
	var arty := sim.spawn_unit("rocket_artillery", 0, Vector2i(36, 30))
	check(
		TacticalOverlay3D.should_show_range_for(abrams, 1),
		"single selected tank shows its weapon range circle"
	)
	check(
		TacticalOverlay3D.should_show_range_for(arty, 1),
		"single selected artillery shows its weapon range circle"
	)
	check(
		not TacticalOverlay3D.should_show_range_for(hawk, 1),
		"unarmed transport helicopter does not show a giant weapon range circle"
	)
	check(
		not TacticalOverlay3D.should_show_range_for(rifle, 1),
		"short-range rifle squad does not clutter screen with range circle"
	)
	check(
		not TacticalOverlay3D.should_show_range_for(abrams, 2),
		"multi-unit selection suppresses overlapping giant range circles"
	)
	await tree.process_frame
	ModelLibrary.clear_cache()
