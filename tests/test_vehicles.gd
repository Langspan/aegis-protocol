## Vehicles: IFV, M-SHORAD, artillery (HIMARS, Msta-S, TOS-1A) and minimum range.
extends TestCase


func _clear_units(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		if not e.is_building():
			e.dead = true
	sim.step()
	sim.winner = -1
	for p: PlayerState in sim.players:
		p.defeated = false


func _base(sim: Sim, player: int, ids: Array[String]) -> void:
	SimHelpers.deploy_mcv(sim, player)
	var ai := AiController.new(player)
	for id: String in ids:
		sim.spawn_building(id, player, ai.find_spot(sim, Rules.get_def(id)))
		SimEconomy.refresh_owned(sim)


func test_ifv_beats_infantry_and_loses_to_tank() -> void:
	var ifv_def := Rules.get_def("ifv")
	var abrams_def := Rules.get_def("abrams")
	var t90_def := Rules.get_def("t90m")
	check_eq(ifv_def.name_for("usa"), "M2 Bradley", "US IFV name")
	check_eq(ifv_def.name_for("russia"), "BMP-3", "Russian IFV name")
	check(ifv_def.cost < abrams_def.cost and ifv_def.cost < t90_def.cost, "IFV cheaper than tanks")
	check(ifv_def.speed > abrams_def.speed and ifv_def.speed > t90_def.speed, "IFV faster")
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	var ifv := sim.spawn_unit("ifv", 0, Vector2i(30, 30))
	var rifles := sim.spawn_unit("rifleman", 1, Vector2i(30, 33))
	SimHelpers.run(sim, 300)
	check(rifles.dead and not ifv.dead, "IFV beats a rifle squad")
	var tank := sim.spawn_unit("t90m", 1, Vector2i(30, 33))
	SimHelpers.run(sim, 400)
	check(ifv.dead and not tank.dead, "tank beats the IFV")


func test_mshorad_shoots_su34() -> void:
	var def := Rules.get_def("mshorad")
	check_eq(def.faction, "usa", "M-SHORAD is US only")
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	sim.spawn_unit("mshorad", 0, Vector2i(30, 30))
	var jet := sim.spawn_unit("su34", 1, Vector2i(30, 35))
	jet.air_state = Entity.AirState.PASS
	jet.work_ticks = 999
	jet.facing = Vector2i.ZERO
	SimHelpers.run(sim, 90)
	check(jet.hp < jet.def.max_hp, "M-SHORAD hit the Su-34")


func test_artillery_hits_long_range_and_respects_min_range() -> void:
	var def := Rules.get_def("rocket_artillery")
	check_eq(def.faction, "usa", "HIMARS is US only")
	check(def.weapon_range >= 14000, "long artillery range")
	check(def.min_range >= 3000, "artillery has a minimum range")
	var sim := SimHelpers.new_match(7, [false, false])
	_base(sim, 0, ["power_plant", "refinery", "war_factory"])
	check(not sim.players[0].meets_requirements(def), "HIMARS requires radar")
	var ai := AiController.new(0)
	sim.spawn_building("radar", 0, ai.find_spot(sim, Rules.get_def("radar")))
	SimEconomy.refresh_owned(sim)
	check(sim.players[0].meets_requirements(def), "HIMARS unlocked after radar")
	_clear_units(sim)
	var himars := sim.spawn_unit("rocket_artillery", 0, Vector2i(24, 30))
	var building := sim.spawn_building("power_plant", 1, Vector2i(38, 30))
	sim.fog.reveal_area(0, Vector2i(38, 30), 4, sim)
	var saw_arc := false
	for i in 120:
		sim.step()
		for ev: Dictionary in sim.events:
			if ev["type"] == "shot" and bool(ev.get("arc", false)):
				saw_arc = true
	check(building.hp < building.def.max_hp, "HIMARS hits a building 14 cells away")
	check(saw_arc, "artillery shot emits an arcing shot event")
	building.dead = true
	sim.step()
	himars.cooldown = 0
	var adjacent := sim.spawn_unit("rifleman", 1, Vector2i(24, 31))
	SimHelpers.run(sim, 90)
	check_eq(adjacent.hp, adjacent.def.max_hp, "idle artillery ignores adjacent enemy")
	var cmd := Command.make(Command.Type.ATTACK, 0, [himars.id])
	cmd.target_id = adjacent.id
	SimHelpers.issue(sim, cmd)
	SimHelpers.run(sim, 90)
	check_eq(
		adjacent.hp, adjacent.def.max_hp, "ordered artillery still won't fire inside min_range"
	)
	var far_bldg := sim.spawn_building("power_plant", 1, Vector2i(36, 30))
	sim.fog.reveal_area(0, Vector2i(36, 30), 4, sim)
	SimHelpers.issue(sim, Command.make(Command.Type.STOP, 0, [himars.id]))
	SimHelpers.run(sim, 120)
	check(far_bldg.hp < far_bldg.def.max_hp, "artillery ignores adjacent foe to hit distant target")
	check_eq(adjacent.hp, adjacent.def.max_hp, "adjacent enemy stayed unharmed")


func test_howitzer_bombards_at_long_range_with_splash() -> void:
	var def := Rules.get_def("howitzer")
	check_eq(def.faction, "russia", "Msta-S is Russia only")
	check(def.weapon_range >= 14000 and def.min_range >= 3000, "long range with min range")
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	var msta := sim.spawn_unit("howitzer", 1, Vector2i(22, 30))
	var building := sim.spawn_building("power_plant", 0, Vector2i(36, 30))
	var squad := sim.spawn_unit("rifleman", 0, Vector2i(38, 30))
	sim.fog.reveal_area(1, Vector2i(37, 30), 4, sim)
	SimHelpers.run(sim, 120)
	check(building.hp < building.def.max_hp, "Msta-S hit building at 14 cells")
	check(squad.hp < squad.def.max_hp, "Msta-S splash hit nearby infantry")
	building.dead = true
	squad.dead = true
	sim.step()
	msta.cooldown = 0
	var adj := sim.spawn_unit("rifleman", 0, Vector2i(22, 31))
	SimHelpers.run(sim, 90)
	check_eq(adj.hp, adj.def.max_hp, "Msta-S won't fire at adjacent unit")


func test_tos1_flattens_infantry_with_huge_splash() -> void:
	var def := Rules.get_def("tos1")
	check_eq(def.faction, "russia", "TOS-1A is Russia only")
	check(def.weapon_range <= 9000 and def.splash >= 2500, "shorter range with huge splash")
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	var tos := sim.spawn_unit("tos1", 1, Vector2i(5, 53))
	var s1 := sim.spawn_unit("rifleman", 0, Vector2i(12, 53))
	var s2 := sim.spawn_unit("rifleman", 0, Vector2i(12, 55))
	var s3 := sim.spawn_unit("rifleman", 0, Vector2i(12, 51))
	var bldg := sim.spawn_building("power_plant", 0, Vector2i(13, 52))
	var cmd := Command.make(Command.Type.ATTACK, 1, [tos.id])
	cmd.target_id = s1.id
	SimHelpers.issue(sim, cmd)
	SimHelpers.run(sim, 120)
	check(s1.dead and s2.dead and s3.dead, "TOS-1A thermobaric splash wiped all 3 squads")
	check(bldg.hp < bldg.def.max_hp, "TOS-1A splash damaged the nearby building")
	bldg.dead = true
	sim.step()
	tos.cooldown = 0
	var adj := sim.spawn_unit("rifleman", 0, Vector2i(5, 54))
	SimHelpers.run(sim, 100)
	check_eq(adj.hp, adj.def.max_hp, "TOS-1A won't fire at adjacent unit")


func test_ai_only_builds_artillery_with_radar() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_base(sim, 0, ["power_plant", "refinery", "war_factory"])
	_base(sim, 1, ["power_plant", "refinery", "war_factory"])
	var ai_us := AiController.new(0)
	var ai_ru := AiController.new(1)
	for i in 40:
		check_eq(Rules.get_def(ai_us._pick_vehicle(sim, sim.players[0])).min_range, 0, "US no arty")
		check_eq(Rules.get_def(ai_ru._pick_vehicle(sim, sim.players[1])).min_range, 0, "RU no arty")
	sim.spawn_building("radar", 0, ai_us.find_spot(sim, Rules.get_def("radar")))
	sim.spawn_building("radar", 1, ai_ru.find_spot(sim, Rules.get_def("radar")))
	SimEconomy.refresh_owned(sim)
	var us_arty := 0
	var ru_arty := 0
	for i in 80:
		if Rules.get_def(ai_us._pick_vehicle(sim, sim.players[0])).min_range > 0:
			us_arty += 1
		if Rules.get_def(ai_ru._pick_vehicle(sim, sim.players[1])).min_range > 0:
			ru_arty += 1
	check(us_arty > 0, "US AI picks artillery once radar is built")
	check(ru_arty > 0, "Russian AI picks artillery once radar is built")
