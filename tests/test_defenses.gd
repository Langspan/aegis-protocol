## Base defenses: walls, anti-tank bunkers, long-range SAMs and point defense.
extends TestCase


func _clear_units(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		if not e.is_building() and e.def.deploys_to == "":
			e.dead = true
	sim.step()


func _find_open_center(sim: Sim, radius: int) -> Vector2i:
	for y: int in range(radius + 2, sim.map.height - radius - 2):
		for x: int in range(radius + 2, sim.map.width - radius - 2):
			var center := Vector2i(x, y)
			if _patch_walkable(sim, center, radius):
				return center
	return Vector2i(32, 32)


func _patch_walkable(sim: Sim, center: Vector2i, radius: int) -> bool:
	for dy: int in range(-radius, radius + 1):
		for dx: int in range(-radius, radius + 1):
			var c := center + Vector2i(dx, dy)
			if not sim.pathing.is_walkable(c) or sim.map.oil_at(c) > 0:
				return false
	return true


func test_wall_blocks_pathing_and_tanks_can_destroy_it() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	var wall_def := Rules.get_def("wall")
	check_eq(wall_def.footprint, Vector2i.ONE, "wall is 1x1")
	check_eq(wall_def.power, 0, "wall uses no power")
	check_eq(wall_def.name_for("usa"), "HESCO Barrier", "US wall name")
	check_eq(wall_def.name_for("russia"), "Concrete Barrier", "Russian wall name")
	var mid := _find_open_center(sim, 4)
	var start := mid + Vector2i(-2, 0)
	var goal := mid + Vector2i(2, 0)
	var direct := sim.pathing.find_path(start, goal)
	var wall_cells := {}
	var center_wall: Entity = null
	for dy: int in range(-2, 3):
		var c := mid + Vector2i(0, dy)
		var w := sim.spawn_building("wall", 0, c)
		wall_cells[c] = true
		if dy == 0:
			center_wall = w
	var detour := sim.pathing.find_path(start, goal)
	check(detour.size() > direct.size(), "path detours around the wall line")
	for c: Vector2i in detour:
		check(not wall_cells.has(c), "path never crosses a wall cell")
	var tank := sim.spawn_unit("abrams", 1, start)
	var attack := Command.make(Command.Type.ATTACK, 1, [tank.id])
	attack.target_id = center_wall.id
	SimHelpers.issue(sim, attack)
	SimHelpers.run(sim, 250)
	check(center_wall.dead, "enemy tank destroyed the wall")
	check(sim.pathing.is_walkable(mid), "destroyed wall cell is walkable again")


func test_bunker_kills_approaching_tank() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	var def := Rules.get_def("bunker")
	check_eq(def.name_for("usa"), "Javelin Bunker", "US bunker name")
	check_eq(def.name_for("russia"), "Kornet Bunker", "Russian bunker name")
	var mid := _find_open_center(sim, 6)
	var bunker := sim.spawn_building("bunker", 0, mid + Vector2i(0, -4))
	var tank := sim.spawn_unit("t90m", 1, mid + Vector2i(0, 5))
	var attack := Command.make(Command.Type.ATTACK, 1, [tank.id])
	attack.target_id = bunker.id
	SimHelpers.issue(sim, attack)
	SimHelpers.run(sim, 400)
	check(tank.dead, "bunker killed the approaching tank")
	check(not bunker.dead, "bunker survived the duel")


func test_sam_site_shoots_down_jet_at_long_range_and_ignores_tanks() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	var def := Rules.get_def("sam_site")
	check_eq(def.name_for("usa"), "Patriot Battery", "US SAM name")
	check_eq(def.name_for("russia"), "S-400 Triumf", "Russian SAM name")
	check(def.requires.has("tech_center"), "SAM requires tech_center")
	var mid := _find_open_center(sim, 4)
	sim.spawn_building("sam_site", 0, mid)
	var jet := sim.spawn_unit("su34", 1, mid + Vector2i(0, 11))
	jet.air_state = Entity.AirState.PASS
	jet.work_ticks = 999
	jet.facing = Vector2i.ZERO
	var tank := sim.spawn_unit("t90m", 1, mid + Vector2i(3, 0))
	SimHelpers.run(sim, 200)
	check(jet.dead, "SAM shot down the enemy jet at long range")
	check_eq(tank.hp, tank.def.max_hp, "SAM ignored the enemy tank")


func test_point_defense_kills_drone() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	var def := Rules.get_def("point_defense")
	check_eq(def.name_for("usa"), "C-RAM (Phalanx)", "US point defense name")
	check_eq(def.name_for("russia"), "Tor-M2", "Russian point defense name")
	var mid := _find_open_center(sim, 4)
	var ciws := sim.spawn_building("point_defense", 1, mid)
	var drone := sim.spawn_unit("reaper", 0, mid + Vector2i(0, 5))
	var attack := Command.make(Command.Type.ATTACK, 0, [drone.id])
	attack.target_id = ciws.id
	SimHelpers.issue(sim, attack)
	SimHelpers.run(sim, 150)
	check(drone.dead, "point defense killed the enemy drone")
	check(not ciws.dead, "point defense survived the drone")


func test_defense_models_and_ai_reactive_defenses() -> void:
	for id: String in ["wall", "bunker", "sam_site", "point_defense"]:
		var def := Rules.get_def(id)
		check(Rules.is_defense(def), "%s is in the Defense section" % id)
		var model := ModelLibrary.build(def)
		check(model.get_child_count() > 0, "%s built a 3D model" % id)
		model.free()
	ModelLibrary.clear_cache()
	check(not Rules.is_defense(Rules.get_def("refinery")), "refinery stays in Structures")
	var sim := SimHelpers.new_match(7, [false, false])
	SimHelpers.deploy_mcv(sim, 0)
	_clear_units(sim)
	sim.players[0].credits = 20000
	var ai := AiController.new(0)
	var buildings: Array[String] = [
		"power_plant",
		"power_plant",
		"power_plant",
		"barracks",
		"refinery",
		"war_factory",
		"radar",
		"airfield",
		"tech_center",
	]
	for id: String in buildings:
		sim.spawn_building(id, 0, ai.find_spot(sim, Rules.get_def(id)))
		SimEconomy.refresh_owned(sim)
	var drone := sim.spawn_unit("reaper", 1, Vector2i(32, 32))
	sim.fog.reveal_area(0, Vector2i(32, 32), 4, sim)
	var air_cmds := ai.think(sim)
	check(_queued(air_cmds, "sam_site"), "AI queues a SAM site against enemy air")
	drone.dead = true
	sim.step()
	sim.spawn_unit("t90m", 1, Vector2i(32, 32))
	sim.fog.reveal_area(0, Vector2i(32, 32), 4, sim)
	var tank_cmds := ai.think(sim)
	check(_queued(tank_cmds, "bunker"), "AI queues a bunker against enemy tanks")


func _queued(cmds: Array[Command], def_id: String) -> bool:
	for cmd: Command in cmds:
		if cmd.type == Command.Type.QUEUE and cmd.def_id == def_id:
			return true
	return false
