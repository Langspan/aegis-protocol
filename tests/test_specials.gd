## Tech Center (tier 3 gate) and infantry specialists: Sniper, Delta, Spetsnaz.
extends TestCase


func _clear_units(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		if not e.is_building() and e.def.deploys_to == "":
			e.dead = true
	sim.step()


func _find_open_center(sim: Sim, radius: int) -> Vector2i:
	for y: int in range(18, sim.map.height - 18):
		for x: int in range(18, sim.map.width - 18):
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


func _base(sim: Sim, player: int, ids: Array[String]) -> void:
	SimHelpers.deploy_mcv(sim, player)
	var ai := AiController.new(player)
	for id: String in ids:
		sim.spawn_building(id, player, ai.find_spot(sim, Rules.get_def(id)))
		SimEconomy.refresh_owned(sim)


func _queue(sim: Sim, player: int, def_id: String) -> void:
	var cmd := Command.make(Command.Type.QUEUE, player)
	cmd.def_id = def_id
	SimHelpers.issue(sim, cmd)


func test_tech_center_gates_sam_site_and_specialists() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	var tech_def := Rules.get_def("tech_center")
	check(tech_def != null, "tech_center exists in Rules")
	check(tech_def.requires.has("radar"), "tech_center requires radar")
	check(tech_def.requires.has("war_factory"), "tech_center requires war_factory")
	check(tech_def.cost >= 1500, "tech_center is costly")
	check(tech_def.power < 0, "tech_center consumes power")
	var pre_tier3: Array[String] = [
		"power_plant", "power_plant", "refinery", "barracks", "war_factory", "radar"
	]
	_base(sim, 0, pre_tier3)
	_base(sim, 1, pre_tier3)
	_queue(sim, 0, "sam_site")
	check(
		sim.players[0].queue(EntityDef.Category.STRUCTURE).is_empty(),
		"sam_site cannot be queued without a Tech Center"
	)
	_queue(sim, 0, "delta")
	check(
		sim.players[0].queue(EntityDef.Category.INFANTRY).is_empty(),
		"delta cannot be queued without a Tech Center"
	)
	_queue(sim, 1, "spetsnaz")
	check(
		sim.players[1].queue(EntityDef.Category.INFANTRY).is_empty(),
		"spetsnaz cannot be queued without a Tech Center"
	)
	var ai0 := AiController.new(0)
	sim.spawn_building("tech_center", 0, ai0.find_spot(sim, tech_def))
	var ai1 := AiController.new(1)
	sim.spawn_building("tech_center", 1, ai1.find_spot(sim, tech_def))
	SimEconomy.refresh_owned(sim)
	_queue(sim, 0, "sam_site")
	check_eq(
		sim.players[0].front(EntityDef.Category.STRUCTURE),
		"sam_site",
		"sam_site can be queued once Tech Center is built"
	)
	_queue(sim, 0, "spetsnaz")
	check(sim.players[0].queue(EntityDef.Category.INFANTRY).is_empty(), "USA cannot train Spetsnaz")
	_queue(sim, 0, "delta")
	check_eq(
		sim.players[0].front(EntityDef.Category.INFANTRY),
		"delta",
		"USA trains Delta Operators with Tech Center"
	)
	_queue(sim, 1, "delta")
	check(
		sim.players[1].queue(EntityDef.Category.INFANTRY).is_empty(),
		"Russia cannot train Delta Operators"
	)
	_queue(sim, 1, "spetsnaz")
	check_eq(
		sim.players[1].front(EntityDef.Category.INFANTRY),
		"spetsnaz",
		"Russia trains Spetsnaz with Tech Center"
	)


func test_sniper_kills_rifle_squad_before_it_can_get_in_range() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	var sniper_def := Rules.get_def("sniper")
	check(sniper_def.requires.has("barracks"), "sniper requires barracks")
	check(sniper_def.requires.has("radar"), "sniper requires radar")
	check_eq(sniper_def.name_for("usa"), "Sniper Team (M2010)", "US sniper name")
	check_eq(sniper_def.name_for("russia"), "Sniper Team (SV-98)", "Russian sniper name")
	var mid := _find_open_center(sim, 7)
	var sniper := sim.spawn_unit("sniper", 0, mid + Vector2i(0, -5))
	var rifles := sim.spawn_unit("rifleman", 1, mid + Vector2i(0, 5))
	var attack := Command.make(Command.Type.ATTACK, 1, [rifles.id])
	attack.target_id = sniper.id
	SimHelpers.issue(sim, attack)
	SimHelpers.run(sim, 150)
	check(rifles.dead, "sniper killed the advancing rifle squad")
	check_eq(sniper.hp, sniper.def.max_hp, "sniper took zero damage before rifles got in range")
	var tank := sim.spawn_unit("t90m", 1, mid + Vector2i(0, 4))
	var tank_attack := Command.make(Command.Type.ATTACK, 1, [tank.id])
	tank_attack.target_id = sniper.id
	SimHelpers.issue(sim, tank_attack)
	SimHelpers.run(sim, 200)
	check(sniper.dead, "tank easily killed the sniper")
	check(tank.hp * 100 > tank.def.max_hp * 80, "sniper barely scratched the tank")


func test_delta_destroys_enemy_war_factory_with_demolition_charge() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	var mid := _find_open_center(sim, 5)
	var factory := sim.spawn_building("war_factory", 1, mid)
	var delta := sim.spawn_unit("delta", 0, mid + Vector2i(0, 4))
	var cmd := Command.make(Command.Type.ATTACK, 0, [delta.id])
	cmd.target_id = factory.id
	SimHelpers.issue(sim, cmd)
	var planted := false
	for i: int in 150:
		sim.step()
		if factory.demolition_ticks > 0:
			planted = true
			break
	check(planted, "Delta planted a demolition charge on the War Factory")
	check(not factory.dead, "War Factory survives while the short fuse burns")
	check(not delta.dead, "Delta survives planting the charge")
	SimHelpers.run(sim, SimCombat.DEMOLITION_FUSE_TICKS + 2)
	check(factory.dead, "demolition charge destroyed the War Factory")
	check(not delta.dead, "Delta survived the demolition")


func test_spetsnaz_steals_half_of_enemy_credits_from_refinery() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	sim.players[0].credits = 2400
	sim.players[1].credits = 100
	var mid := _find_open_center(sim, 5)
	var refinery := sim.spawn_building("refinery", 0, mid)
	var spy := sim.spawn_unit("spetsnaz", 1, mid + Vector2i(0, 4))
	var cmd := Command.make(Command.Type.ATTACK, 1, [spy.id])
	cmd.target_id = refinery.id
	SimHelpers.issue(sim, cmd)
	SimHelpers.run(sim, 150)
	check(spy.dead, "Spetsnaz was consumed upon infiltrating the Refinery")
	check_eq(sim.players[0].credits, 1200, "enemy lost half their credits")
	check_eq(sim.players[1].credits, 1300, "Russia received the stolen credits")


func test_spetsnaz_blackouts_enemy_power_for_sixty_seconds() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	var mid := _find_open_center(sim, 6)
	sim.spawn_building("construction_yard", 0, mid + Vector2i(-4, -2))
	var plant := sim.spawn_building("power_plant", 0, mid)
	sim.spawn_building("radar", 0, mid + Vector2i(3, -2))
	SimEconomy.refresh_owned(sim)
	check(not sim.players[0].low_power(), "enemy starts with healthy power")
	check(sim.players[0].has_radar(), "enemy radar starts online")
	var spy := sim.spawn_unit("spetsnaz", 1, mid + Vector2i(0, 4))
	var cmd := Command.make(Command.Type.ATTACK, 1, [spy.id])
	cmd.target_id = plant.id
	SimHelpers.issue(sim, cmd)
	for i: int in 150:
		sim.step()
		if spy.dead:
			break
	check(spy.dead, "Spetsnaz infiltrated the Power Plant")
	check(sim.players[0].low_power(), "enemy suffers low power after sabotage")
	check(not sim.players[0].has_radar(), "enemy radar shuts off during blackout")
	check_eq(sim.players[0].blackout_ticks, SimCombat.BLACKOUT_TICKS, "60 s blackout timer set")
	SimHelpers.run(sim, 450)
	check(sim.players[0].low_power(), "enemy still in blackout after 30 s")
	SimHelpers.run(sim, 450)
	check(not sim.players[0].low_power(), "power recovers after 60 s")
	check(sim.players[0].has_radar(), "radar comes back online after 60 s")


func test_special_models_and_ai_trains_specialist_with_tech_center() -> void:
	for id: String in ["tech_center", "sniper", "delta", "spetsnaz"]:
		var model := ModelLibrary.build(Rules.get_def(id))
		check(model.get_child_count() > 0, "%s built a 3D model" % id)
		model.free()
	ModelLibrary.clear_cache()
	var sim := SimHelpers.new_match(7, [false, false])
	sim.tuning.ai_difficulty = AiDifficulty.HARD
	_base(
		sim,
		0,
		[
			"power_plant",
			"power_plant",
			"power_plant",
			"refinery",
			"barracks",
			"war_factory",
			"radar",
			"tech_center",
		]
	)
	sim.players[0].credits = 20000
	var ai := AiController.new(0)
	var queued_delta := false
	for i: int in 60:
		sim.players[0].queue(EntityDef.Category.INFANTRY).clear()
		for cmd: Command in ai.think(sim):
			if cmd.type == Command.Type.QUEUE and cmd.def_id == "delta":
				queued_delta = true
				break
		if queued_delta:
			break
	check(queued_delta, "AI occasionally queues Delta once it has a Tech Center")
	SimHelpers.deploy_mcv(sim, 1)
	sim.fog.reveal_all(0, sim)
	var delta := sim.spawn_unit("delta", 0, Vector2i(20, 20))
	var cmds := ai.think(sim)
	var ordered := false
	for cmd: Command in cmds:
		if cmd.type == Command.Type.ATTACK and cmd.unit_ids.has(delta.id):
			ordered = true
	check(ordered, "AI orders idle Delta to demolish an enemy building")
