## Tests for rock outcrop cover: direct-fire damage reduction (infantry 60%,
## vehicles 75%), directional Bresenham geometry, exclusions (air, artillery,
## strikes, splash, buildings, aircraft), AI cover nudge, view/UI cues, and
## lockstep determinism.
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"


func _flat_sim() -> Sim:
	var sim := SimHelpers.new_match(7, [false, false])
	for id: int in sim.entities.keys():
		var e: Entity = sim.entities[id]
		e.dead = true
	sim.entities.clear()
	sim.map.terrain.fill(MapData.Terrain.GROUND)
	sim.map.oil.fill(0)
	sim.map.oil_max.fill(0)
	sim.pathing.setup(sim.map)
	sim.fog.reveal_all(0, sim)
	sim.fog.reveal_all(1, sim)
	return sim


func _set_rock(sim: Sim, cell: Vector2i) -> void:
	sim.map.terrain[sim.map.index(cell)] = MapData.Terrain.ROCK
	sim.pathing.setup(sim.map)


func _clear_rock(sim: Sim, cell: Vector2i) -> void:
	sim.map.terrain[sim.map.index(cell)] = MapData.Terrain.GROUND
	sim.pathing.setup(sim.map)


func _issue_attack(sim: Sim, shooter: Entity, target: Entity) -> void:
	var cmd := Command.make(Command.Type.ATTACK, shooter.owner, [shooter.id])
	cmd.target_id = target.id
	SimHelpers.issue(sim, cmd)


func _step_until_first_hit(sim: Sim, target: Entity, max_ticks: int = 30) -> int:
	var before := target.hp
	for _i: int in max_ticks:
		sim.step()
		if target.hp < before:
			return before - target.hp
	return 0


func test_rock_cover_reduces_direct_fire_for_infantry_and_vehicles() -> void:
	var sim_open := _flat_sim()
	var shooter_open := sim_open.spawn_unit("sniper", 0, Vector2i(30, 30))
	var inf_open := sim_open.spawn_unit("rifleman", 1, Vector2i(35, 30))
	_issue_attack(sim_open, shooter_open, inf_open)
	var dmg_inf_open := _step_until_first_hit(sim_open, inf_open)

	var sim_cov := _flat_sim()
	_set_rock(sim_cov, Vector2i(34, 30))
	var shooter_cov := sim_cov.spawn_unit("sniper", 0, Vector2i(30, 30))
	var inf_cov := sim_cov.spawn_unit("rifleman", 1, Vector2i(35, 30))
	check(
		SimCover.has_rock_cover_from(sim_cov.map, Vector2i(30, 30), Vector2i(35, 30)),
		"orthogonal rock between shooter and target grants cover"
	)
	_issue_attack(sim_cov, shooter_cov, inf_cov)
	var dmg_inf_cov := _step_until_first_hit(sim_cov, inf_cov)
	check_eq(dmg_inf_open, 35, "sniper open-ground damage to rifleman")
	check_eq(dmg_inf_cov, 21, "sniper covered damage to infantry is 60% (35 -> 21)")

	var sim_diag := _flat_sim()
	_set_rock(sim_diag, Vector2i(34, 34))
	check(
		SimCover.has_rock_cover_from(sim_diag.map, Vector2i(31, 31), Vector2i(35, 35)),
		"diagonal rock adjacent to target on shot line grants cover"
	)

	var sim_v_open := _flat_sim()
	var tank_open := sim_v_open.spawn_unit("t90m", 0, Vector2i(30, 30))
	var mbt_open := sim_v_open.spawn_unit("abrams", 1, Vector2i(34, 30))
	_issue_attack(sim_v_open, tank_open, mbt_open)
	var dmg_veh_open := _step_until_first_hit(sim_v_open, mbt_open)

	var sim_v_cov := _flat_sim()
	_set_rock(sim_v_cov, Vector2i(33, 30))
	var tank_cov := sim_v_cov.spawn_unit("t90m", 0, Vector2i(30, 30))
	var mbt_cov := sim_v_cov.spawn_unit("abrams", 1, Vector2i(34, 30))
	_issue_attack(sim_v_cov, tank_cov, mbt_cov)
	var dmg_veh_cov := _step_until_first_hit(sim_v_cov, mbt_cov)
	check_eq(dmg_veh_open, 84, "T-90M open-ground AP damage to Abrams")
	check_eq(dmg_veh_cov, 63, "T-90M covered damage to vehicle is 75% (84 -> 63)")


func test_rock_cover_ignores_rock_behind_to_side_or_far_away() -> void:
	var sim := _flat_sim()
	var shooter := sim.spawn_unit("sniper", 0, Vector2i(30, 30))
	var target := sim.spawn_unit("rifleman", 1, Vector2i(35, 30))

	_set_rock(sim, Vector2i(36, 30))
	check(
		not SimCover.has_rock_cover_from(sim.map, shooter.center_cell(), target.center_cell()),
		"rock behind target gives no cover"
	)
	_issue_attack(sim, shooter, target)
	var dmg_behind := _step_until_first_hit(sim, target)
	check_eq(dmg_behind, 35, "full damage when rock is behind target")

	_clear_rock(sim, Vector2i(36, 30))
	_set_rock(sim, Vector2i(35, 31))
	check(
		not SimCover.has_rock_cover_from(sim.map, shooter.center_cell(), target.center_cell()),
		"rock to the side of target gives no cover"
	)
	target.hp = target.def.max_hp
	shooter.weapon_states[0].cooldown = 0
	var dmg_side := _step_until_first_hit(sim, target)
	check_eq(dmg_side, 35, "full damage when rock is to the side of target")

	_clear_rock(sim, Vector2i(35, 31))
	_set_rock(sim, Vector2i(36, 30))
	_set_rock(sim, Vector2i(32, 30))
	check(
		not SimCover.has_rock_cover_from(sim.map, shooter.center_cell(), target.center_cell()),
		"rock 3 cells in front of target (outside 2-cell cover radius) gives no cover"
	)


func test_rock_cover_excluded_for_air_artillery_strikes_splash_buildings_and_aircraft() -> void:
	var sim_air := _flat_sim()
	_set_rock(sim_air, Vector2i(34, 30))
	var reaper := sim_air.spawn_unit("reaper", 0, Vector2i(31, 30))
	var inf_air := sim_air.spawn_unit("rifleman", 1, Vector2i(35, 30))
	var w_air := reaper.def.weapons[0]
	check_eq(
		SimCover.damage_percent(sim_air, reaper, w_air, inf_air),
		100,
		"air-launched weapon ignores rock cover"
	)

	var sim_arty := _flat_sim()
	_set_rock(sim_arty, Vector2i(44, 30))
	var arty := sim_arty.spawn_unit("howitzer", 0, Vector2i(35, 30))
	var inf_arty := sim_arty.spawn_unit("rifleman", 1, Vector2i(45, 30))
	check_eq(
		SimCover.damage_percent(sim_arty, arty, arty.def.weapons[0], inf_arty),
		100,
		"artillery/indirect weapon ignores rock cover"
	)
	_issue_attack(sim_arty, arty, inf_arty)
	var arty_dmg := _step_until_first_hit(sim_arty, inf_arty, 40)
	check(arty_dmg >= 100, "artillery splash deals full uncovered damage (%d)" % arty_dmg)

	var sim_strike := _flat_sim()
	_set_rock(sim_strike, Vector2i(34, 30))
	sim_strike.spawn_building("construction_yard", 0, Vector2i(10, 10))
	sim_strike.spawn_building("power_plant", 0, Vector2i(14, 10))
	sim_strike.spawn_building("radar", 0, Vector2i(18, 10))
	SimEconomy.refresh_owned(sim_strike)
	sim_strike.players[0].power_cooldowns["tomahawk"] = 0
	var tank_cov := sim_strike.spawn_unit("abrams", 1, Vector2i(35, 30))
	var tank_open := sim_strike.spawn_unit("abrams", 1, Vector2i(35, 45))
	SimStrikes.launch(sim_strike, 0, "tomahawk", Vector2i(35, 30))
	sim_strike.players[0].power_cooldowns["tomahawk"] = 0
	SimStrikes.launch(sim_strike, 0, "tomahawk", Vector2i(35, 45))
	SimHelpers.run(sim_strike, 120)
	check(tank_cov.hp < tank_cov.def.max_hp, "strategic strike damaged tank behind rock")
	check_eq(
		tank_cov.hp,
		tank_open.hp,
		"strategic strike deals identical uncovered damage behind rock vs open"
	)

	var sim_bldg := _flat_sim()
	_set_rock(sim_bldg, Vector2i(34, 30))
	var tank := sim_bldg.spawn_unit("t90m", 0, Vector2i(31, 30))
	var pp := sim_bldg.spawn_building("power_plant", 1, Vector2i(35, 30))
	check_eq(
		SimCover.damage_percent(sim_bldg, tank, tank.def.weapons[0], pp),
		100,
		"buildings never receive rock cover"
	)

	var sim_heli := _flat_sim()
	_set_rock(sim_heli, Vector2i(34, 30))
	var aa := sim_heli.spawn_unit("aa_soldier", 0, Vector2i(31, 30))
	var heli := sim_heli.spawn_unit("attack_heli", 1, Vector2i(35, 30))
	check_eq(
		SimCover.damage_percent(sim_heli, aa, aa.def.weapons[0], heli),
		100,
		"aircraft never receive rock cover"
	)


func test_rock_cover_ai_nudge_view_edges_selection_tooltip_and_determinism() -> void:
	var sim_ai := _flat_sim()
	_set_rock(sim_ai, Vector2i(34, 30))
	var ai := AiController.new(0, AiPersonality.BOOM)
	sim_ai.players[0].is_ai = true
	sim_ai.ais[0] = ai
	sim_ai.spawn_building("construction_yard", 0, Vector2i(12, 80))
	sim_ai.spawn_building("construction_yard", 1, Vector2i(80, 12))
	SimEconomy.refresh_owned(sim_ai)
	sim_ai.tuning.ai_aggression = 0
	var inf := sim_ai.spawn_unit("rifleman", 0, Vector2i(32, 31))
	check(not SimCover.is_adjacent_to_rock(sim_ai.map, inf.center_cell()), "starts not in cover")
	SimHelpers.run(sim_ai, 60)
	check(
		SimCover.is_adjacent_to_rock(sim_ai.map, inf.center_cell()),
		"idle defending AI infantry nudged into adjacent rock cover cell (%s)" % inf.center_cell()
	)

	var ridge_a := Sim.new()
	ridge_a.setup(7, ["usa", "russia"], [true, true], MapData.MAP_RIDGE_LINE)
	var ridge_b := Sim.new()
	ridge_b.setup(7, ["usa", "russia"], [true, true], MapData.MAP_RIDGE_LINE)
	SimHelpers.run(ridge_a, 900)
	SimHelpers.run(ridge_b, 900)
	check_eq(
		ridge_a.state_hash(),
		ridge_b.state_hash(),
		"Ridge Line match with rock cover is strictly deterministic"
	)

	ModelLibrary.clear_cache()
	UiTheme.clear_cache()
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.call(
		"start", "usa", 0, 7, false, "auto", "desert", AiDifficulty.NORMAL, MapData.MAP_RIDGE_LINE
	)
	await tree.process_frame
	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	var sidebar: Sidebar = main.get_node("UI/Sidebar")
	var pi: PlayerInput = main.get_node("UI/PlayerInput")
	game.paused = true
	var edges: RockCoverView = world.terrain.get_node_or_null("RockCoverEdges")
	check(edges != null and edges.edge_count() > 0, "TerrainView builds RockCoverEdges mesh")

	var sim: Sim = game.sim
	sim.fog.reveal_all(0, sim)
	sim.fog.reveal_all(1, sim)
	var rock_cell := Vector2i(40, 44)
	var cover_cell := Vector2i(40, 45)
	var shooter_cell := Vector2i(40, 41)
	sim.map.terrain[sim.map.index(rock_cell)] = MapData.Terrain.ROCK
	sim.map.terrain[sim.map.index(cover_cell)] = MapData.Terrain.GROUND
	sim.map.terrain[sim.map.index(shooter_cell)] = MapData.Terrain.GROUND
	sim.pathing.setup(sim.map)
	var def_inf := sim.spawn_unit("rifleman", 0, cover_cell)
	var atk_inf := sim.spawn_unit("rifleman", 1, shooter_cell)
	check(
		RockCoverOverlay.cover_tooltip_line(sim, def_inf).contains("COVER"),
		"cover tooltip line mentions COVER when adjacent to rock"
	)
	_issue_attack(sim, atk_inf, def_inf)
	SimHelpers.run(sim, 8)
	check(
		SimCover.is_in_cover_vs_attackers(sim, def_inf),
		"defending infantry is actively in cover against attacker across rock"
	)
	var covered_ids := RockCoverOverlay.collect_covered_units(sim, 0)
	check(covered_ids.has(def_inf.id), "RockCoverOverlay reports active cover pip for defender")
	pi.select([def_inf.id])
	await tree.process_frame
	check(
		sidebar.info_text().contains("COVER"),
		"selection panel displays COVER line for selected covered unit"
	)
	main.queue_free()
	await tree.process_frame
