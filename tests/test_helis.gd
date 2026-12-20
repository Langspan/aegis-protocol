## Attack helicopters and the Helipad: parking, hovering combat, rearming, AA and AI.
extends TestCase


func _helibase(sim: Sim, player: int) -> Entity:
	sim.players[player].credits = 60000
	if SimHelpers.first_building(sim, player, "construction_yard") == null:
		SimHelpers.deploy_mcv(sim, player)
	for id: String in ["power_plant", "power_plant", "refinery", "radar", "helipad"]:
		SimHelpers.build(sim, player, id)
	return SimHelpers.first_building(sim, player, "helipad")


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


func _clear_units(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		if not e.is_building():
			e.dead = true
	sim.step()


func test_attack_heli_kills_tank_and_returns_to_rearm_when_empty() -> void:
	var heli_def := Rules.get_def("attack_heli")
	check_eq(heli_def.name_for("usa"), "AH-64 Apache", "US helicopter name")
	check_eq(heli_def.name_for("russia"), "Ka-52 Alligator", "Russian helicopter name")
	var sim := SimHelpers.new_match(7, [false, false])
	var pad := _helibase(sim, 0)
	check(pad != null, "helipad built")
	var heli := _train(sim, 0, "attack_heli")
	check(heli != null, "attack heli parked at helipad")
	check_eq(heli.ammo, 8, "starts with full missiles")
	check_eq(heli.air_state, Entity.AirState.DOCKED, "starts docked on helipad")
	for u in sim.units_of(1):
		u.dead = true
	var tank_a := sim.spawn_unit("t90m", 1, Vector2i(32, 32))
	var tank_b := sim.spawn_unit("t90m", 1, Vector2i(34, 32))
	var cmd := Command.make(Command.Type.ATTACK, 0, [heli.id])
	cmd.target_id = tank_a.id
	SimHelpers.issue(sim, cmd)
	SimHelpers.run(sim, 800)
	check(tank_a.dead, "helicopter killed the first T-90M")
	check(tank_b.hp < tank_b.def.max_hp, "helicopter spent its last missile on the second tank")
	check_eq(heli.air_state, Entity.AirState.DOCKED, "returned home to helipad when empty")
	check_eq(heli.pos, SimHeli.dock_pos(pad), "parked on the helipad")
	SimHelpers.run(sim, SimHeli.REARM_TICKS * 8 + 5)
	check_eq(heli.ammo, 8, "fully rearmed on helipad")
	var second := Command.make(Command.Type.ATTACK, 0, [heli.id])
	second.target_id = tank_b.id
	SimHelpers.issue(sim, second)
	SimHelpers.run(sim, 600)
	check(tank_b.dead, "rearmed helicopter finished the second tank")


func test_helipad_parks_one_heli_only() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_helibase(sim, 0)
	SimHelpers.build(sim, 0, "airfield")
	var first := _train(sim, 0, "attack_heli")
	check(first != null, "first helicopter built")
	var cmd := Command.make(Command.Type.QUEUE, 0)
	cmd.def_id = "attack_heli"
	SimHelpers.issue(sim, cmd)
	check(
		sim.players[0].queue(EntityDef.Category.AIRCRAFT).is_empty(),
		"one helipad rejects a second helicopter even with an airfield"
	)
	var jet_cmd := Command.make(Command.Type.QUEUE, 0)
	jet_cmd.def_id = "f35"
	SimHelpers.issue(sim, jet_cmd)
	check_eq(
		sim.players[0].queue(EntityDef.Category.AIRCRAFT).size(), 1, "airfield still accepts jets"
	)


func test_aa_team_and_pantsir_shoot_helis() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	var heli_a := sim.spawn_unit("attack_heli", 0, Vector2i(20, 20))
	sim.spawn_unit("aa_soldier", 1, Vector2i(20, 25))
	var heli_b := sim.spawn_unit("attack_heli", 0, Vector2i(40, 40))
	sim.spawn_unit("pantsir", 1, Vector2i(40, 45))
	var heli_c := sim.spawn_unit("attack_heli", 0, Vector2i(20, 45))
	heli_c.ammo = 0
	var tank := sim.spawn_unit("t90m", 1, Vector2i(20, 48))
	SimHelpers.run(sim, 90)
	check(heli_a.hp < heli_a.def.max_hp, "AA team hit the attack helicopter")
	check(heli_b.hp < heli_b.def.max_hp, "Pantsir hit the attack helicopter")
	check_eq(heli_c.hp, heli_c.def.max_hp, "tank cannot hit the attack helicopter")
	check(not tank.dead, "tank stayed alive")


func test_ai_builds_helipad_and_sends_helis_at_vehicles() -> void:
	for id: String in ["helipad", "attack_heli"]:
		var model := ModelLibrary.build(Rules.get_def(id))
		check(model.get_child_count() > 0, "%s built a 3D model" % id)
		model.free()
	ModelLibrary.clear_cache()
	var sim := SimHelpers.new_match(7, [true, false])
	sim.tuning.ai_difficulty = AiDifficulty.HARD
	sim.players[0].credits = 15000
	SimHelpers.deploy_mcv(sim, 0)
	for id: String in ["power_plant", "power_plant", "refinery", "radar", "airfield"]:
		SimHelpers.build(sim, 0, id)
	SimHelpers.deploy_mcv(sim, 1)
	for u in sim.units_of(1):
		u.dead = true
	var enemy_tank := sim.spawn_unit("t90m", 1, Vector2i(32, 32))
	var built_pad := false
	var heli_hit_tank := false
	for i in 2400:
		sim.step()
		if sim.players[0].owned.get("helipad", 0) > 0:
			built_pad = true
		for ev in sim.events:
			if ev["type"] == "shot" and int(ev.get("to", -1)) == enemy_tank.id:
				var shooter := sim.get_entity(int(ev.get("from", -1)))
				if shooter != null and shooter.def.is_heli() and shooter.def.has_weapon():
					heli_hit_tank = true
		if built_pad and heli_hit_tank:
			break
	check(built_pad, "AI built a helipad after its airfield")
	check(heli_hit_tank, "AI trained an attack helicopter and sent it at the enemy tank")
