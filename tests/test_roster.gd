## Each unit does its job, and the base mechanics it relies on work.
extends TestCase


func _base(sim: Sim, player: int, ids: Array[String]) -> void:
	SimHelpers.deploy_mcv(sim, player)
	var ai := AiController.new(player)
	for id in ids:
		sim.spawn_building(id, player, ai.find_spot(sim, Rules.get_def(id)))
		SimEconomy.refresh_owned(sim)


func _queue(sim: Sim, player: int, def_id: String) -> void:
	var cmd := Command.make(Command.Type.QUEUE, player)
	cmd.def_id = def_id
	SimHelpers.issue(sim, cmd)


func _clear_units(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		if not e.is_building():
			e.dead = true
	sim.step()


func test_aa_team_shoots_aircraft_but_not_tanks() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	sim.spawn_unit("aa_soldier", 0, Vector2i(30, 30))
	var jet := sim.spawn_unit("su34", 1, Vector2i(30, 34))
	jet.air_state = Entity.AirState.PASS
	jet.work_ticks = 999
	jet.facing = Vector2i.ZERO
	var tank := sim.spawn_unit("t90m", 1, Vector2i(32, 30))
	SimHelpers.run(sim, 90)
	check(jet.hp < jet.def.max_hp, "the Su-34 got hit")
	check_eq(tank.hp, tank.def.max_hp, "the tank was ignored")


func test_scout_car_beats_infantry_but_loses_to_a_tank() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	var scout := sim.spawn_unit("scout_car", 0, Vector2i(30, 30))
	var rifles := sim.spawn_unit("rifleman", 1, Vector2i(30, 33))
	SimHelpers.run(sim, 300)
	check(rifles.dead and not scout.dead, "scout car wins against a rifle squad")
	var tank := sim.spawn_unit("t90m", 1, Vector2i(30, 33))
	SimHelpers.run(sim, 400)
	check(scout.dead and not tank.dead, "tank wins against the scout car")


func test_low_power_halves_production() -> void:
	var progress: Array[int] = []
	for extra_radars: int in [0, 3]:
		var sim := SimHelpers.new_match(7, [false, false])
		var ids: Array[String] = ["power_plant", "barracks"]
		for i in extra_radars:
			ids.append("radar")
		_base(sim, 0, ids)
		_queue(sim, 0, "rocket_soldier")
		SimHelpers.run(sim, 40)
		progress.append(sim.players[0].progress[EntityDef.Category.INFANTRY])
	check_eq(progress[1] * 2, progress[0], "low power builds at half speed")


func test_rally_point_sends_new_units_there() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_base(sim, 0, ["power_plant", "barracks"])
	var barracks := SimHelpers.first_building(sim, 0, "barracks")
	var rally := barracks.cell + Vector2i(6, 0)
	SimHelpers.issue(sim, Command.make(Command.Type.SET_RALLY, 0, [barracks.id], rally))
	_queue(sim, 0, "rifleman")
	SimHelpers.run(sim, 400)
	var newest: Entity = null
	for u in sim.units_of(0):
		if u.def.id == "rifleman" and (newest == null or u.id > newest.id):
			newest = u
	check(Fx.dist(newest.pos, Fx.cell_center(rally)) <= 2 * Fx.ONE, "new squad at the rally point")


func test_guard_turret_shoots_enemy_tank() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_base(sim, 0, ["power_plant", "barracks", "guard_turret"])
	var turret := SimHelpers.first_building(sim, 0, "guard_turret")
	var tank := sim.spawn_unit("t90m", 1, turret.cell + Vector2i(0, 4))
	SimHelpers.run(sim, 60)
	check(tank.hp < tank.def.max_hp, "turret hit the tank")


func test_shared_units_use_each_sides_name() -> void:
	var aa := Rules.get_def("aa_soldier")
	check_eq(aa.name_for("usa"), "Stinger Team", "US name")
	check_eq(aa.name_for("russia"), "Igla Team", "Russian name")
	check_eq(Rules.get_def("abrams").name_for("usa"), "M1A2 Abrams", "falls back to the base name")
