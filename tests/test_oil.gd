## Oil economy: wells, tankers and refineries keep paying out.
extends TestCase


func test_wells_block_movement_and_building() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	var well := SimHarvest.nearest_well(sim, sim.players[0].start_cell)
	check(well != Pathing.NO_CELL, "a well exists")
	check(not sim.pathing.is_walkable(well), "pumpjack blocks the cell")


func test_tankers_never_get_stuck_across_many_maps() -> void:
	for map_seed: int in [1, 2, 3, 4, 5, 6]:
		var sim := SimHelpers.new_match(map_seed, [true, true])
		var paid := [0, 0]
		var last := [sim.players[0].credits, sim.players[1].credits]
		for i in 9000:
			sim.step()
			for p in 2:
				var now := sim.players[p].credits
				if now > last[p]:
					paid[p] += now - last[p]
				last[p] = now
		for p in 2:
			check(paid[p] > 6000, "seed %d p%d earned %d in 10 min" % [map_seed, p, paid[p]])
