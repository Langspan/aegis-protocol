## Tests for the dual-scale camera bands (4-80 m) and free spectator camera (V).
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"


func test_camera_bands_zoom_pitch_and_no_clipping() -> void:
	check(is_equal_approx(RtsCamera.MIN_ZOOM, 4.0), "MIN_ZOOM reaches 4 m close-up")
	check(is_equal_approx(RtsCamera.MAX_ZOOM, 80.0), "MAX_ZOOM reaches 80 m overview")
	check(
		is_equal_approx(RtsCamera.pitch_deg_for_zoom(80.0), -60.0),
		"overview pitch at 80 m is -60 deg"
	)
	check(
		is_equal_approx(RtsCamera.pitch_deg_for_zoom(60.0), -60.0),
		"overview pitch at 60 m is -60 deg"
	)
	check(
		is_equal_approx(RtsCamera.pitch_deg_for_zoom(40.0), -55.0),
		"default strategic pitch at 40 m is -55 deg"
	)
	check(
		is_equal_approx(RtsCamera.pitch_deg_for_zoom(30.0), -55.0),
		"strategic-tactical pitch at 30 m is -55 deg"
	)
	check(
		is_equal_approx(RtsCamera.pitch_deg_for_zoom(14.0), -40.0),
		"close-band top pitch at 14 m is -40 deg"
	)
	check(
		is_equal_approx(RtsCamera.pitch_deg_for_zoom(4.0), -15.0),
		"ground close pitch at 4 m is -15 deg"
	)
	var prev_pitch := RtsCamera.pitch_deg_for_zoom(80.0)
	for z_step: int in range(79, 3, -1):
		var cur_pitch := RtsCamera.pitch_deg_for_zoom(float(z_step))
		check(cur_pitch >= prev_pitch - 0.001, "pitch eases monotonically from 80 m to 4 m")
		prev_pitch = cur_pitch

	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.start("usa", 5, 7, false)
	await tree.process_frame
	var game: Game = main.get_node("Game")
	var rts_cam: RtsCamera = main.get_node("RtsCamera")

	var center := game.local_state().start_cell
	var tank := game.sim.spawn_unit("abrams", 0, center + Vector2i(2, 0))
	game.step_once()
	var tank_world := WorldSpace.to_world(tank.pos)
	rts_cam.focus(tank_world)
	rts_cam.set_zoom(4.0, true)
	check(is_equal_approx(rts_cam.zoom, 4.0), "camera zooms smoothly down to 4 m")
	check(
		is_equal_approx(Presentation.blend_t(), 0.0),
		"Presentation blend t is 0.0 at 4 m close zoom"
	)
	check(
		rts_cam.camera.global_position.y >= RtsCamera.MIN_CAM_HEIGHT - 0.01,
		"close camera stays above ground without clipping"
	)

	var blocker := game.sim.spawn_unit("abrams", 0, center + Vector2i(2, 2))
	game.step_once()
	var blocker_pos := WorldSpace.to_world(blocker.pos)
	rts_cam.focus(blocker_pos - Vector3(0.0, 0.0, 3.8))
	rts_cam.set_zoom(4.0, true)
	check(
		rts_cam.camera.global_position.y >= 2.3,
		"close camera lifts clear of a unit directly at the camera position"
	)

	rts_cam.set_zoom(40.0, true)
	check(
		is_equal_approx(Presentation.blend_t(), 1.0),
		"Presentation blend t is 1.0 at 40 m strategic zoom"
	)
	rts_cam.set_zoom(80.0, true)
	check(is_equal_approx(rts_cam.zoom, 80.0), "camera zooms out to 80 m overview")

	main.queue_free()
	await tree.process_frame
	ModelLibrary.clear_cache()


func test_free_spectator_camera_toggle_pause_slowmo_orbit_fly_and_no_shake() -> void:
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.start("usa", 5, 7, false)
	await tree.process_frame
	var game: Game = main.get_node("Game")
	var rts_cam: RtsCamera = main.get_node("RtsCamera")
	var player_input: PlayerInput = main.get_node("UI/PlayerInput")

	var saved_pivot := rts_cam.position
	rts_cam.set_zoom(46.0, true)
	var saved_zoom := rts_cam.zoom

	var press_v := InputEventKey.new()
	press_v.keycode = KEY_V
	press_v.pressed = true
	player_input._unhandled_key_input(press_v)
	check(rts_cam.is_spectator(), "V toggles free spectator camera on")
	check(
		is_equal_approx(Presentation.blend_t(), 0.0),
		"spectator camera uses close presentation blend t = 0"
	)

	var press_p := InputEventKey.new()
	press_p.keycode = KEY_P
	press_p.pressed = true
	player_input._unhandled_key_input(press_p)
	check(game.paused, "P pauses the game in spectator mode")
	var tick_paused := game.sim.tick
	game._process(0.5)
	check(game.sim.tick == tick_paused, "sim does not advance while paused in spectator mode")
	player_input._unhandled_key_input(press_p)
	check(not game.paused, "P again resumes the game in spectator mode")

	var press_t := InputEventKey.new()
	press_t.keycode = KEY_T
	press_t.pressed = true
	player_input._unhandled_key_input(press_t)
	check(
		is_equal_approx(game.speed, RtsCamera.SPEC_SLOW_MO),
		"T toggles 0.25x slow motion in spectator mode"
	)
	var before_slow := game.sim.tick
	game._process(0.27)
	var slow_steps := game.sim.tick - before_slow
	check(slow_steps <= 2, "0.25x slow motion slows sim tick rate")

	var start_cam_pos := rts_cam.camera.global_position
	rts_cam.spectator.fly(rts_cam, Vector3(1.0, 0.0, 1.0), 0.5)
	check(
		rts_cam.camera.global_position.distance_to(start_cam_pos) > 2.0,
		"free spectator camera flies with local WASD movement"
	)

	var pivot := Vector3(saved_pivot.x, 1.0, saved_pivot.z)
	rts_cam.spectator.set_pose(rts_cam, pivot + Vector3(0.0, 4.0, 10.0), pivot)
	var orbit_before := rts_cam.camera.global_position
	var radius_before := orbit_before.distance_to(pivot)
	rts_cam.spectator.orbit(rts_cam, 0.8, 0.0, pivot)
	var orbit_after := rts_cam.camera.global_position
	check(orbit_after.distance_to(orbit_before) > 2.0, "spectator camera orbits around pivot")
	check(
		absf(orbit_after.distance_to(pivot) - radius_before) < 0.25,
		"spectator orbit preserves radius around pivot"
	)

	var pos_before_shake := rts_cam.camera.global_position
	rts_cam.shake(pos_before_shake, 1.0)
	await tree.process_frame
	check(
		rts_cam.camera.global_position.distance_to(pos_before_shake) < 0.001,
		"no camera shake occurs in spectator mode"
	)

	player_input._unhandled_key_input(press_v)
	check(not rts_cam.is_spectator(), "V again exits free spectator mode")
	check(
		rts_cam.position.distance_to(saved_pivot) < 0.01,
		"exiting spectator returns RTS camera to its exact saved pivot"
	)
	check(
		is_equal_approx(rts_cam.zoom, saved_zoom), "exiting spectator restores the saved RTS zoom"
	)
	check(
		is_equal_approx(game.speed, 1.0) and not game.paused,
		"exiting spectator restores prior game speed and pause state"
	)

	var press_c := InputEventKey.new()
	press_c.keycode = KEY_C
	press_c.pressed = true
	player_input._unhandled_key_input(press_c)
	check(rts_cam.is_cinematic(), "C cinematic follow still works after spectator mode")
	player_input._unhandled_key_input(press_c)
	check(not rts_cam.is_cinematic(), "C exits cinematic follow cleanly")

	main.queue_free()
	await tree.process_frame
	ModelLibrary.clear_cache()


func test_post_processing_and_dof_driven_by_presentation_t() -> void:
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.start("usa", 5, 7, false)
	await tree.process_frame
	var rts_cam: RtsCamera = main.get_node("RtsCamera")
	var env: Environment = (main.get_node("WorldEnvironment") as WorldEnvironment).environment
	var sun: DirectionalLight3D = main.get_node("Sun")

	rts_cam.set_zoom(40.0, true)
	await tree.process_frame
	check(rts_cam.camera.attributes == null, "DOF is disabled at 40 m strategic zoom")
	check(not env.volumetric_fog_enabled, "volumetric fog is off at strategic zoom")
	check(env.ssao_intensity < 1.3, "SSAO is light at strategic zoom")
	check(env.fog_density < 0.002, "fog is light at strategic zoom")
	check(env.adjustment_contrast <= 1.06, "grade is clean and neutral at strategic zoom")
	check(
		sun.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
		"strategic uses fast 2-split shadows"
	)

	rts_cam.set_zoom(6.0, true)
	await tree.process_frame
	var dof := rts_cam.camera.attributes as CameraAttributesPractical
	check(
		dof != null and dof.dof_blur_far_enabled and dof.dof_blur_amount > 0.05,
		"DOF is enabled and focused at 6 m close zoom"
	)
	check(
		env.volumetric_fog_enabled and env.volumetric_fog_density > 0.008,
		"volumetric fog is enabled at close zoom"
	)
	check(env.ssao_intensity > 2.0, "SSAO is fuller at close zoom")
	check(env.fog_density > 0.003, "atmospheric fog deepens at close zoom")
	check(env.adjustment_contrast >= 1.12, "color grade is stronger at close zoom")
	check(
		sun.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS,
		"close zoom upgrades to tight 4-split contact shadows"
	)

	main.queue_free()
	await tree.process_frame
	WorldLook.clear_refs()
	ModelLibrary.clear_cache()


func test_zooming_in_increases_vfx_density_and_battlefield_marks_accumulate() -> void:
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.start("usa", 0, 7, true)
	await tree.process_frame
	var world: WorldView = main.get_node("WorldView")
	var rts_cam: RtsCamera = main.get_node("RtsCamera")
	var env: Environment = (main.get_node("WorldEnvironment") as WorldEnvironment).environment
	var atmo: BattleAtmosphere = world.get_node("Atmosphere")
	var origin := WorldSpace.cell_center(Vector2i(40, 40))

	var strat := _run_scripted_fight(rts_cam, world, atmo, env, origin, 40.0)
	var close := _run_scripted_fight(rts_cam, world, atmo, env, origin, 6.0)
	var ratio := float(int(close["particles"])) / maxf(float(int(strat["particles"])), 1.0)
	print(
		(
			(
				"  dual-scale density: strat_p=%d close_p=%d (%.2fx) | debris=%d->%d | "
				+ "haze=%d->%d | muzzle_lights=%d->%d | shimmer=%d->%d"
			)
			% [
				int(strat["particles"]),
				int(close["particles"]),
				ratio,
				int(strat["debris"]),
				int(close["debris"]),
				int(strat["haze_p"]),
				int(close["haze_p"]),
				int(strat["muzzle_lights"]),
				int(close["muzzle_lights"]),
				int(strat["shimmer"]),
				int(close["shimmer"]),
			]
		)
	)
	check(ratio >= 3.0, "close zoom must emit >= 3x particles vs strategic (got %.2fx)" % ratio)
	check(
		int(close["debris"]) > int(strat["debris"]) and int(close["debris"]) >= 12,
		"close zoom spawns clearly more physical debris chunks"
	)
	check(
		int(close["muzzle_lights"]) > 0 and int(strat["muzzle_lights"]) == 0,
		"muzzle flash lights fire close up only, never at strategic zoom"
	)
	check(
		int(close["shimmer"]) > 0 and int(strat["shimmer"]) == 0,
		"heat shimmer is visible near blasts close up only"
	)
	check(
		int(close["haze_p"]) > 0 and int(strat["haze_p"]) == 0,
		"lingering battlefield haze particles appear close up only"
	)
	check(
		bool(close["vol_fog"]) and not bool(strat["vol_fog"]),
		"volumetric fog is active close up and off at strategic zoom"
	)
	check(
		bool(close["dof"]) and not bool(strat["dof"]),
		"DOF is active close up and off at strategic zoom"
	)
	check(
		int(strat["smoke_sources"]) <= Effects.MAX_EXPLOSION_SMOKE,
		"strategic smoke sources stay within VFX cap"
	)

	var marks := world.effects.marks()
	for i: int in 60:
		marks.step_physics(0.05)
	check(marks.resting_debris_count() >= 10, "bouncing debris settles and persists on the sand")

	for step_i: int in 140:
		var pos := origin + Vector3(float(step_i % 20) * 1.5, 0.0, float(Fx.div(step_i, 20)) * 1.5)
		world.effects.scorch(pos, 3.0)
		world.effects.record_vehicle_track(999, pos, 0.25)
		marks.spawn_debris_burst(pos, 1, 0.8)
	check(
		world.effects.wreckage().active_crater_count() == WreckageFx.SCORCH_POOL,
		"scorch craters accumulate up to pool cap"
	)
	check(marks.active_track_count() > 20, "vehicle track marks accumulate along movement")
	check(
		marks.total_mark_count(world.effects.wreckage()) <= BattlefieldMarks.MAX_TOTAL_MARKS,
		"total persistent marks stay capped at 256"
	)

	main.queue_free()
	await tree.process_frame
	WorldLook.clear_refs()
	ModelLibrary.clear_cache()


func test_lod_transitions_fade_and_use_lod0_close_up() -> void:
	ModelLibrary.clear_cache()
	for id: String in ["abrams", "t90m", "ifv"]:
		var built := ModelLibrary.build(Rules.get_def(id), "usa")
		var lod0_ok := false
		var lod1_ok := false
		var fade_ok := true
		for n: Node in built.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			var has_lod_range := mi.visibility_range_end > 0.0 or mi.visibility_range_begin > 0.0
			if (
				has_lod_range
				and mi.visibility_range_fade_mode != GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			):
				fade_ok = false
			if mi.visibility_range_begin <= 0.1 and mi.visibility_range_end > 30.0:
				lod0_ok = mi.visibility_range_end_margin > 0.0
			elif mi.visibility_range_begin > 20.0 and mi.visibility_range_end > 200.0:
				lod1_ok = mi.visibility_range_begin_margin > 0.0
		check(lod0_ok, "%s uses LOD0 close up with fade-out margin" % id)
		check(lod1_ok, "%s uses LOD1 at range with fade-in margin" % id)
		check(fade_ok, "%s enables VISIBILITY_RANGE_FADE_SELF instead of popping" % id)
		built.free()
	ModelLibrary.clear_cache()


func _run_scripted_fight(
	rts_cam: RtsCamera,
	world: WorldView,
	atmo: BattleAtmosphere,
	env: Environment,
	origin: Vector3,
	zoom_m: float
) -> Dictionary:
	world.effects.clear_all()
	atmo.clear_haze()
	rts_cam.focus(origin)
	rts_cam.set_zoom(zoom_m, true)
	world.effects.sync_presentation()
	atmo.sync_presentation()
	world.effects.fire_shot(
		origin + Vector3(-5.0, 0.0, 0.0),
		origin + Vector3(3.0, 0.0, 0.0),
		0.6,
		EntityDef.Warhead.ARMOR_PIERCING
	)
	world.effects.blast(origin, true, 0.0)
	world.effects.bomb(origin + Vector3(3.5, 0.0, -2.0))
	world.effects.sync_presentation()
	atmo.sync_presentation()
	return {
		"particles": world.effects.active_particle_count(),
		"debris": world.effects.marks().active_debris_count(),
		"haze_p": atmo.active_haze_particles(),
		"muzzle_lights": world.effects.active_muzzle_light_count(),
		"shimmer": world.effects.active_shimmer_count(),
		"smoke_sources": world.effects.active_explosion_smoke_count(),
		"vol_fog": env.volumetric_fog_enabled,
		"dof": rts_cam.camera.attributes != null,
	}
