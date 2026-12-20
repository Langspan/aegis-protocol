## Fog of war / shroud (sim, AI honesty, scouting, EW, view) and unit veterancy.
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"


func _clear_units(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		if not e.is_building() and e.def.deploys_to == "":
			e.dead = true
	sim.step()


func _find_open_center(sim: Sim, radius: int) -> Vector2i:
	for y: int in range(radius + 2, sim.map.height - radius - 2):
		for x: int in range(radius + 2, sim.map.width - radius - 2):
			var center := Vector2i(x, y)
			if _patch_open(sim, center, radius):
				return center
	return Vector2i(32, 32)


func _patch_open(sim: Sim, center: Vector2i, radius: int) -> bool:
	for dy: int in range(-radius, radius + 1):
		for dx: int in range(-radius, radius + 1):
			var c := center + Vector2i(dx, dy)
			if not sim.pathing.is_walkable(c) or sim.map.oil_at(c) > 0:
				return false
	return true


func test_fog_of_war_shroud_seen_ghosts_and_lockstep_hash() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	var start0 := sim.players[0].start_cell
	var start1 := sim.players[1].start_cell
	check_eq(sim.fog.state_at(0, start0), SimFog.VISIBLE, "start cell is visible")
	check_eq(sim.fog.state_at(0, start1), SimFog.UNSEEN, "enemy start begins in black shroud")
	check(
		Rules.get_def("scout_car").sight > Rules.get_def("abrams").sight,
		"scout car has greater sight than tank"
	)
	check(
		Rules.get_def("radar").sight > Rules.get_def("barracks").sight,
		"radar station sees farther than barracks"
	)
	var mid := _find_open_center(sim, 6)
	var enemy_b := sim.spawn_building("power_plant", 1, mid)
	var enemy_u := sim.spawn_unit("t90m", 1, mid + Vector2i(3, 0))
	sim.fog.refresh(sim)
	check(not sim.fog.is_entity_visible(0, enemy_b, sim), "unseen enemy building is hidden")
	check(not sim.fog.is_entity_visible(0, enemy_u, sim), "unseen enemy unit is hidden")
	check(not sim.fog.is_entity_known(0, enemy_b, sim), "unseen building not in known ghosts")
	var hash_before := sim.state_hash()
	var scout := sim.spawn_unit("scout_car", 0, mid + Vector2i(-4, 0))
	sim.fog.refresh(sim)
	var hash_after := sim.state_hash()
	check(hash_before != hash_after, "lockstep hash changes when visibility changes")
	check_eq(sim.fog.state_at(0, mid), SimFog.VISIBLE, "scout reveals enemy area to VISIBLE")
	check(sim.fog.is_entity_visible(0, enemy_b, sim), "scout sees enemy building")
	check(sim.fog.is_entity_visible(0, enemy_u, sim), "scout sees enemy tank")
	check(sim.fog.known_for(0).has(enemy_b.id), "enemy building recorded in last-known ghosts")
	scout.dead = true
	sim.step()
	sim.fog.refresh(sim)
	check_eq(sim.fog.state_at(0, mid), SimFog.SEEN, "explored cell falls back to SEEN grey fog")
	check(not sim.fog.is_entity_visible(0, enemy_u, sim), "enemy unit hidden in grey fog")
	check(not sim.fog.is_entity_visible(0, enemy_b, sim), "enemy building not live-visible in fog")
	check(sim.fog.is_entity_known(0, enemy_b, sim), "last-known enemy building persists in fog")
	enemy_b.dead = true
	sim.step()
	sim.fog.refresh(sim)
	check(sim.fog.known_for(0).has(enemy_b.id), "destroyed building ghost remains until re-scouted")
	var scout2 := sim.spawn_unit("scout_car", 0, mid + Vector2i(-4, 0))
	sim.fog.refresh(sim)
	check(
		not sim.fog.known_for(0).has(enemy_b.id), "re-scouting clears ghost of destroyed building"
	)
	scout2.dead = true
	var ew := sim.spawn_unit("ew_truck", 1, mid)
	var reaper := sim.spawn_unit("reaper", 0, mid + Vector2i(0, 4))
	SimHelpers.issue(sim, Command.make(Command.Type.DEPLOY, 1, [ew.id]))
	SimHelpers.run(sim, 6)
	check_eq(sim.fog.effective_sight(sim, 0, reaper), 0, "jammed drone loses sight downlink")


func test_ai_respects_fog_of_war_and_scouts_to_find_enemy() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	SimHelpers.deploy_mcv(sim, 0)
	var ai0 := AiController.new(0)
	for id: String in [
		"power_plant",
		"power_plant",
		"power_plant",
		"refinery",
		"barracks",
		"war_factory",
		"radar",
		"airfield",
		"helipad",
		"tech_center",
	]:
		sim.spawn_building(id, 0, ai0.find_spot(sim, Rules.get_def(id)))
		SimEconomy.refresh_owned(sim)
	SimHelpers.deploy_mcv(sim, 1)
	var ai1 := AiController.new(1)
	for id: String in ["power_plant", "refinery", "war_factory", "radar"]:
		sim.spawn_building(id, 1, ai1.find_spot(sim, Rules.get_def(id)))
		SimEconomy.refresh_owned(sim)
	sim.players[0].credits = 20000
	sim.players[0].power_cooldowns["tomahawk"] = 0
	var hidden_tank := sim.spawn_unit("t90m", 1, Vector2i(32, 32))
	var hidden_heli := sim.spawn_unit("attack_heli", 1, Vector2i(34, 32))
	var delta := sim.spawn_unit("delta", 0, sim.players[0].start_cell + Vector2i(4, -2))
	var jet := sim.spawn_unit("f35", 0, sim.players[0].start_cell)
	SimAir.park(sim, jet)
	jet.ammo = jet.def.max_ammo
	jet.air_state = Entity.AirState.DOCKED
	sim.fog.refresh(sim)
	var blind_cmds := ai0.think(sim)
	check(not ai0._enemy_has_armor(sim), "AI does not detect hidden enemy tank")
	check(not ai0._enemy_has_air(sim), "AI does not detect hidden enemy aircraft")
	check(ai0._strike_target(sim) == null, "AI cannot pick hidden enemy building as strike target")
	var blind_strike := false
	var blind_jet := false
	var blind_delta := false
	for cmd: Command in blind_cmds:
		if cmd.type == Command.Type.STRIKE:
			blind_strike = true
		if cmd.type == Command.Type.ATTACK and cmd.unit_ids.has(jet.id):
			blind_jet = true
		if cmd.type == Command.Type.ATTACK and cmd.unit_ids.has(delta.id):
			blind_delta = true
	check(not blind_strike, "AI will not fire Tomahawk into unexplored shroud")
	check(not blind_jet, "AI will not launch F-35 at unseen enemy base")
	check(not blind_delta, "AI will not send Delta at unseen enemy base")
	check(hidden_tank != null and hidden_heli != null, "hidden enemies exist")
	sim.fog.reveal_area(0, Vector2i(32, 32), 5, sim)
	sim.fog.reveal_area(0, sim.players[1].start_cell, 10, sim)
	check(ai0._enemy_has_armor(sim), "AI detects enemy tank once scouted")
	check(ai0._enemy_has_air(sim), "AI detects enemy aircraft once scouted")
	check(ai0._strike_target(sim) != null, "AI picks enemy building once scouted")
	var live_match := SimHelpers.new_match(5, [true, true])
	live_match.tuning.ai_aggression = 6
	var discovered := false
	for step_i: int in 4500:
		live_match.step()
		if not live_match.fog.known_for(0).is_empty() or not live_match.fog.known_for(1).is_empty():
			discovered = true
			break
	check(discovered, "blind AIs scout and discover enemy buildings in a live match")


func test_fog_view_minimap_and_debug_toggle() -> void:
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.start("usa", 5, 7, false)
	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	var debug_menu: DebugMenu = main.get_node("UI/DebugMenu")
	game.paused = true
	check(game.fog_enabled, "fog of war starts enabled in normal skirmish")
	var enemy_tank := game.sim.spawn_unit("t90m", 1, Vector2i(32, 32))
	var enemy_bldg := game.sim.spawn_building("power_plant", 1, Vector2i(30, 30))
	game.sim.fog.refresh(game.sim)
	await tree.process_frame
	var tank_view := world.view_of(enemy_tank.id)
	var bldg_view := world.view_of(enemy_bldg.id)
	check(tank_view != null and not tank_view.visible, "enemy tank in shroud is hidden in 3D view")
	check(bldg_view != null and not bldg_view.visible, "enemy building in shroud is hidden")
	check_eq(
		world.entity_at(WorldSpace.to_world(enemy_tank.pos)),
		-1,
		"cannot pick hidden enemy unit in shroud"
	)
	game.sim.fog.reveal_area(0, Vector2i(30, 30), 4, game.sim)
	await tree.process_frame
	check(bldg_view.visible, "enemy building becomes visible once revealed")
	game.sim.fog.refresh(game.sim)
	await tree.process_frame
	check(not bldg_view.visible, "live enemy building hides again in grey fog")
	check(
		world.ghost_view_of(enemy_bldg.id) != null, "last-known ghost building renders in grey fog"
	)
	debug_menu.set_fog_enabled(false)
	await tree.process_frame
	check(tank_view.visible, "toggling fog off via F1 debug menu reveals enemy tank")
	check(world.ghost_view_of(enemy_bldg.id) == null, "ghost views clear when fog is toggled off")
	main.start("usa", 5, 7, true)
	game.paused = true
	check(not game.fog_enabled, "spectate mode disables fog by default")
	debug_menu.set_fog_enabled(true)
	check(game.fog_enabled, "debug menu can toggle fog back on in spectate mode")
	main.queue_free()
	await tree.process_frame
	ModelLibrary.clear_cache()


func test_veterancy_xp_ranks_bonuses_elite_heal_and_ui() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	var mid := _find_open_center(sim, 6)
	var vet := sim.spawn_unit("abrams", 0, mid)
	var rookie := sim.spawn_unit("abrams", 0, mid + Vector2i(0, 3))
	check_eq(vet.xp, 0, "new unit starts with 0 XP")
	check_eq(vet.vet_rank, 0, "new unit starts at rank 0")
	var promos: Array[int] = []
	for k: int in 5:
		var victim := sim.spawn_unit("t90m", 1, mid + Vector2i(3, 0))
		victim.hp = 1
		sim.damage(victim, 10, vet)
		for ev: Dictionary in sim.events:
			if ev["type"] == "promoted" and int(ev["id"]) == vet.id:
				promos.append(int(ev["rank"]))
		sim.events.clear()
		sim.step()
	check_eq(vet.xp, 5 * Rules.get_def("t90m").cost, "XP equals total cost of killed enemies")
	check_eq(vet.vet_rank, 3, "5 T-90M kills promote Abrams to Elite (rank 3)")
	check(promos.has(1) and promos.has(2) and promos.has(3), "promoted through ranks 1, 2 and 3")
	var w: WeaponDef = vet.def.weapons[0]
	var dummy := sim.spawn_unit("t90m", 1, mid + Vector2i(4, 0))
	var dmg_rookie := SimVeterancy.scale_damage(
		RulesWeapons.damage_for_weapon(w, dummy.def), rookie, dummy
	)
	var dmg_elite := SimVeterancy.scale_damage(
		RulesWeapons.damage_for_weapon(w, dummy.def), vet, dummy
	)
	check(dmg_elite > dmg_rookie, "Elite deals more damage (%d > %d)" % [dmg_elite, dmg_rookie])
	check(
		SimVeterancy.effective_armor(vet) > SimVeterancy.effective_armor(rookie),
		"Elite has higher armor rating"
	)
	var taken_rookie := SimVeterancy.scale_damage(100, dummy, rookie)
	var taken_elite := SimVeterancy.scale_damage(100, dummy, vet)
	check(
		taken_elite < taken_rookie,
		"Elite takes less damage (%d < %d)" % [taken_elite, taken_rookie]
	)
	check(
		SimVeterancy.effective_reload(vet, w.reload_ticks) < w.reload_ticks,
		"Elite fires faster (shorter reload)"
	)
	dummy.dead = true
	sim.step()
	vet.hp = Fx.div(vet.def.max_hp, 2)
	rookie.hp = Fx.div(rookie.def.max_hp, 2)
	var vet_hp_before := vet.hp
	var rookie_hp_before := rookie.hp
	SimHelpers.run(sim, 95)
	check(vet.hp > vet_hp_before, "Elite slowly self-heals (%d -> %d)" % [vet_hp_before, vet.hp])
	check_eq(rookie.hp, rookie_hp_before, "Rookie does not self-heal")
	var stats := Sidebar.format_unit_stats(vet, "usa")
	check(stats.contains("^^^") and stats.contains("Elite"), "stats panel shows chevrons and Elite")
	check(stats.contains("(+12"), "stats panel shows veterancy armor bonus")
	var hash_elite := sim.state_hash()
	vet.xp += 50
	check(sim.state_hash() != hash_elite, "lockstep hash includes unit XP")
