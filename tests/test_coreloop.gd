## Core loop and strategy: expansion tension, forward refineries, MCV expansion,
## AI personalities (rush/boom/tech/turtle), and early/mid/late tech progression.
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"


func _clear_units(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		if not e.is_building() and e.def.deploys_to == "":
			e.dead = true
	sim.step()


func _base(sim: Sim, player: int, ids: Array[String]) -> void:
	if SimHelpers.first_building(sim, player, "construction_yard") == null:
		SimHelpers.deploy_mcv(sim, player)
	var ai := AiController.new(player)
	for id: String in ids:
		var spot := ai.find_spot(sim, Rules.get_def(id))
		sim.spawn_building(id, player, spot)
		SimEconomy.refresh_owned(sim)


func test_map_oil_tiers_and_derrick_richness() -> void:
	for map_seed: int in [1, 7, 13]:
		var map := MapData.generate(map_seed)
		var base_oil_0 := map.oil_near(map.starts[0], 16)
		var base_oil_1 := map.oil_near(map.starts[1], 16)
		check_eq(base_oil_0, base_oil_1, "seed %d mirrored base oil matches" % map_seed)
		var exp0 := map.expansion_field_centers(0)
		var exp1 := map.expansion_field_centers(1)
		check_eq(exp0.size(), 2, "two expansion fields per side")
		var exp_oil_0 := map.oil_near(exp0[0], 5)
		var exp_oil_1 := map.oil_near(exp1[0], 5)
		check_eq(exp_oil_0, exp_oil_1, "seed %d mirrored expansion oil matches" % map_seed)
		var one_base_field := map.oil_near(map.base_field_centers(0)[0], 5)
		var center_oil := map.oil_near(map.center_field_cell(), 5)
		check(
			exp_oil_0 > one_base_field,
			(
				"seed %d expansion field (%d) is richer than a base field (%d)"
				% [map_seed, exp_oil_0, one_base_field]
			)
		)
		check(
			center_oil > exp_oil_0,
			(
				"seed %d center field (%d) is richer than an expansion field (%d)"
				% [map_seed, center_oil, exp_oil_0]
			)
		)
	check(SimDerricks.INCOME_AMOUNT >= 30, "oil derricks give strong strategic passive income")


func test_forward_refinery_requires_explored_oil_and_grants_defense_build_radius() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	_base(sim, 0, ["power_plant", "barracks", "refinery"])
	var exp_center := sim.map.expansion_field_centers(0)[0]
	var well := SimHarvest.nearest_well(sim, exp_center)
	check(well != Pathing.NO_CELL, "expansion field has an active well")
	check(not sim.fog.is_explored(0, well), "expansion well starts unexplored in shroud")
	var ref_def := Rules.get_def("refinery")
	var plant_def := Rules.get_def("power_plant")
	var turret_def := Rules.get_def("guard_turret")
	var fwd_spot := Pathing.NO_CELL
	for r: int in range(2, 6):
		for cell: Vector2i in Pathing.ring(well, r):
			var spot := cell - Vector2i(1, 1)
			if (
				sim.pathing.can_place(ref_def, spot, sim.buildings_of(0))
				and AiPlanner.has_lane(sim, ref_def, spot)
			):
				fwd_spot = spot
				break
		if fwd_spot != Pathing.NO_CELL:
			break
	check(fwd_spot != Pathing.NO_CELL, "found a walkable spot beside expansion well")
	check(
		not sim.pathing.can_place(ref_def, fwd_spot, sim.buildings_of(0), sim.fog, 0),
		"cannot place forward refinery into unexplored shroud"
	)
	sim.fog.reveal_area(0, well, 6, sim)
	check(
		sim.pathing.can_place(ref_def, fwd_spot, sim.buildings_of(0), sim.fog, 0),
		"forward refinery allowed once expansion oil field is explored"
	)
	check(
		not sim.pathing.can_place(plant_def, fwd_spot, sim.buildings_of(0), sim.fog, 0),
		"non-refinery buildings still cannot be placed far from base"
	)
	var tankers_before := AiPlanner.count_harvesters(sim, 0)
	sim.players[0].ready_structure = "refinery"
	var place_cmd := Command.make(Command.Type.PLACE, 0, [], fwd_spot)
	place_cmd.def_id = "refinery"
	SimHelpers.issue(sim, place_cmd)
	check_eq(sim.players[0].ready_structure, "", "forward refinery placed cleanly")
	check_eq(
		AiPlanner.count_harvesters(sim, 0),
		tankers_before + 1,
		"forward refinery delivered a free tanker at the expansion"
	)
	var def_spot := Pathing.NO_CELL
	for r: int in range(2, 6):
		for cell: Vector2i in Pathing.ring(fwd_spot + Vector2i(1, 1), r):
			if sim.pathing.can_place(turret_def, cell, sim.buildings_of(0), sim.fog, 0):
				def_spot = cell
				break
		if def_spot != Pathing.NO_CELL:
			break
	check(
		def_spot != Pathing.NO_CELL, "forward refinery grants build radius for expansion defenses"
	)


func test_ai_expands_on_purpose_and_defends_expansion_under_fog() -> void:
	var sim := Sim.new()
	sim.tuning.ai_personalities = [AiPersonality.BOOM, ""]
	sim.setup(7, ["usa", "russia"], [true, false])
	SimHelpers.deploy_mcv(sim, 1)
	var expanded_ref := false
	var defended_exp := false
	var base0 := sim.players[0].start_cell
	for i: int in 4800:
		sim.step()
		for b: Entity in sim.buildings_of(0):
			if b.def.id == "refinery" and Fx.dist_sq(b.center_cell(), base0) >= 196:
				expanded_ref = true
			if b.def.has_weapon() and Fx.dist_sq(b.center_cell(), base0) >= 196:
				defended_exp = true
		if expanded_ref and defended_exp:
			break
	check(expanded_ref, "Boom AI scouts fog and builds a forward expansion refinery")
	check(defended_exp, "AI fortifies its expansion with a static defense")

	var mcv_sim := Sim.new()
	mcv_sim.tuning.ai_personalities = [AiPersonality.BOOM, ""]
	mcv_sim.setup(7, ["usa", "russia"], [true, false])
	_clear_units(mcv_sim)
	_base(mcv_sim, 0, ["power_plant", "power_plant", "refinery", "war_factory"])
	var exp_well := SimHarvest.nearest_well(mcv_sim, mcv_sim.map.expansion_field_centers(0)[0])
	mcv_sim.fog.reveal_area(0, exp_well, 8, mcv_sim)
	mcv_sim.spawn_unit("mcv", 0, mcv_sim.players[0].start_cell + Vector2i(3, -3))
	var deployed_second := false
	for i: int in 900:
		mcv_sim.step()
		if int(mcv_sim.players[0].owned.get("construction_yard", 0)) >= 2:
			deployed_second = true
			break
	check(
		deployed_second, "AI drives its extra MCV to an explored expansion and deploys a 2nd yard"
	)

	var raider_spot := mcv_sim.pathing.nearest_walkable(exp_well + Vector2i(3, 0))
	var raider := mcv_sim.spawn_unit("ifv", 1, raider_spot)
	mcv_sim.fog.reveal_area(0, raider.center_cell(), 4, mcv_sim)
	var threat := mcv_sim.ais[0]._threat_near_base(mcv_sim, mcv_sim.players[0])
	check(threat != Pathing.NO_CELL, "AI detects enemy threat attacking its forward expansion")


func test_each_ai_personality_beats_passive_ai_and_is_distinct() -> void:
	var seen_styles := {}
	for s: int in range(1, 13):
		var a := AiPersonality.from_seed(s, 0)
		var b := AiPersonality.from_seed(s, 1)
		check(a != b, "seed %d picks distinct personalities for p0 and p1 (%s vs %s)" % [s, a, b])
		seen_styles[a] = true
		seen_styles[b] = true
	check_eq(seen_styles.size(), 4, "seed selection covers all 4 personalities")

	for style: String in AiPersonality.ALL:
		var sim := Sim.new()
		sim.tuning.ai_aggression = 9
		sim.tuning.ai_personalities = ["", style]
		sim.setup(5, ["usa", "russia"], [false, true])
		SimHelpers.deploy_mcv(sim, 0)
		check_eq(sim.players[1].ai_personality, style, "player state records %s" % style)
		check_eq(sim.ais[1].personality, style, "AI controller uses %s" % style)
		var max_ticks := 12 * 60 * Rules.TICKS_PER_SECOND
		while sim.winner < 0 and sim.tick < max_ticks:
			sim.step()
		check_eq(
			sim.winner,
			1,
			"%s AI defeated a passive opponent before 12:00 (tick %d)" % [style, sim.tick]
		)

	var tuned := Sim.new()
	tuned.tuning.ai_personality = AiPersonality.TECH
	tuned.setup(7, ["usa", "russia"], [false, true])
	check_eq(tuned.players[1].ai_personality, AiPersonality.TECH, "tuning selects enemy AI style")

	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	var menu: StartMenu = main.get_node("UI/StartMenu")
	if menu.has_method("selected_personality"):
		check_eq(menu.call("selected_personality"), AiPersonality.AUTO, "start menu defaults Auto")
		main.call("start", "usa", 5, 7, false, AiPersonality.TECH)
		var game: Game = main.get_node("Game")
		check_eq(game.sim.players[1].ai_personality, AiPersonality.TECH, "start menu sets enemy AI")
	main.queue_free()
	await tree.process_frame
	ModelLibrary.clear_cache()


func test_early_mid_late_progression_and_abrams_vs_t90m_balance() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_base(sim, 0, ["power_plant", "refinery", "barracks", "war_factory"])
	_base(sim, 1, ["power_plant", "refinery", "barracks", "war_factory"])
	var p0 := sim.players[0]
	var p1 := sim.players[1]
	check(p0.meets_requirements(Rules.get_def("scout_car")), "early war factory unlocks Scout Car")
	check(p0.meets_requirements(Rules.get_def("ifv")), "early war factory unlocks IFV")
	check(p0.meets_requirements(Rules.get_def("mcv")), "early war factory unlocks expansion MCV")
	check(
		not p0.meets_requirements(Rules.get_def("abrams")),
		"Abrams MBT is gated behind Radar so IFVs lead early game"
	)
	check(
		not p1.meets_requirements(Rules.get_def("t90m")),
		"T-90M MBT is gated behind Radar so IFVs lead early game"
	)
	_base(sim, 0, ["radar"])
	_base(sim, 1, ["radar"])
	check(p0.meets_requirements(Rules.get_def("abrams")), "Radar unlocks Abrams MBT in mid game")
	check(p1.meets_requirements(Rules.get_def("t90m")), "Radar unlocks T-90M MBT in mid game")
	check(
		not p1.meets_requirements(Rules.get_def("tos1")),
		"TOS-1A thermobaric launcher is gated behind Tier 3 Tech Center"
	)
	_base(sim, 1, ["tech_center"])
	check(p1.meets_requirements(Rules.get_def("tos1")), "Tech Center unlocks TOS-1A in late game")

	var speed_1 := _measure_vehicle_progress(1)
	var speed_2 := _measure_vehicle_progress(2)
	check(
		speed_2 > speed_1,
		"second War Factory speeds up vehicle production (%d > %d)" % [speed_2, speed_1]
	)

	var fight := SimHelpers.new_match(7, [false, false])
	_clear_units(fight)
	var mid := Vector2i(44, 44)
	var us_ids: Array[int] = []
	var ru_ids: Array[int] = []
	for i: int in 5:
		us_ids.append(fight.spawn_unit("abrams", 0, mid + Vector2i(-2, -2 + i)).id)
	for i: int in 4:
		ru_ids.append(fight.spawn_unit("t90m", 1, mid + Vector2i(2, -2 + i)).id)
	SimHelpers.issue(fight, Command.make(Command.Type.ATTACK_MOVE, 0, us_ids, mid))
	SimHelpers.issue(fight, Command.make(Command.Type.ATTACK_MOVE, 1, ru_ids, mid))
	SimHelpers.run(fight, 900)
	var us_left := 0
	var ru_left := 0
	for u: Entity in fight.units_of(0):
		if u.def.id == "abrams":
			us_left += 1
	for u: Entity in fight.units_of(1):
		if u.def.id == "t90m":
			ru_left += 1
	check(
		us_left + ru_left < 9 and us_left <= 3 and ru_left <= 2,
		"equal-cost 5 Abrams vs 4 T-90M is a close fight (%d US vs %d RU left)" % [us_left, ru_left]
	)


func test_personalities_and_expansion_stay_lockstep_deterministic() -> void:
	var a := Sim.new()
	var b := Sim.new()
	a.tuning.ai_personalities = [AiPersonality.BOOM, AiPersonality.TECH]
	b.tuning.ai_personalities = [AiPersonality.BOOM, AiPersonality.TECH]
	a.setup(7, ["usa", "russia"], [true, true])
	b.setup(7, ["usa", "russia"], [true, true])
	SimHelpers.run(a, 1800)
	SimHelpers.run(b, 1800)
	check_eq(a.state_hash(), b.state_hash(), "lockstep hash matches with personalities + expansion")


func _measure_vehicle_progress(factory_count: int) -> int:
	var sim := SimHelpers.new_match(7, [false, false])
	var ids: Array[String] = ["power_plant", "power_plant", "refinery"]
	for i: int in factory_count:
		ids.append("war_factory")
	_base(sim, 0, ids)
	var cmd := Command.make(Command.Type.QUEUE, 0)
	cmd.def_id = "ifv"
	SimHelpers.issue(sim, cmd)
	SimHelpers.run(sim, 40)
	return int(sim.players[0].progress.get(EntityDef.Category.VEHICLE, 0))
