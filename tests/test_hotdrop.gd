## Tests for the grounded modern-military presentation pass: zoom_t curves & UI fade,
## rotor-wash ~9.5 s linger + ~10 s fade timing, deterministic transport hot-drop sim & hash,
## temperate biome with conifers, tactical overlays, and dual-scale particle budgets.
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"


func test_zoom_t_mapping_and_ui_fade_thresholds() -> void:
	Presentation.reset()
	check(is_equal_approx(Presentation.compute_zoom_t(4.0), 0.0), "zoom_t at 4 m is 0.0")
	check(is_equal_approx(Presentation.compute_zoom_t(2.0), 0.0), "zoom_t clamps to 0.0 below 4 m")
	check(is_equal_approx(Presentation.compute_zoom_t(22.0), 0.5), "zoom_t at 22 m is 0.5")
	check(is_equal_approx(Presentation.compute_zoom_t(40.0), 1.0), "zoom_t at 40 m is 1.0")
	check(is_equal_approx(Presentation.compute_zoom_t(80.0), 1.0), "zoom_t stays 1.0 past 40 m")

	Presentation.update_from_zoom(4.0)
	check(is_equal_approx(Presentation.zoom_t(), 0.0), "live zoom_t() == 0.0 at 4 m")
	check(is_equal_approx(Presentation.tactical_ui_alpha(), 0.0), "nameplates hidden at 4 m")
	check(
		is_equal_approx(
			Presentation.fade(Presentation.ORDER_LINE_FADE_START, Presentation.ORDER_LINE_FADE_END),
			0.0
		),
		"order lines faded at 4 m"
	)
	check(
		is_equal_approx(
			Presentation.fade(
				Presentation.SECTOR_BORDER_FADE_START, Presentation.SECTOR_BORDER_FADE_END
			),
			0.0
		),
		"sector borders faded at 4 m"
	)
	check(
		is_equal_approx(
			Presentation.fade(
				Presentation.RANGE_CIRCLE_FADE_START, Presentation.RANGE_CIRCLE_FADE_END
			),
			0.0
		),
		"range circles faded at 4 m"
	)
	check(is_equal_approx(Presentation.micro_vfx_weight(), 1.0), "micro-VFX full at 4 m")
	check(
		is_equal_approx(Presentation.tracer_width_scale(), Presentation.TRACER_WIDTH_CLOSE),
		"tracer width realistic at 4 m"
	)

	Presentation.update_from_zoom(40.0)
	check(is_equal_approx(Presentation.zoom_t(), 1.0), "live zoom_t() == 1.0 at 40 m")
	check(is_equal_approx(Presentation.tactical_ui_alpha(), 1.0), "nameplates full at 40 m")
	check(
		is_equal_approx(
			Presentation.fade(Presentation.ORDER_LINE_FADE_START, Presentation.ORDER_LINE_FADE_END),
			1.0
		),
		"order lines full at 40 m"
	)
	check(
		is_equal_approx(
			Presentation.fade(
				Presentation.SECTOR_BORDER_FADE_START, Presentation.SECTOR_BORDER_FADE_END
			),
			1.0
		),
		"sector borders full at 40 m"
	)
	check(
		is_equal_approx(
			Presentation.fade(
				Presentation.RANGE_CIRCLE_FADE_START, Presentation.RANGE_CIRCLE_FADE_END
			),
			1.0
		),
		"range circles full at 40 m"
	)
	check(is_equal_approx(Presentation.micro_vfx_weight(), 0.0), "micro-VFX culled at 40 m")
	check(
		Presentation.tracer_width_scale() > Presentation.TRACER_WIDTH_CLOSE * 1.4,
		"tracer width widens at 40 m strategic zoom"
	)

	var prev_ui := 0.0
	for z: int in range(4, 41, 2):
		var a := Presentation.tactical_ui_alpha(Presentation.compute_zoom_t(float(z)))
		check(a >= prev_ui - 0.0001, "tactical UI fade is monotonic from 4 m to 40 m")
		prev_ui = a
	Presentation.reset()


func test_rotor_wash_linger_and_fade_timing() -> void:
	Presentation.reset()
	var assets := VfxAssets.new()
	var wash := RotorWashFx.new()
	tree.root.add_child(wash)
	wash.setup(assets)

	Presentation.update_from_zoom(4.0)
	wash.pulse(7, Vector3(20.0, 0.0, 20.0), 1.0)
	var st_active := wash.state_of(7)
	check(bool(st_active["active"]), "rotor wash becomes active when pulsed at low hover")
	check_eq(str(st_active["phase"]), "active", "initial wash phase is active")
	var close_particles := int(st_active["particles"])

	Presentation.update_from_zoom(40.0)
	wash.sync_presentation()
	var strat_particles := int(wash.state_of(7)["particles"])
	check(
		close_particles > strat_particles * 2,
		(
			"rotor wash particle budget scales down at 40 m (%d close vs %d strategic)"
			% [close_particles, strat_particles]
		)
	)
	Presentation.update_from_zoom(4.0)

	# WHY: simulate liftoff (stop pulsing) and verify ~9.5 s dense linger then ~10 s fade.
	wash.step_wash(0.5)
	wash.step_wash(5.0)
	var st_linger_mid := wash.state_of(7)
	check_eq(
		str(st_linger_mid["phase"]), "linger", "wash stays in dense linger ~5.5 s after liftoff"
	)
	check(float(st_linger_mid["opacity"]) >= 0.85, "lingering dust stays dense (>0.85 opacity)")

	wash.step_wash(3.5)
	var st_linger_late := wash.state_of(7)
	check_eq(str(st_linger_late["phase"]), "linger", "wash still lingering at ~9.0 s")

	wash.step_wash(5.5)
	var st_fade := wash.state_of(7)
	check_eq(str(st_fade["phase"]), "fade", "wash enters fade phase after ~9.5 s linger")
	var fade_op := float(st_fade["opacity"])
	check(
		fade_op > 0.15 and fade_op < 0.75,
		"wash fades smoothly across the ~10 s fade window (got %.2f)" % fade_op
	)

	wash.step_wash(6.5)
	var st_done := wash.state_of(7)
	check(not bool(st_done["active"]), "wash deactivates cleanly after ~19.5 s total")
	check_eq(str(st_done["phase"]), "idle", "finished wash resets to idle")

	wash.queue_free()
	await tree.process_frame
	Presentation.reset()


func test_transport_hotdrop_sim_and_lockstep_hash() -> void:
	var h1 := _run_hotdrop_sim_scenario(13)
	var h2 := _run_hotdrop_sim_scenario(13)
	check_eq(int(h1["hash"]), int(h2["hash"]), "hot-drop mission is lockstep deterministic")
	check(bool(h1["saw_hover"]), "transport heli entered HOVER_DROP at LZ")
	check(bool(h1["unloaded_at_lz"]), "infantry squad deployed at LZ during hover")
	check(bool(h1["saw_liftoff"]), "transport heli lifted off and returned toward home")
	check(bool(h1["returned_home"]), "transport heli completed return flight to home base")
	check(bool(h1["saw_flares"]), "helicopter popped countermeasure flares under fire")
	check(bool(h1["saw_smoke"]), "damaged tank popped defensive smoke screen")


func test_temperate_biome_conifers_and_particle_budget() -> void:
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.call("start", "usa", 0, 7, true, "auto", "temperate")
	await tree.process_frame

	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	var cam: RtsCamera = main.get_node("RtsCamera")
	var env: Environment = (main.get_node("WorldEnvironment") as WorldEnvironment).environment
	check_eq(game.biome, "temperate", "match started in temperate biome")
	check_eq(WorldLook.current_biome(), "temperate", "WorldLook switched to temperate lighting")
	check_eq(env.tonemap_mode, Environment.TONE_MAPPER_ACES, "ACES filmic tonemapper active")
	check(env.glow_enabled and env.glow_bloom > 0.10, "HDR bloom tuned for emissive combat VFX")
	var conifer_count := int(world.terrain.props.counts.get("conifers", 0))
	check(conifer_count >= 20, "temperate biome scatters conifer groves (got %d)" % conifer_count)

	cam.set_yaw_deg(18.0, true)
	check(is_equal_approx(cam.yaw_deg, 18.0), "RTS camera supports smooth subtle yaw")
	cam.set_yaw_deg(0.0, true)

	var origin := WorldSpace.cell_center(Vector2i(40, 40))
	cam.focus(origin)
	cam.set_zoom(40.0, true)
	world.tactical_overlay.sync_presentation()
	check(
		world.tactical_overlay.get_node("SectorBorders").visible,
		"sector borders visible at 40 m strategic zoom"
	)
	cam.set_zoom(4.0, true)
	world.tactical_overlay.sync_presentation()
	check(
		not world.tactical_overlay.get_node("SectorBorders").visible,
		"sector borders fade out completely at 4 m close spectator"
	)

	world.effects.clear_all()
	cam.set_zoom(4.0, true)
	world.effects.sync_presentation()
	world.effects.rotor_wash.pulse(1, origin, 1.0)
	world.effects.combat_vfx.spawn_flares(origin + Vector3(0.0, 2.5, 0.0), Vector3.RIGHT)
	world.effects.combat_vfx.spawn_smoke_screen(origin + Vector3(3.0, 0.0, 0.0), 1.0)
	var close_p := world.effects.active_particle_count()
	cam.set_zoom(40.0, true)
	world.effects.sync_presentation()
	var strat_p := world.effects.active_particle_count()
	check(
		close_p > strat_p and strat_p < 420,
		(
			"combined hot-drop particle budget scales cleanly (%d close -> %d strategic)"
			% [close_p, strat_p]
		)
	)

	var sq := game.sim.spawn_unit("rifleman", 0, Vector2i(36, 36))
	var hawk := game.sim.spawn_unit("transport_heli", 0, Vector2i(35, 35))
	check_eq(StatusOverlay.short_name_for(game.sim, hawk), "UH-60", "US transport nameplate label")
	check_eq(StatusOverlay.short_name_for(game.sim, sq), "RIFLE SQD", "US rifle nameplate label")

	main.queue_free()
	await tree.process_frame
	WorldLook.clear_refs()
	ModelLibrary.clear_cache()
	Presentation.reset()


func _run_hotdrop_sim_scenario(seed_val: int) -> Dictionary:
	var sim := SimHelpers.new_match(seed_val, [false, false])
	for p: PlayerState in sim.players:
		sim.spawn_building("construction_yard", p.id, p.start_cell)
	for e: Entity in sim.entities.values():
		if not e.is_building():
			e.dead = true
	sim.step()
	var home := sim.pathing.nearest_walkable(Vector2i(22, 48))
	var lz := sim.pathing.nearest_walkable(Vector2i(34, 48))
	sim.spawn_building("helipad", 0, home)
	var heli := sim.spawn_unit("transport_heli", 0, home)
	var sq := sim.spawn_unit("rifleman", 0, sim.pathing.nearest_walkable(home + Vector2i(1, 0)))
	var enemy_tank := sim.spawn_unit("t90m", 1, sim.pathing.nearest_walkable(lz + Vector2i(4, 0)))

	var board_cmd := Command.make(Command.Type.BOARD, 0, [sq.id])
	board_cmd.target_id = heli.id
	SimHelpers.issue(sim, board_cmd)
	SimHelpers.run(sim, 60)

	SimHelpers.issue(sim, Command.make(Command.Type.HOT_DROP, 0, [heli.id], lz))
	var saw_hover := false
	var saw_liftoff := false
	var saw_flares := false
	var saw_smoke := false
	var unloaded_at_lz := false
	for step_i: int in 260:
		sim.step()
		if step_i == 40 and not heli.dead:
			sim.damage(heli, 20, enemy_tank)
		if step_i == 50 and not enemy_tank.dead:
			sim.damage(enemy_tank, Fx.div(enemy_tank.def.max_hp, 2), sq)
		for ev: Dictionary in sim.events:
			var t := str(ev.get("type", ""))
			if t == "hotdrop_hover":
				saw_hover = true
			elif t == "hotdrop_liftoff":
				saw_liftoff = true
			elif t == "flares":
				saw_flares = true
			elif t == "smoke_screen":
				saw_smoke = true
			elif t == "hotdrop_deploy":
				unloaded_at_lz = (
					sim.get_entity(sq.id) != null
					and Fx.dist(sq.pos, Fx.cell_center(lz)) <= 3 * Fx.ONE
				)
	var returned_home := SimTransport.drop_phase(sim, heli.id) == SimTransport.Phase.NONE
	return {
		"hash": sim.state_hash(),
		"saw_hover": saw_hover,
		"unloaded_at_lz": unloaded_at_lz,
		"saw_liftoff": saw_liftoff,
		"returned_home": returned_home,
		"saw_flares": saw_flares,
		"saw_smoke": saw_smoke,
	}
