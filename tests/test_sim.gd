## The rules of a match, checked headless through the plain-data Sim.
extends TestCase


func test_same_seed_and_commands_give_the_same_game() -> void:
	var a := SimHelpers.new_match(11, [true, true])
	var b := SimHelpers.new_match(11, [true, true])
	SimHelpers.run(a, 1500)
	SimHelpers.run(b, 1500)
	check_eq(a.state_hash(), b.state_hash(), "lockstep hash after 1500 ticks")
	check(a.entities.size() > 6, "AIs built things (%d entities)" % a.entities.size())


func test_map_is_mirrored_and_reachable() -> void:
	for map_seed: int in [1, 2, 3, 99]:
		var map := MapData.generate(map_seed)
		check_eq(map.starts[1], map.mirror(map.starts[0]), "starts mirror")
		for i in 200:
			var c := Vector2i(i * 7 % 64, i * 13 % 64)
			check_eq(map.terrain_at(c), map.terrain_at(map.mirror(c)), "terrain mirrors at %s" % c)
		check(map.total_ore() > 100, "map has ore")


func test_mcv_deploys_into_construction_yard() -> void:
	var sim := SimHelpers.new_match()
	var yard := SimHelpers.deploy_mcv(sim, 0)
	check(yard != null, "yard exists")
	check(SimHelpers.first_unit(sim, 0, "mcv") == null, "mcv is gone")
	check_eq(sim.players[0].owned.get("construction_yard", 0), 1, "owned count")


func test_build_power_and_refinery_then_harvest_for_credits() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	SimHelpers.deploy_mcv(sim, 0)
	check(SimHelpers.build(sim, 0, "power_plant") != null, "power plant placed")
	check_eq(sim.players[0].power_made, 110, "power made")
	check(SimHelpers.build(sim, 0, "refinery") != null, "refinery placed")
	var harvester := SimHelpers.first_unit(sim, 0, "harvester")
	check(harvester != null, "free harvester")
	var before := sim.players[0].credits
	SimHelpers.run(sim, 1200)
	check(
		sim.players[0].credits > before,
		"harvesting earned credits (%d -> %d)" % [before, sim.players[0].credits]
	)


func test_cannot_build_without_prerequisites_or_far_away() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	SimHelpers.deploy_mcv(sim, 0)
	var q := Command.make(Command.Type.QUEUE, 0)
	q.def_id = "war_factory"
	SimHelpers.issue(sim, q)
	check(sim.players[0].queue(EntityDef.Category.STRUCTURE).is_empty(), "factory needs refinery")
	var plant := Rules.get_def("power_plant")
	check(not sim.pathing.can_place(plant, Vector2i(40, 20), sim.buildings_of(0)), "too far")


func test_tanks_destroy_a_building_and_the_owner_loses() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	SimHelpers.deploy_mcv(sim, 1)
	var yard := SimHelpers.first_building(sim, 1, "construction_yard")
	var ids: Array[int] = []
	for i in 4:
		ids.append(sim.spawn_unit("sabre_tank", 0, yard.center_cell() + Vector2i(-6, 6 + i)).id)
	var attack := Command.make(Command.Type.ATTACK, 0, ids)
	attack.target_id = yard.id
	SimHelpers.issue(sim, attack)
	SimHelpers.run(sim, 1500)
	check(sim.get_entity(yard.id) == null, "yard destroyed")
	check(sim.players[1].defeated, "player 1 defeated")
	check_eq(sim.winner, 0, "player 0 wins")


func test_armor_matters() -> void:
	var rifle_vs_tank := Rules.damage_percent(EntityDef.Warhead.BULLET, EntityDef.Armor.HEAVY)
	var rifle_vs_inf := Rules.damage_percent(EntityDef.Warhead.BULLET, EntityDef.Armor.NONE)
	check(rifle_vs_inf > rifle_vs_tank * 3, "rifles are bad against tanks")
	check(
		not Rules.get_def("sabre_tank").can_hit(Rules.get_def("kestrel_drone")),
		"tanks can't hit drones"
	)
	check(Rules.get_def("flak_track").can_hit(Rules.get_def("kestrel_drone")), "flak hits drones")


func test_engineer_captures_enemy_building() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	SimHelpers.deploy_mcv(sim, 1)
	var yard := SimHelpers.first_building(sim, 1, "construction_yard")
	for guard in sim.units_of(1):
		guard.dead = true
	var eng := sim.spawn_unit("engineer", 0, yard.center_cell() + Vector2i(0, 4))
	var cmd := Command.make(Command.Type.ATTACK, 0, [eng.id])
	cmd.target_id = yard.id
	SimHelpers.issue(sim, cmd)
	SimHelpers.run(sim, 300)
	check_eq(yard.owner, 0, "yard captured")


func test_commands_survive_serialization() -> void:
	var cmd := Command.make(Command.Type.PLACE, 1, [3, 4], Vector2i(9, 8))
	cmd.def_id = "radar"
	cmd.tick = 42
	var back := Command.from_dict(JSON.parse_string(JSON.stringify(cmd.to_dict())))
	check_eq(back.to_dict(), cmd.to_dict(), "round trip")


func test_ai_beats_a_passive_player() -> void:
	var sim := SimHelpers.new_match(5, [false, true])
	sim.tuning.ai_aggression = 10
	SimHelpers.deploy_mcv(sim, 0)
	SimHelpers.run(sim, 9000)
	check(sim.buildings_of(1).size() >= 5, "AI built a base (%d)" % sim.buildings_of(1).size())
	check_eq(sim.winner, 1, "AI destroyed the idle player within 10 minutes")
