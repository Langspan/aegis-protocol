## Phase A event-timing regression tests:
## bridge scenario determinism, strike vs destruction sync + scorched ruins + rebuild,
## and infantry transport unload exit transition + phase/stride matching.
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"
const BridgeScenario := preload("res://tools/bridge_scenario.gd")


func test_bridge_scenario_is_deterministic_across_runs() -> void:
	var run_a: Dictionary = BridgeScenario.ScenarioRunner.run_headless()
	var run_b: Dictionary = BridgeScenario.ScenarioRunner.run_headless()
	check_eq(
		run_a["final_hash"],
		run_b["final_hash"],
		"Crossroads bridge scenario must produce identical lockstep hash across runs"
	)
	check_eq(
		run_a["hashes"],
		run_b["hashes"],
		"Every checkpoint hash in bridge scenario must match bit-for-bit"
	)
	check(int(run_a["shots"]) > 0, "Bridge scenario should produce real combat shots")
	check(int(run_a["unloaded"]) > 0, "Bridge scenario should execute transport hot-drop unload")


func test_strike_destruction_sync_ruins_near_miss_and_rebuild() -> void:
	ModelLibrary.clear_cache()
	UiTheme.clear_cache()
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.call(
		"start",
		"usa",
		0,
		4301,
		false,
		"auto",
		"temperate",
		AiDifficulty.NORMAL,
		MapData.MAP_CROSSROADS
	)
	await tree.process_frame
	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	var pi: PlayerInput = main.get_node("UI/PlayerInput")
	game.paused = true
	var sim: Sim = game.sim
	_clear_sim(sim)

	var tgt := Vector2i(58, 56)
	sim.spawn_building("construction_yard", 1, Vector2i(78, 14))
	sim.spawn_building("strategic_ru", 1, Vector2i(78, 18))
	var cy := sim.spawn_building("construction_yard", 0, tgt + Vector2i(-6, 0))
	var wf := sim.spawn_building("war_factory", 0, tgt)
	var far_pp := sim.spawn_building("power_plant", 0, tgt + Vector2i(10, 0))
	var wf_cell := wf.cell
	var wf_id := wf.id
	var far_hp_before := far_pp.hp
	SimEconomy.refresh_owned(sim)
	sim.fog.refresh(sim)
	pi.select([wf_id])
	await tree.process_frame

	sim.players[1].power_cooldowns["iskander"] = 0
	var strike_cmd := Command.make(Command.Type.STRIKE, 1, [], tgt)
	strike_cmd.def_id = "iskander"
	sim.issue(strike_cmd)

	var last_m_y := 99.0
	var impacted := false
	for _t: int in 65:
		game.step_once()
		for ev: Dictionary in sim.events:
			if str(ev.get("type", "")) == "strike_impact":
				impacted = true
		if impacted:
			check_eq(
				world.strike_fx.active_missile_count(),
				0,
				"Missile mesh removed immediately on detonation tick"
			)
			check_eq(
				world.strike_fx.active_reticle_count(),
				0,
				"Warning reticle removed immediately on detonation tick"
			)
			check(
				world.view_of(wf_id) == null,
				"Destroyed building view removed on the exact detonation tick"
			)
			break
		game.alpha = 0.98
		world.strike_fx.update_from(sim, game.alpha, 0.03)
		if not sim.strikes.is_empty():
			var sid := int(sim.strikes[0]["id"])
			var mp := world.strike_fx.missile_world_pos(sid)
			if mp != Vector3.INF:
				last_m_y = mp.y
	check(impacted, "Iskander-M strike should detonate within flight window")
	check(
		last_m_y < 1.2,
		"Missile should descend to ground contact before detonation (last y=%.2f)" % last_m_y
	)
	check(wf.dead, "War Factory inside Iskander blast must be destroyed in Sim")
	check_eq(far_pp.hp, far_hp_before, "Near-miss Power Plant outside splash takes zero damage")
	check_eq(
		int(sim.players[0].owned.get("war_factory", 0)),
		0,
		"SimEconomy owned count agrees with building destruction"
	)
	var wr := world.effects.wreckage()
	check(wr.building_ruin_count() >= 1, "Destroyed building leaves persistent scorched foundation")

	var ruins_before := wr.building_ruin_count()
	var cy_hp_before := cy.hp
	sim.damage(cy, 400)
	check(
		not cy.dead and cy.hp == cy_hp_before - 400, "Nonlethal hit keeps Construction Yard alive"
	)
	check_eq(wr.building_ruin_count(), ruins_before, "Nonlethal hit leaves no building ruin")

	wr.step_fx(22.0)
	check(wr.building_ruin_count() >= 1, "Scorched foundation persists for returning players")
	sim.players[0].ready_structure = "power_plant"
	var place_cmd := Command.make(Command.Type.PLACE, 0, [], wf_cell)
	place_cmd.def_id = "power_plant"
	sim.issue(place_cmd)
	game.step_once()
	check(
		sim.pathing.building_at.has(wf_cell),
		"Player can legally rebuild on destroyed building footprint"
	)
	check_eq(
		wr.building_ruin_count(),
		0,
		"Rebuilding on the destroyed footprint clears overlapping scorched ruins"
	)

	main.queue_free()
	await tree.process_frame
	UiTheme.clear_cache()
	ModelLibrary.clear_cache()


func test_infantry_unload_exit_transition_phase_stride_and_volley() -> void:
	ModelLibrary.clear_cache()
	UiTheme.clear_cache()
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.call(
		"start",
		"usa",
		0,
		4302,
		false,
		"auto",
		"temperate",
		AiDifficulty.NORMAL,
		MapData.MAP_CROSSROADS
	)
	await tree.process_frame
	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	game.paused = true
	var sim: Sim = game.sim
	_clear_sim(sim)

	var lz := Vector2i(40, 46)
	var heli := sim.spawn_unit("transport_heli", 0, lz + Vector2i(-4, 1))
	var sq := sim.spawn_unit("rifleman", 0, lz + Vector2i(-4, 1))
	heli.passengers.append(sq)
	sim.entities.erase(sq.id)
	SimEconomy.refresh_owned(sim)
	sim.fog.refresh(sim)
	sim.issue(Command.make(Command.Type.HOT_DROP, 0, [heli.id], lz))
	await tree.process_frame

	var unloaded_tick := -1
	for _t: int in 60:
		game.step_once()
		for ev: Dictionary in sim.events:
			if str(ev.get("type", "")) == "unloaded" and int(ev.get("id", -1)) == sq.id:
				unloaded_tick = sim.tick
		if unloaded_tick >= 0:
			break
	check(unloaded_tick >= 0, "Transport helicopter hot-drop should unload passenger squad")
	check(sim.get_entity(sq.id) != null, "Unloaded squad is controllable on exact unload tick")
	var sq_v := world.view_of(sq.id)
	check(sq_v != null and sq_v.squad_animator() != null, "Unloaded squad gets EntityView tick 0")
	if sq_v != null and sq_v.squad_animator() != null:
		var anim := sq_v.squad_animator()
		check(anim.is_deploying(), "Unloaded squad begins exit-to-formation deployment transition")
		check(
			anim.visible_soldier_count() >= 1 and anim.visible_soldier_count() < 6,
			"Staggered exit shows lead soldier immediately without popping all 6 in 1 frame"
		)
		for _f: int in 25:
			sq_v.update_from(sq, 0.5, 0.04, sim)
		check(not anim.is_deploying(), "Exit-to-formation finishes inside the deployment window")
		check_eq(anim.visible_soldier_count(), 6, "All 6 soldiers visible once deployed")

		sq.prev_pos = sq.pos - Vector2i(28, 0)
		sq.suppression = Entity.SUPPRESSION_MAX
		sq_v.update_from(sq, 0.5, 0.05, sim)
		check(
			anim.stride_speed_ratio() < 0.65,
			"Slowed/suppressed movement scales stride down (got %.2f)" % anim.stride_speed_ratio()
		)

		sq.suppression = 0
		sq.prev_pos = sq.pos
		sq_v.update_from(sq, 0.0, 0.06, sim)
		Presentation.update_from_zoom(40.0)
		sq_v.update_from(sq, 0.0, 0.06, sim)
		Presentation.update_from_zoom(10.0)
		sq.prev_pos = sq.pos - Vector2i(55, 0)
		sq_v.update_from(sq, 0.0, 0.06, sim)
		var distinct_phases := true
		for i: int in 6:
			var p_i := float(anim.soldier_variation(i).get("anim_phase", 0.0))
			for j: int in range(i + 1, 6):
				var p_j := float(anim.soldier_variation(j).get("anim_phase", 0.0))
				if absf(p_i - p_j) < 0.01:
					distinct_phases = false
		check(
			distinct_phases, "Per-soldier run phases stay un-synchronized across stop/zoom/restart"
		)

		sq.prev_pos = sq.pos
		anim.on_shot()
		sq_v.update_from(sq, 0.0, 0.02, sim)
		var shooting_n := 0
		for i: int in 6:
			if float(anim.soldier_variation(i).get("shoot_timer", 0.0)) > 0.0:
				shooting_n += 1
		check(
			shooting_n >= 2 and shooting_n < 6,
			(
				"Volley blends independent shooters/aimers instead of snapping all 6 (got %d)"
				% shooting_n
			)
		)

	main.queue_free()
	await tree.process_frame
	UiTheme.clear_cache()
	ModelLibrary.clear_cache()


func _clear_sim(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		e.dead = true
	sim.step()
	for p: PlayerState in sim.players:
		p.defeated = false
	sim.winner = -1
