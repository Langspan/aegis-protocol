## Strike jets: airfield parking, bombing sorties, rearming and stealth.
extends TestCase


func _airbase(sim: Sim, player: int) -> Entity:
	sim.players[player].credits = 60000
	if SimHelpers.first_building(sim, player, "construction_yard") == null:
		SimHelpers.deploy_mcv(sim, player)
	for id: String in ["power_plant", "power_plant", "refinery", "radar", "airfield"]:
		SimHelpers.build(sim, player, id)
	return SimHelpers.first_building(sim, player, "airfield")


func _train(sim: Sim, player: int, def_id: String) -> Entity:
	var before := {}
	for u in sim.units_of(player):
		before[u.id] = true
	var cmd := Command.make(Command.Type.QUEUE, player)
	cmd.def_id = def_id
	SimHelpers.issue(sim, cmd)
	for i in 400:
		for u in sim.units_of(player):
			if u.def.id == def_id and not before.has(u.id) and u.home_id >= 0:
				return u
		sim.step()
	return null


func _strike(sim: Sim, jet: Entity, target: Entity) -> void:
	var cmd := Command.make(Command.Type.ATTACK, jet.owner, [jet.id])
	cmd.target_id = target.id
	SimHelpers.issue(sim, cmd)


func test_jet_bombs_a_building_then_flies_home_and_rearms() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	var airfield := _airbase(sim, 0)
	check(airfield != null, "airfield built")
	var jet := _train(sim, 0, "f35")
	check(jet != null, "F-35 parked at the airfield")
	check_eq(jet.ammo, 2, "armed")
	SimHelpers.deploy_mcv(sim, 1)
	var yard := SimHelpers.first_building(sim, 1, "construction_yard")
	for u in sim.units_of(1):
		u.dead = true
	_strike(sim, jet, yard)
	SimHelpers.run(sim, 600)
	check_eq(yard.def.max_hp - yard.hp, 440, "both bombs hit the yard")
	check_eq(jet.air_state, Entity.AirState.DOCKED, "back home")
	check_eq(jet.pos, SimAir.dock_pos(airfield, jet.dock), "parked on its spot")
	SimHelpers.run(sim, SimAir.REARM_TICKS * 2 + 5)
	check_eq(jet.ammo, 2, "rearmed")


func test_airfield_parks_two_jets_only() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_airbase(sim, 0)
	var a := _train(sim, 0, "f35")
	var b := _train(sim, 0, "f35")
	check(a != null and b != null and a.dock != b.dock, "two jets, two spots")
	var cmd := Command.make(Command.Type.QUEUE, 0)
	cmd.def_id = "f35"
	SimHelpers.issue(sim, cmd)
	check(sim.players[0].queue(EntityDef.Category.AIRCRAFT).is_empty(), "no third jet")


func test_stealth_halves_air_defense_range() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	sim.spawn_unit("flak_track", 1, Vector2i(30, 30))
	var f35 := sim.spawn_unit("f35", 0, Vector2i(30, 35))
	var su34 := sim.spawn_unit("su34", 1, Vector2i(30, 25))
	f35.air_state = Entity.AirState.PASS
	f35.work_ticks = 999
	f35.facing = Vector2i.ZERO
	su34.dead = true
	SimHelpers.run(sim, 20)
	check_eq(f35.hp, f35.def.max_hp, "5 cells away: flak can't lock the F-35")
	f35.pos = Fx.cell_center(Vector2i(30, 33))
	SimHelpers.run(sim, 20)
	check(f35.hp < f35.def.max_hp, "3 cells away: flak hits it")


func test_ai_builds_an_airfield_and_strikes() -> void:
	var sim := SimHelpers.new_match(3, [true, true])
	sim.tuning.ai_aggression = 2
	var bombs := 0
	for i in 12000:
		sim.step()
		for ev in sim.events:
			bombs += 1 if ev["type"] == "bomb" else 0
	check(bombs > 0, "AI jets dropped %d bombs" % bombs)
