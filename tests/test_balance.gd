## Balance and AI health: no stalemates, economy recovery, waypoint flow and fair placement.
extends TestCase

const MAX_MATCH_TICKS := 15 * 60 * Rules.TICKS_PER_SECOND


func test_ai_matches_end_before_fifteen_minutes() -> void:
	for map_seed: int in [1, 6, 9]:
		var sim := SimHelpers.new_match(map_seed, [true, true])
		sim.tuning.ai_aggression = 5
		while sim.winner < 0 and sim.tick < MAX_MATCH_TICKS:
			sim.step()
		check(
			sim.winner >= 0,
			"seed %d ended with a winner before 15:00 (tick %d)" % [map_seed, sim.tick]
		)


func test_broke_ai_cancels_queues_and_recovers_economy() -> void:
	var sim := SimHelpers.new_match(7, [true, false])
	SimHelpers.deploy_mcv(sim, 0)
	var ai := sim.ais[0]
	for id: String in [
		"power_plant", "power_plant", "refinery", "barracks", "war_factory", "radar", "airfield"
	]:
		var spot := ai.find_spot(sim, Rules.get_def(id))
		sim.spawn_building(id, 0, spot)
		SimEconomy.refresh_owned(sim)
	for u: Entity in sim.units_of(0):
		if u.def.is_harvester:
			u.dead = true
	sim.step()
	var p := sim.players[0]
	p.credits = 2000
	for def_id: String in ["tech_center", "rifleman", "abrams", "tanker", "f35"]:
		var cmd := Command.make(Command.Type.QUEUE, 0)
		cmd.def_id = def_id
		sim.issue(cmd)
	SimHelpers.run(sim, 10)
	p.credits = 0
	SimHelpers.run(sim, 30)
	check(p.queue(EntityDef.Category.INFANTRY).is_empty(), "infantry queue cancelled during rescue")
	check(p.queue(EntityDef.Category.AIRCRAFT).is_empty(), "aircraft queue cancelled during rescue")
	check(
		p.front(EntityDef.Category.STRUCTURE) != "tech_center",
		"tech center cancelled during rescue"
	)
	check_eq(
		p.front(EntityDef.Category.VEHICLE),
		"tanker",
		"tanker moved to the front of the vehicle queue"
	)
	check(p.credits > 0 or int(p.paid.get(EntityDef.Category.VEHICLE, 0)) > 0, "refunded credits")


func test_crowded_units_clear_shared_waypoint_without_deadlock() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	for e: Entity in sim.entities.values():
		if not e.is_building():
			e.dead = true
	sim.step()
	sim.winner = -1
	for p: PlayerState in sim.players:
		p.defeated = false
	var mid := _find_open_center(sim, 6)
	for dy: int in range(-4, 5):
		if dy != 0:
			sim.spawn_building("wall", 1, mid + Vector2i(0, dy))
	var tanks: Array[Entity] = []
	var ids: Array[int] = []
	for i: int in 5:
		var t := sim.spawn_unit("t90m", 1, mid + Vector2i(-3 - Fx.div(i, 2), (i % 2) - 1))
		tanks.append(t)
		ids.append(t.id)
	SimHelpers.issue(sim, Command.make(Command.Type.MOVE, 1, ids, mid + Vector2i(5, 0)))
	SimHelpers.run(sim, 450)
	var crossed := 0
	for t: Entity in tanks:
		if t.center_cell().x > mid.x + 1:
			crossed += 1
	check_eq(crossed, 5, "all 5 tanks cleared the 1-cell gap without deadlocking")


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


func test_mirrored_ai_refinery_placement_is_equally_close_to_oil() -> void:
	var sim := SimHelpers.new_match(1, [true, true])
	SimHelpers.deploy_mcv(sim, 0)
	SimHelpers.deploy_mcv(sim, 1)
	var dists: Array[int] = []
	for pid: int in 2:
		var ai := sim.ais[pid]
		var plant_spot := ai.find_spot(sim, Rules.get_def("power_plant"))
		sim.spawn_building("power_plant", pid, plant_spot)
		SimEconomy.refresh_owned(sim)
		var ref_def := Rules.get_def("refinery")
		var ref_spot := ai.find_spot(sim, ref_def)
		var well := SimHarvest.nearest_well(sim, sim.players[pid].start_cell)
		var ref_center := ref_spot + Vector2i(1, 1)
		dists.append(Fx.dist_sq(ref_center, well))
	check(
		absi(dists[0] - dists[1]) <= 4,
		"mirrored refineries sit equally close to oil (%d vs %d)" % [dists[0], dists[1]]
	)
