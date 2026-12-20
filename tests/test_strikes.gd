## Support powers (Tomahawk/Kinzhal), Tier-4 superweapons (Strategic Command B-2,
## Iskander-M Site), Geran-2 one-way drone swarms, and Krasukha EW jamming.
extends TestCase


func _clear_units(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		if not e.is_building() and e.def.deploys_to == "":
			e.dead = true
	sim.step()


func _find_open_center(sim: Sim, radius: int) -> Vector2i:
	for y: int in range(radius + 6, sim.map.height - radius - 6):
		for x: int in range(radius + 6, sim.map.width - radius - 6):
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
	if SimHelpers.first_building(sim, player, "construction_yard") == null:
		SimHelpers.deploy_mcv(sim, player)
	var ai := AiController.new(player)
	for id: String in ids:
		sim.spawn_building(id, player, ai.find_spot(sim, Rules.get_def(id)))
		SimEconomy.refresh_owned(sim)


func _queue(sim: Sim, player: int, def_id: String) -> void:
	var cmd := Command.make(Command.Type.QUEUE, player)
	cmd.def_id = def_id
	SimHelpers.issue(sim, cmd)


func _strike(sim: Sim, player: int, power_id: String, cell: Vector2i) -> void:
	var cmd := Command.make(Command.Type.STRIKE, player, [], cell)
	cmd.def_id = power_id
	SimHelpers.issue(sim, cmd)


func test_support_powers_recharge_with_radar_and_strike_target() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	_base(sim, 0, ["power_plant", "power_plant", "refinery"])
	_base(sim, 1, ["power_plant", "power_plant", "refinery"])
	check(not SimStrikes.is_ready(sim, 0, "tomahawk"), "Tomahawk locked without Radar")
	check(not SimStrikes.is_ready(sim, 1, "kinzhal"), "Kinzhal locked without Radar")
	_base(sim, 0, ["radar"])
	_base(sim, 1, ["radar"])
	sim.step()
	check(
		int(sim.players[0].power_cooldowns.get("tomahawk", 0)) > 0,
		"Tomahawk starts recharging once Radar is built"
	)
	check(
		int(sim.players[1].power_cooldowns.get("kinzhal", 0)) > 0,
		"Kinzhal starts recharging once Radar is built"
	)
	SimHelpers.run(sim, RulesStrikes.SUPPORT_COOLDOWN + 2)
	check(SimStrikes.is_ready(sim, 0, "tomahawk"), "Tomahawk ready after cooldown")
	check(SimStrikes.is_ready(sim, 1, "kinzhal"), "Kinzhal ready after cooldown")
	check(not SimStrikes.is_ready(sim, 0, "kinzhal"), "USA cannot fire Kinzhal")
	var enemy_ref := SimHelpers.first_building(sim, 1, "refinery")
	var us_ref := SimHelpers.first_building(sim, 0, "refinery")
	var enemy_hp_before := enemy_ref.hp
	var us_hp_before := us_ref.hp
	_strike(sim, 0, "tomahawk", enemy_ref.center_cell())
	_strike(sim, 1, "kinzhal", us_ref.center_cell())
	check_eq(sim.strikes.size(), 2, "both incoming missiles are flying in sim.strikes")
	var impacts := 0
	for i: int in 250:
		sim.step()
		for ev: Dictionary in sim.events:
			if str(ev["type"]) == "strike_impact":
				impacts += 1
		if impacts >= 2:
			break
	check_eq(impacts, 2, "both Tomahawk and Kinzhal impacted")
	check(enemy_ref.hp < enemy_hp_before, "Tomahawk damaged enemy Refinery")
	check(us_ref.hp < us_hp_before, "Kinzhal damaged US Refinery")
	check(not SimStrikes.is_ready(sim, 0, "tomahawk"), "Tomahawk back on cooldown after firing")


func test_superweapons_require_tech_center_warn_enemy_and_fire() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	var pre: Array[String] = [
		"power_plant",
		"power_plant",
		"power_plant",
		"power_plant",
		"refinery",
		"war_factory",
		"radar",
	]
	_base(sim, 0, pre)
	_base(sim, 1, pre)
	var us_def := Rules.get_def("strategic_us")
	var ru_def := Rules.get_def("strategic_ru")
	check(us_def.cost >= 3000 and ru_def.cost >= 3000, "superweapon buildings are expensive")
	check(us_def.requires.has("tech_center"), "Strategic Command requires Tech Center")
	check(ru_def.requires.has("tech_center"), "Iskander-M Site requires Tech Center")
	_queue(sim, 0, "strategic_us")
	_queue(sim, 1, "strategic_ru")
	check(
		sim.players[0].queue(EntityDef.Category.STRUCTURE).is_empty(),
		"Strategic Command gated by Tech Center"
	)
	check(
		sim.players[1].queue(EntityDef.Category.STRUCTURE).is_empty(),
		"Iskander-M Site gated by Tech Center"
	)
	_base(sim, 0, ["tech_center"])
	_base(sim, 1, ["tech_center"])
	_queue(sim, 0, "strategic_ru")
	check(
		sim.players[0].queue(EntityDef.Category.STRUCTURE).is_empty(),
		"USA cannot build Iskander-M Site"
	)
	_queue(sim, 0, "strategic_us")
	check_eq(
		sim.players[0].front(EntityDef.Category.STRUCTURE),
		"strategic_us",
		"USA can queue Strategic Command with Tech Center"
	)
	var ai1 := AiController.new(1)
	sim.spawn_building("strategic_ru", 1, ai1.find_spot(sim, ru_def))
	SimEconomy.refresh_owned(sim)
	var detected := false
	for ev: Dictionary in sim.events:
		if str(ev["type"]) == "superweapon_detected" and str(ev.get("def", "")) == "strategic_ru":
			detected = true
	check(detected, "placing Iskander-M Site emits superweapon_detected warning")
	var saw_countdown := false
	var saw_ready := false
	for i: int in RulesStrikes.SUPER_COOLDOWN + 5:
		sim.step()
		for ev: Dictionary in sim.events:
			if str(ev["type"]) == "superweapon_countdown":
				saw_countdown = true
			elif str(ev["type"]) == "superweapon_ready" and str(ev.get("power", "")) == "iskander":
				saw_ready = true
	check(saw_countdown, "enemy received superweapon countdown warnings")
	check(saw_ready, "Iskander-M emitted superweapon_ready alert")
	check(SimStrikes.is_ready(sim, 1, "iskander"), "Iskander-M is ready to fire")
	var target_b := SimHelpers.first_building(sim, 0, "war_factory")
	var hp_before := target_b.hp
	_strike(sim, 1, "iskander", target_b.center_cell())
	var launched := false
	for ev: Dictionary in sim.events:
		if str(ev["type"]) == "superweapon_launched":
			launched = true
	check(launched, "Iskander-M launch emitted superweapon_launched warning")
	check_eq(sim.strikes.size(), 1, "Iskander-M ballistic missile is in flight")
	SimHelpers.run(sim, SimStrikes.ISKANDER_FLIGHT + 2)
	check(target_b.dead or target_b.hp < hp_before - 500, "Iskander-M devastated the target zone")


func test_b2_carpet_bombs_target_line_and_only_close_aa_hits_it() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	_base(
		sim,
		0,
		[
			"power_plant",
			"power_plant",
			"power_plant",
			"power_plant",
			"refinery",
			"war_factory",
			"radar",
			"tech_center",
			"strategic_us",
		]
	)
	sim.step()
	sim.players[0].power_cooldowns["b2_strike"] = 0
	var mid := _find_open_center(sim, 7)
	var b_a := sim.spawn_building("power_plant", 1, mid + Vector2i(-3, -3))
	var b_b := sim.spawn_building("power_plant", 1, mid)
	var b_c := sim.spawn_building("power_plant", 1, mid + Vector2i(3, 3))
	_strike(sim, 0, "b2_strike", mid)
	var bombs := 0
	var saw_b2 := false
	for i: int in 400:
		sim.step()
		for u: Entity in sim.units_of(0):
			if u.def.id == "b2":
				saw_b2 = true
		for ev: Dictionary in sim.events:
			if str(ev["type"]) == "bomb":
				bombs += 1
	check(saw_b2, "Strategic Command launched a B-2 Spirit")
	check(bombs >= 4, "B-2 dropped a carpet-bombing stick (%d bombs)" % bombs)
	var hit_count := 0
	for b: Entity in [b_a, b_b, b_c]:
		if b.dead or b.hp < b.def.max_hp:
			hit_count += 1
	check(hit_count >= 2, "B-2 carpet bomb hit multiple targets along the line (%d)" % hit_count)
	var b2_left := 0
	for u: Entity in sim.units_of(0):
		if u.def.id == "b2":
			b2_left += 1
	check_eq(b2_left, 0, "B-2 exited the map cleanly after its run")
	var stealth_sim := SimHelpers.new_match(7, [false, false])
	_clear_units(stealth_sim)
	var smid := _find_open_center(stealth_sim, 8)
	var b2 := stealth_sim.spawn_unit("b2", 0, smid + Vector2i(-4, 0))
	b2.strike_line = [Fx.cell_center(smid + Vector2i(20, 0))]
	b2.ammo = 0
	stealth_sim.spawn_unit("rifleman", 1, smid)
	stealth_sim.spawn_unit("pantsir", 1, smid + Vector2i(2, 0))
	stealth_sim.spawn_unit("aa_soldier", 1, smid + Vector2i(4, 0))
	stealth_sim.spawn_building("sam_site", 1, smid + Vector2i(2, 10))
	SimHelpers.run(stealth_sim, 30)
	check(stealth_sim.get_entity(b2.id) != null, "stealth B-2 is still flying in sim")
	check_eq(b2.hp, b2.def.max_hp, "rifles, Pantsir, AA team and far SAM cannot hit stealth B-2")
	var b2_close := stealth_sim.spawn_unit("b2", 0, smid + Vector2i(-4, 0))
	b2_close.strike_line = [Fx.cell_center(smid + Vector2i(20, 0))]
	b2_close.ammo = 0
	stealth_sim.spawn_building("point_defense", 1, smid + Vector2i(1, 0))
	stealth_sim.spawn_building("sam_site", 1, smid + Vector2i(3, 2))
	SimHelpers.run(stealth_sim, 40)
	check(b2_close.dead or b2_close.hp < b2_close.def.max_hp, "close point defense and SAM hit B-2")


func test_geran_launches_in_fives_explodes_on_impact_and_aa_counters_it() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	sim.players[1].credits = 20000
	_base(sim, 1, ["power_plant", "power_plant", "refinery", "war_factory", "radar"])
	_queue(sim, 1, "geran")
	SimHelpers.run(sim, Rules.get_def("geran").build_ticks + 10)
	var gerans: Array[Entity] = []
	for u: Entity in sim.units_of(1):
		if u.def.id == "geran":
			gerans.append(u)
	check_eq(gerans.size(), 5, "one Geran-2 order spawns a salvo of 5 drones")
	var mid := _find_open_center(sim, 6)
	var target := sim.spawn_building("power_plant", 0, mid)
	var hp_before := target.hp
	var g := gerans[0]
	g.pos = Fx.cell_center(mid + Vector2i(0, 4))
	g.prev_pos = g.pos
	var cmd := Command.make(Command.Type.ATTACK, 1, [g.id])
	cmd.target_id = target.id
	SimHelpers.issue(sim, cmd)
	var impacted := false
	for i: int in 100:
		sim.step()
		for ev: Dictionary in sim.events:
			if str(ev["type"]) == "geran_impact" and int(ev.get("id", -1)) == g.id:
				impacted = true
		if impacted:
			break
	check(impacted, "Geran-2 exploded on impact")
	check(g.dead, "Geran-2 was consumed on impact")
	check(target.hp < hp_before, "Geran-2 explosion damaged the target building")
	var def_sim := SimHelpers.new_match(7, [false, false])
	_clear_units(def_sim)
	var dmid := _find_open_center(def_sim, 7)
	var bait := def_sim.spawn_building("power_plant", 0, dmid)
	def_sim.spawn_building("point_defense", 0, dmid + Vector2i(0, 2))
	def_sim.spawn_unit("rifleman", 0, dmid + Vector2i(-2, 2))
	var incoming := def_sim.spawn_unit("geran", 1, dmid + Vector2i(0, 8))
	var atk := Command.make(Command.Type.ATTACK, 1, [incoming.id])
	atk.target_id = bait.id
	SimHelpers.issue(def_sim, atk)
	SimHelpers.run(def_sim, 120)
	check(incoming.dead, "C-RAM and rifles shot down the incoming Geran-2")
	check_eq(bait.hp, bait.def.max_hp, "defended building took zero damage")


func test_ew_truck_jams_reaper_drones_and_blinds_enemy_radar() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	var ew_def := Rules.get_def("ew_truck")
	check(ew_def.requires.has("tech_center"), "Krasukha EW is tier 3 (requires Tech Center)")
	check_eq(ew_def.faction, "russia", "Krasukha EW is Russia-unique")
	var mid := _find_open_center(sim, 8)
	var yard0 := sim.spawn_building("construction_yard", 0, Vector2i(10, 10))
	sim.spawn_building("power_plant", 0, Vector2i(14, 10))
	var radar0 := sim.spawn_building("radar", 0, mid + Vector2i(4, 0))
	SimEconomy.refresh_owned(sim)
	var ew := sim.spawn_unit("ew_truck", 1, mid)
	var reaper := sim.spawn_unit("reaper", 0, mid + Vector2i(0, 5))
	check(not ew.deployed, "Krasukha EW starts packed")
	check(SimEw.has_working_radar(sim, 0), "US radar works while EW truck is packed")
	check(not SimEw.is_blinded_for(sim, 0, ew.pos), "packed EW truck does not blind minimap")
	SimHelpers.issue(sim, Command.make(Command.Type.DEPLOY, 1, [ew.id]))
	SimHelpers.run(sim, 5)
	check(ew.deployed, "Deploy command deploys Krasukha EW")
	check(SimEw.is_blinded_for(sim, 0, ew.pos), "deployed EW blinds enemy minimap in range")
	check(SimEw.is_radar_jammed(sim, 0), "deployed EW near US Radar Station jams US radar")
	check(not SimEw.has_working_radar(sim, 0), "US radar goes offline while jammed")
	check(SimEw.is_jammed(reaper), "nearby enemy MQ-9 Reaper is jammed")
	var ew_hp := ew.hp
	var atk := Command.make(Command.Type.ATTACK, 0, [reaper.id])
	atk.target_id = ew.id
	SimHelpers.issue(sim, atk)
	var dist_before := Fx.dist(reaper.pos, yard0.pos)
	SimHelpers.run(sim, 30)
	check_eq(ew.hp, ew_hp, "jammed Reaper could not fire on EW truck")
	check(
		Fx.dist(reaper.pos, yard0.pos) < dist_before,
		"jammed Reaper lost control and returned toward home base"
	)
	check(radar0 != null, "radar reference kept")
	SimHelpers.issue(sim, Command.make(Command.Type.MOVE, 1, [ew.id], mid + Vector2i(-2, 0)))
	SimHelpers.run(sim, 2)
	check(not ew.deployed, "Move command packs Krasukha EW")
	check(SimEw.has_working_radar(sim, 0), "US radar recovers once EW truck packs up")


func test_strikes_models_and_ai_use() -> void:
	for id: String in ["strategic_us", "strategic_ru", "b2", "geran", "ew_truck"]:
		var model := ModelLibrary.build(Rules.get_def(id))
		check(model.get_child_count() > 0, "%s built a 3D model" % id)
		model.free()
	ModelLibrary.clear_cache()
	var sim := SimHelpers.new_match(7, [false, false])
	sim.tuning.ai_difficulty = AiDifficulty.HARD
	_clear_units(sim)
	_base(
		sim,
		0,
		[
			"power_plant",
			"power_plant",
			"power_plant",
			"power_plant",
			"refinery",
			"refinery",
			"war_factory",
			"radar",
			"airfield",
			"tech_center",
		]
	)
	_base(sim, 1, ["power_plant", "refinery", "war_factory", "radar"])
	sim.step()
	sim.fog.reveal_all(0, sim)
	sim.fog.reveal_all(1, sim)
	sim.players[0].power_cooldowns["tomahawk"] = 0
	var ai0 := AiController.new(0)
	var cmds := ai0.think(sim)
	var fired_tomahawk := false
	for c: Command in cmds:
		if c.type == Command.Type.STRIKE and c.def_id == "tomahawk":
			fired_tomahawk = true
	check(fired_tomahawk, "AI fires ready Tomahawk support power at enemy base")
	check_eq(
		AiStrikes.next_structure(sim, 0, sim.players[0]),
		"strategic_us",
		"AI plans Strategic Command once it has Tech Center and economy"
	)
	var ai1 := AiController.new(1)
	var mid := _find_open_center(sim, 5)
	var ew := sim.spawn_unit("ew_truck", 1, mid)
	var geran := sim.spawn_unit("geran", 1, mid + Vector2i(2, 0))
	var cmds1 := ai1.think(sim)
	var ordered_geran := false
	var moved_ew := false
	for c: Command in cmds1:
		if c.type == Command.Type.ATTACK and c.unit_ids.has(geran.id):
			ordered_geran = true
		if (c.type == Command.Type.MOVE or c.type == Command.Type.DEPLOY) and c.unit_ids.has(ew.id):
			moved_ew = true
	check(ordered_geran, "AI sends idle Geran-2 drones at enemy base")
	check(moved_ew, "AI positions and deploys Krasukha EW")
	var ew_stats := Sidebar.format_unit_stats(ew, "russia")
	check(ew_stats.contains("EW Jam"), "unit stats panel displays Krasukha EW jamming info")
	var geran_stats := Sidebar.format_unit_stats(geran, "russia")
	check(geran_stats.contains("Salvo: 5"), "unit stats panel displays Geran-2 salvo size")
