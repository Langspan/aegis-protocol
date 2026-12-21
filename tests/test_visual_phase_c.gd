## Phase C regression tests: graphics presets (apply/persist/migrate/lockstep), per-preset
## shadow configuration, unified WorldLook between live game and trailer capture, and bounded
## exposure through combat blasts.
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"
const BRIDGE_SCRIPT := preload("res://tools/bridge_scenario.gd")
const TRAILER_SCRIPT := preload("res://tools/record_trailer.gd")
const PRESET_SAVE_PATH := "user://test_phase_c_presets.json"


func test_graphics_presets_apply_persist_and_migrate_old_saves() -> void:
	GraphicsSettings.reset_defaults()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PRESET_SAVE_PATH))

	var legacy_v4 := {
		"version": 4,
		"best_score": 321,
		"campaign_state": {"campaign_version": 2, "turn": 4},
	}
	var migrated := SaveData.from_dict(legacy_v4)
	check_eq(migrated.best_score, 321, "v4 migration preserves best_score")
	check_eq(
		int(migrated.campaign_state.get("turn", 0)), 4, "v4 migration preserves campaign_state"
	)
	check_eq(
		migrated.graphics_preset,
		SaveData.DEFAULT_GRAPHICS_PRESET,
		"v4 migration defaults graphics_preset to high"
	)
	var junk := SaveData.from_dict({"version": 5, "graphics_preset": "invalid_tier"})
	check_eq(junk.graphics_preset, "high", "unknown graphics preset falls back safely to high")

	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.call(
		"start",
		"usa",
		0,
		4201,
		false,
		"auto",
		"temperate",
		AiDifficulty.NORMAL,
		MapData.MAP_CROSSROADS
	)
	await tree.process_frame

	var start_menu: StartMenu = main.get_node("UI/StartMenu")
	var debug_menu: DebugMenu = main.get_node("UI/DebugMenu")
	var world: WorldView = main.get_node("WorldView")
	var env: Environment = (main.get_node("WorldEnvironment") as WorldEnvironment).environment
	var cam: RtsCamera = main.get_node("RtsCamera")

	check_eq(
		start_menu.graphics_picker().item_count,
		GraphicsSettings.ORDER.size(),
		"StartMenu exposes all graphics presets"
	)
	check_eq(
		debug_menu.graphics_picker().item_count,
		GraphicsSettings.ORDER.size(),
		"F1 DebugMenu exposes all graphics presets"
	)

	GraphicsSettings.set_preset(GraphicsSettings.LOW, true, PRESET_SAVE_PATH)
	cam.set_zoom(6.0, true)
	await tree.process_frame
	check_eq(tree.root.msaa_3d, Viewport.MSAA_DISABLED, "Low preset disables MSAA")
	check_eq(tree.root.screen_space_aa, Viewport.SCREEN_SPACE_AA_FXAA, "Low preset uses FXAA")
	check(not tree.root.use_taa, "Low preset keeps TAA off")
	check(tree.root.scaling_3d_scale < 0.85, "Low preset lowers render scale")
	check(not env.ssao_enabled, "Low preset disables SSAO")
	check(not env.ssil_enabled, "Low preset disables SSIL")
	check(not env.volumetric_fog_enabled, "Low preset disables volumetric fog even close up")
	check(tree.root.mesh_lod_threshold > 2.0, "Low preset raises mesh LOD threshold")
	var low_foliage := _visible_foliage_instances(world.terrain)
	var low_selected_idx := GraphicsSettings.ORDER.find(GraphicsSettings.LOW)
	check_eq(
		start_menu.graphics_picker().selected, low_selected_idx, "StartMenu picker syncs to Low"
	)
	check_eq(debug_menu.graphics_picker().selected, low_selected_idx, "F1 picker syncs to Low")

	var origin := WorldSpace.cell_center(Vector2i(40, 40))
	world.effects.clear_all()
	world.effects.blast(origin, true, 0.0)
	var low_particles := world.effects.active_particle_count()

	GraphicsSettings.set_preset(GraphicsSettings.HIGH, true, PRESET_SAVE_PATH)
	await tree.process_frame
	var high_foliage := _visible_foliage_instances(world.terrain)
	check_eq(tree.root.msaa_3d, Viewport.MSAA_4X, "High preset enables 4x MSAA")
	check(is_equal_approx(tree.root.scaling_3d_scale, 1.0), "High preset renders at 1.0 scale")
	check(env.ssao_enabled, "High preset enables SSAO")
	check(not env.ssil_enabled, "High preset keeps SSIL off for 60 fps target")
	check(env.volumetric_fog_enabled, "High preset enables close-up volumetric fog")
	check(
		high_foliage > low_foliage,
		"High preset restores fuller foliage (%d vs %d)" % [high_foliage, low_foliage]
	)
	world.effects.clear_all()
	world.effects.blast(origin, true, 0.0)
	var high_particles := world.effects.active_particle_count()
	check(
		high_particles > low_particles,
		"High preset emits more VFX particles than Low (%d vs %d)" % [high_particles, low_particles]
	)

	GraphicsSettings.set_preset(GraphicsSettings.ULTRA, true, PRESET_SAVE_PATH)
	await tree.process_frame
	check(env.ssil_enabled, "Ultra preset enables SSIL indirect bounce")
	check(tree.root.mesh_lod_threshold < 0.8, "Ultra preset tightens mesh LOD threshold")

	var sd := SaveStore.load_data(PRESET_SAVE_PATH)
	sd.best_score = 777
	SaveStore.save_data(sd, PRESET_SAVE_PATH)
	GraphicsSettings.set_preset(GraphicsSettings.MEDIUM, true, PRESET_SAVE_PATH)
	GraphicsSettings.set_preset(GraphicsSettings.HIGH, false)
	var loaded_preset := GraphicsSettings.load_from_save(PRESET_SAVE_PATH)
	check_eq(loaded_preset, GraphicsSettings.MEDIUM, "saved graphics preset reloads from SaveStore")
	check_eq(
		SaveStore.load_data(PRESET_SAVE_PATH).best_score,
		777,
		"saving graphics preset preserves existing SaveData fields"
	)

	GraphicsSettings.set_preset(GraphicsSettings.LOW, false)
	var h_low := int(BRIDGE_SCRIPT.ScenarioRunner.run_headless(60)["final_hash"])
	GraphicsSettings.set_preset(GraphicsSettings.ULTRA, false)
	var h_ultra := int(BRIDGE_SCRIPT.ScenarioRunner.run_headless(60)["final_hash"])
	check_eq(h_low, h_ultra, "graphics presets are view-only and keep lockstep hash identical")

	main.queue_free()
	await tree.process_frame
	GraphicsSettings.reset_defaults()
	WorldLook.clear_refs()
	ModelLibrary.clear_cache()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PRESET_SAVE_PATH))


func test_shadow_settings_scale_per_preset_and_zoom() -> void:
	GraphicsSettings.reset_defaults()
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.call(
		"start", "usa", 0, 7, false, "auto", "desert", AiDifficulty.NORMAL, MapData.MAP_RANDOM
	)
	await tree.process_frame
	var sun: DirectionalLight3D = main.get_node("Sun")
	var cam: RtsCamera = main.get_node("RtsCamera")

	cam.set_zoom(40.0, true)
	GraphicsSettings.set_preset(GraphicsSettings.LOW, false)
	check_eq(
		sun.directional_shadow_mode,
		DirectionalLight3D.SHADOW_ORTHOGONAL,
		"Low strategic uses 1-split orthogonal shadows"
	)
	var low_dist := sun.directional_shadow_max_distance

	GraphicsSettings.set_preset(GraphicsSettings.MEDIUM, false)
	check_eq(
		sun.directional_shadow_mode,
		DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
		"Medium strategic uses 2-split shadows"
	)
	var med_dist := sun.directional_shadow_max_distance

	GraphicsSettings.set_preset(GraphicsSettings.HIGH, false)
	check_eq(
		sun.directional_shadow_mode,
		DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
		"High strategic uses 2-split shadows with full viewport Split 0"
	)
	check(
		sun.directional_shadow_split_1 >= 0.60, "High strategic Split 0 covers 40 m play viewport"
	)
	check(sun.shadow_normal_bias <= 0.70, "High strategic keeps tight normal bias against hovering")
	var high_dist := sun.directional_shadow_max_distance

	GraphicsSettings.set_preset(GraphicsSettings.ULTRA, false)
	check_eq(
		sun.directional_shadow_mode,
		DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS,
		"Ultra strategic upgrades to 4-split blended shadows"
	)
	var ultra_dist := sun.directional_shadow_max_distance
	check(
		low_dist < med_dist and med_dist < high_dist and high_dist < ultra_dist,
		"shadow max distance increases monotonically Low < Medium < High < Ultra"
	)

	cam.set_zoom(6.0, true)
	GraphicsSettings.set_preset(GraphicsSettings.LOW, false)
	check_eq(
		sun.directional_shadow_mode,
		DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
		"Low close uses 2-split shadows"
	)
	GraphicsSettings.set_preset(GraphicsSettings.HIGH, false)
	check_eq(
		sun.directional_shadow_mode,
		DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS,
		"High close uses 4-split contact shadows"
	)

	main.queue_free()
	await tree.process_frame
	GraphicsSettings.reset_defaults()
	WorldLook.clear_refs()
	ModelLibrary.clear_cache()


func test_trailer_capture_shares_world_look_with_no_grade_overrides() -> void:
	GraphicsSettings.reset_defaults()
	var src := FileAccess.get_file_as_string("res://tools/record_trailer.gd")
	check(
		(
			not src.contains("func apply_trailer_look")
			and not src.contains("func _sync_trailer_grade")
		),
		"record_trailer.gd no longer defines trailer-only grade or sun overrides"
	)
	check(
		not src.contains("env.fog_density") and not src.contains("env.adjustment_saturation"),
		"record_trailer.gd does not override fog density or saturation"
	)

	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.call(
		"start",
		"usa",
		0,
		4201,
		false,
		"auto",
		"temperate",
		AiDifficulty.NORMAL,
		MapData.MAP_CROSSROADS
	)
	var cam: RtsCamera = main.get_node("RtsCamera")
	var env: Environment = (main.get_node("WorldEnvironment") as WorldEnvironment).environment
	var sun: DirectionalLight3D = main.get_node("Sun")
	cam.set_zoom(40.0, true)
	var live_snap := _lighting_snapshot(env, sun)

	var recorder: SceneTree = TRAILER_SCRIPT.new()
	recorder.call("start_match", main, "temperate", MapData.MAP_CROSSROADS, 4201, false)
	cam.set_zoom(40.0, true)
	var cap_snap := _lighting_snapshot(env, sun)
	for k: String in live_snap:
		check(
			live_snap[k] == cap_snap[k],
			(
				"trailer capture matches live game WorldLook for %s (%s vs %s)"
				% [k, str(live_snap[k]), str(cap_snap[k])]
			)
		)

	var debug_menu: DebugMenu = main.get_node("UI/DebugMenu")
	check_eq(
		debug_menu.time_of_day_picker().item_count,
		WorldLook.TIMES_OF_DAY.size(),
		"F1 DebugMenu exposes player-accessible Time of Day selector"
	)
	WorldLook.set_time_of_day(WorldLook.TIME_LATE_AFTERNOON)
	var late_pitch := rad_to_deg(sun.rotation.x)
	check(
		late_pitch > -25.0 and late_pitch < -18.0,
		"player Late Afternoon setting lowers sun cleanly (%.1f deg)" % late_pitch
	)
	WorldLook.set_time_of_day(WorldLook.TIME_DAY)

	OverlayPolicy.clear_override()
	recorder.free()
	main.queue_free()
	await tree.process_frame
	GraphicsSettings.reset_defaults()
	WorldLook.clear_refs()
	ModelLibrary.clear_cache()


func test_world_look_lighting_sky_fill_and_exposure_bounded_through_blast() -> void:
	GraphicsSettings.reset_defaults()
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	var env: Environment = (main.get_node("WorldEnvironment") as WorldEnvironment).environment
	var sun: DirectionalLight3D = main.get_node("Sun")
	var cam: RtsCamera = main.get_node("RtsCamera")
	var world: WorldView = main.get_node("WorldView")

	for biome: String in ["desert", "temperate"]:
		main.call(
			"start",
			"usa",
			0,
			4201,
			false,
			"auto",
			biome,
			AiDifficulty.NORMAL,
			MapData.MAP_CROSSROADS
		)
		await tree.process_frame
		check(
			env.ambient_light_sky_contribution < 0.50,
			(
				"%s caps sky_contribution to prevent HDR washout (%.2f)"
				% [biome, env.ambient_light_sky_contribution]
			)
		)
		check(
			sun.light_energy >= 1.80,
			"%s direct sun key separates sunlit vs shaded faces (%.2f)" % [biome, sun.light_energy]
		)
		var pitch := rad_to_deg(sun.rotation.x)
		check(
			pitch > -45.0 and pitch < -20.0,
			"%s sun uses side-raking world-space angle (%.1f deg)" % [biome, pitch]
		)

	cam.set_zoom(12.0, true)
	await tree.process_frame
	var exp_before := env.tonemap_exposure
	var attr := cam.camera.attributes
	check(
		attr == null or not attr.auto_exposure_enabled,
		"auto-exposure stays off so blasts never darken surrounding battlefield"
	)
	var origin := WorldSpace.cell_center(Vector2i(40, 40))
	world.effects.strike_impact(origin, true)
	world.effects.bomb(origin + Vector3(2.0, 0.0, -2.0))
	for _i: int in 6:
		await tree.process_frame
		check(
			is_equal_approx(env.tonemap_exposure, exp_before),
			"exposure remains constant through heavy blast salvo"
		)
		check(
			env.volumetric_fog_emission_energy <= 0.12,
			"volumetric fog emission stays bounded through blast haze"
		)

	main.queue_free()
	await tree.process_frame
	GraphicsSettings.reset_defaults()
	WorldLook.clear_refs()
	ModelLibrary.clear_cache()


func _visible_foliage_instances(terrain: Node) -> int:
	var total := 0
	for node: Node in terrain.find_children("*", "MultiMeshInstance3D", true, false):
		var mmi := node as MultiMeshInstance3D
		if mmi == null or mmi.multimesh == null:
			continue
		var matched := false
		for prefix: String in GraphicsSettings.FOLIAGE_PREFIXES:
			if mmi.name.begins_with(prefix):
				matched = true
				break
		if not matched:
			continue
		var vis := mmi.multimesh.visible_instance_count
		total += mmi.multimesh.instance_count if vis < 0 else vis
	return total


func _lighting_snapshot(env: Environment, sun: DirectionalLight3D) -> Dictionary:
	return {
		"sun_rot": sun.rotation,
		"sun_color": sun.light_color,
		"sun_energy": sun.light_energy,
		"sun_ang": sun.light_angular_distance,
		"sky_contrib": env.ambient_light_sky_contribution,
		"amb_energy": env.ambient_light_energy,
		"exposure": env.tonemap_exposure,
		"fog_density": env.fog_density,
		"fog_color": env.fog_light_color,
		"sat": env.adjustment_saturation,
		"contrast": env.adjustment_contrast,
		"bright": env.adjustment_brightness,
	}
