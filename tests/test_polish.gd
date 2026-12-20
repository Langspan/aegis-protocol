## Verifies the gameplay recording polish pass: readable capped/height-thinned smoke,
## spectate mode scoreboard sidebar, PBR animated Blender pumpjack with LOD1, and
## non-blank sculpted/textured US & Russia soldier faces.
extends TestCase


func test_smoke_is_capped_and_thins_at_rts_camera_height() -> void:
	ModelLibrary.clear_cache()
	DamageFire.clear_smoke_budget()
	var vfx := VfxAssets.new()
	vfx.update_smoke_for_camera_height(4.0)
	var cine_alpha := vfx.dark_smoke_mat.albedo_color.a
	var cine_light_alpha := vfx.smoke_mat.albedo_color.a
	vfx.update_smoke_for_camera_height(30.0)
	var rts_alpha := vfx.dark_smoke_mat.albedo_color.a
	var rts_light_alpha := vfx.smoke_mat.albedo_color.a
	check(
		rts_alpha < cine_alpha * 0.65,
		"dark smoke should thin at RTS height (rts=%.2f vs cine=%.2f)" % [rts_alpha, cine_alpha]
	)
	check(
		rts_light_alpha < cine_light_alpha * 0.65,
		(
			"light smoke should thin at RTS height (rts=%.2f vs cine=%.2f)"
			% [rts_light_alpha, cine_light_alpha]
		)
	)

	var holder := Node3D.new()
	tree.root.add_child(holder)
	var fires: Array[DamageFire] = []
	for i: int in 7:
		var df := DamageFire.new()
		df.setup(vfx, Vector2i(2, 2))
		holder.add_child(df)
		df.set_level(2)
		fires.append(df)
	check(
		DamageFire.active_smoke_count() <= DamageFire.MAX_ACTIVE_SMOKE,
		(
			"burning building smoke emitters should cap at %d (got %d)"
			% [DamageFire.MAX_ACTIVE_SMOKE, DamageFire.active_smoke_count()]
		)
	)
	check(DamageFire.active_smoke_count() == DamageFire.MAX_ACTIVE_SMOKE, "should use smoke budget")

	var fx := Effects.new()
	holder.add_child(fx)
	fx.setup(vfx)
	var tank_def := Rules.get_def("abrams")
	for i: int in 8:
		fx.wreck(tank_def, Vector3(float(i) * 3.0, 0.0, 0.0), 0.0)
	var wr := fx.wreckage()
	check_eq(wr.wreck_count(), 8, "all 8 charred wrecks should remain visible")
	check(
		wr.smoking_wreck_count() <= WreckageFx.MAX_SMOKING_WRECKS,
		(
			"concurrent smoking wrecks should cap at %d (got %d)"
			% [WreckageFx.MAX_SMOKING_WRECKS, wr.smoking_wreck_count()]
		)
	)
	wr.step_fx(WreckageFx.WRECK_ACTIVE_SMOKE_TIME + 0.5)
	check_eq(wr.smoking_wreck_count(), 0, "wreck smoke should fade out faster than hull cleanup")

	for i: int in 6:
		fx.blast(Vector3(float(i) * 4.0, 0.0, 8.0), true, 0.0)
	check(
		fx.active_explosion_smoke_count() <= Effects.MAX_EXPLOSION_SMOKE,
		(
			"concurrent explosion smoke emitters should cap at %d (got %d)"
			% [Effects.MAX_EXPLOSION_SMOKE, fx.active_explosion_smoke_count()]
		)
	)

	holder.queue_free()
	await tree.process_frame
	DamageFire.clear_smoke_budget()
	ModelLibrary.clear_cache()


func test_spectate_sidebar_hides_empty_build_headers_and_shows_both_players() -> void:
	ModelLibrary.clear_cache()
	var main := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.call("start", "usa", 0, 7, true)
	await tree.process_frame
	var sidebar := main.find_child("Sidebar", true, false) as Sidebar
	var game := main.get_node("Game") as Game
	check(sidebar != null, "main scene should create Sidebar")
	if sidebar != null:
		check(
			not sidebar.is_build_panel_visible(),
			"spectate mode must hide empty build section headers"
		)
		var panel := sidebar.find_child("SpectatePanel", true, false) as SpectatePanel
		check(panel != null and panel.visible, "spectate sidebar should show SpectatePanel")
		var txt := panel.summary_text() if panel != null else ""
		check(txt.contains("SPECTATING"), "spectate sidebar should show SPECTATING header")
		check(txt.contains("United States"), "spectate sidebar should show United States")
		check(txt.contains("Russia"), "spectate sidebar should show Russia")
		check(txt.contains("Power"), "spectate sidebar should show power stats")
		check(txt.contains("Army $"), "spectate sidebar should show army value")

		var p0_before := SpectatePanel.compute_player_summary(game.sim, 0)
		var abrams_cost := Rules.get_def("abrams").cost
		game.sim.spawn_unit("abrams", 0, Vector2i(20, 20))
		var p0_after := SpectatePanel.compute_player_summary(game.sim, 0)
		check_eq(
			int(p0_after["army_value"]),
			int(p0_before["army_value"]) + abrams_cost,
			"spectate army value should reflect spawned units"
		)

		main.call("start", "usa", 0, 7, false)
		await tree.process_frame
		check(sidebar.is_build_panel_visible(), "normal play mode should show build sections")
		check(panel == null or not panel.visible, "normal play mode should hide SpectatePanel")

	main.queue_free()
	await tree.process_frame
	ModelLibrary.clear_cache()


func test_pumpjack_uses_pbr_lod1_model_and_animates_while_running() -> void:
	ModelLibrary.clear_cache()
	var manifest := ModelLibrary.manifest()
	check(manifest.has("pumpjack"), "manifest.json should include pumpjack")
	var entry: Dictionary = manifest.get("pumpjack", {})
	check(ResourceLoader.exists(str(entry.get("path", ""))), "pumpjack_hq.glb should exist")
	check(ResourceLoader.exists(str(entry.get("lod1", ""))), "pumpjack_lod1.glb should exist")

	var pj := PumpjackView.new()
	tree.root.add_child(pj)
	await tree.process_frame
	var beams := pj.find_children("WalkingBeam", "Node3D", true, false)
	var cranks := pj.find_children("CrankArm", "Node3D", true, false)
	var lod1s := pj.find_children("LOD1", "Node3D", true, false)
	check(beams.size() >= 2, "pumpjack should expose WalkingBeam on both HQ and LOD1")
	check(cranks.size() >= 2, "pumpjack should expose CrankArm on both HQ and LOD1")
	check(not lod1s.is_empty(), "pumpjack should attach LOD1 child via VehicleMaterials")

	var pbr_count := 0
	for n: Node in pj.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi != null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
			if mi.get_surface_override_material(0) is ShaderMaterial:
				pbr_count += 1
	check(pbr_count >= 2, "pumpjack meshes should use VehicleMaterials vehicle_pbr shader")

	var a0 := pj.beam_angle()
	pj._process(0.45)
	var a1 := pj.beam_angle()
	check(absf(a1 - a0) > 0.02, "walking beam should rock while pumpjack is running")
	pj.running = false
	pj._process(0.45)
	check(is_equal_approx(pj.beam_angle(), a1), "walking beam should stop when well runs dry")

	pj.queue_free()
	await tree.process_frame
	ModelLibrary.clear_cache()


func test_kitbashed_soldiers_have_detailed_face_features_not_blank_mannequins() -> void:
	ModelLibrary.clear_cache()
	var us_path := "res://assets/models/infantry/soldier_us_hq_Soldier_US_Atlas_albedo.jpg"
	var ru_path := "res://assets/models/infantry/soldier_ru_hq_Soldier_RU_Atlas_albedo.jpg"
	check(ResourceLoader.exists(us_path), "US soldier atlas albedo should exist")
	check(ResourceLoader.exists(ru_path), "RU soldier atlas albedo should exist")
	var us_tex := load(us_path) as Texture2D
	var ru_tex := load(ru_path) as Texture2D
	check(us_tex != null and ru_tex != null, "soldier atlas textures should load")
	if us_tex == null or ru_tex == null:
		return
	var us_img := us_tex.get_image()
	var ru_img := ru_tex.get_image()
	# WHY: tile 0 sits at bottom-left of the 4x4 atlas; sample front face to verify non-flat detail.
	var us_var := _face_luminance_range(us_img)
	var ru_var := _face_luminance_range(ru_img)
	check(
		us_var > 0.35,
		"US soldier face tile should have real eye/brow/nose contrast (range=%.3f)" % us_var
	)
	check(
		ru_var > 0.35,
		"RU soldier face tile should have balaclava/eye contrast (range=%.3f)" % ru_var
	)
	var lower_diff := _lower_face_mean_luma(us_img) - _lower_face_mean_luma(ru_img)
	check(
		lower_diff > 0.15,
		"RU lower face (balaclava) should be darker than US exposed skin (diff=%.3f)" % lower_diff
	)
	ModelLibrary.clear_cache()


func _face_luminance_range(img: Image) -> float:
	var h := img.get_height()
	var tile := Fx.div(img.get_width(), 4)
	var y0 := h - tile
	var mn := 1.0
	var mx := 0.0
	for y: int in range(y0 + int(tile * 0.48), y0 + int(tile * 0.85), 4):
		for x: int in range(int(tile * 0.30), int(tile * 0.70), 4):
			var c := img.get_pixel(x, y)
			var l := c.get_luminance()
			mn = minf(mn, l)
			mx = maxf(mx, l)
	return mx - mn


func _lower_face_mean_luma(img: Image) -> float:
	var h := img.get_height()
	var tile := Fx.div(img.get_width(), 4)
	var y0 := h - tile
	var total := 0.0
	var count := 0
	for y: int in range(y0 + int(tile * 0.70), y0 + int(tile * 0.88), 4):
		for x: int in range(int(tile * 0.36), int(tile * 0.64), 4):
			total += img.get_pixel(x, y).get_luminance()
			count += 1
	return total / float(maxi(count, 1))
