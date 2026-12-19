## Weapon systems, armor penetration, infantry suppression, and the unit stats panel.
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"


func _clear_units(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		if not e.is_building() and e.def.deploys_to == "":
			e.dead = true
	sim.step()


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


func test_tank_mg_kills_infantry_while_main_gun_hits_vehicle() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	var mid := _find_open_center(sim, 6)
	var abrams := sim.spawn_unit("abrams", 0, mid)
	var enemy_tank := sim.spawn_unit("t90m", 1, mid + Vector2i(3, 0))
	var enemy_inf := sim.spawn_unit("rifleman", 1, mid + Vector2i(0, 3))
	var main_hit_tank := false
	var mg_hit_inf := false
	for i: int in 140:
		sim.step()
		for ev: Dictionary in sim.events:
			if ev["type"] != "shot" or int(ev.get("from", -1)) != abrams.id:
				continue
			var weapon_name := str(ev.get("weapon", ""))
			var to_id := int(ev.get("to", -1))
			if weapon_name == "120 mm M256" and to_id == enemy_tank.id:
				main_hit_tank = true
			if weapon_name == "M2 .50 cal" and to_id == enemy_inf.id:
				mg_hit_inf = true
		if main_hit_tank and mg_hit_inf and enemy_inf.dead:
			break
	check(main_hit_tank, "Abrams fired its 120 mm M256 main gun at the enemy tank")
	check(mg_hit_inf, "Abrams fired its M2 .50 cal at the enemy rifle squad")
	check(enemy_inf.dead, "Abrams roof MG killed the enemy infantry squad")
	check(enemy_tank.hp < enemy_tank.def.max_hp, "Abrams main gun damaged the enemy tank")
	for id: String in Rules.all_ids():
		var def := Rules.get_def(id)
		if def.has_weapon():
			check(not def.weapons.is_empty(), "%s has WeaponDef entries" % id)
			for w: WeaponDef in def.weapons:
				check(w.name != "", "%s weapon has a name" % id)


func test_penetration_below_armor_does_little_or_no_damage() -> void:
	check_eq(RulesWeapons.penetration_percent(10, 100), 0, "very low pen bounces off heavy armor")
	check_eq(RulesWeapons.penetration_percent(50, 100), 25, "half pen deals quarter damage")
	check_eq(RulesWeapons.penetration_percent(130, 100), 100, "overmatching pen deals full damage")
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	var mid := _find_open_center(sim, 6)
	var rifles := sim.spawn_unit("rifleman", 0, mid)
	var abrams := sim.spawn_unit("abrams", 1, mid + Vector2i(3, 0))
	var atk := Command.make(Command.Type.ATTACK, 0, [rifles.id])
	atk.target_id = abrams.id
	SimHelpers.issue(sim, atk)
	var rifle_shots := 0
	for i: int in 45:
		sim.step()
		for ev: Dictionary in sim.events:
			if ev["type"] == "shot" and int(ev.get("from", -1)) == rifles.id:
				rifle_shots += 1
	check(rifle_shots > 0, "ordered rifle squad fired at the Abrams")
	check_eq(abrams.hp, abrams.def.max_hp, "rifles could not penetrate Abrams heavy armor")
	rifles.dead = true
	abrams.dead = true
	sim.step()
	var atgm := sim.spawn_unit("rocket_soldier", 0, mid)
	var t90 := sim.spawn_unit("t90m", 1, mid + Vector2i(4, 0))
	var atk_at := Command.make(Command.Type.ATTACK, 0, [atgm.id])
	atk_at.target_id = t90.id
	SimHelpers.issue(sim, atk_at)
	SimHelpers.run(sim, 80)
	check(t90.hp < t90.def.max_hp, "high-pen ATGM penetrates and damages T-90M armor")


func test_suppressed_infantry_moves_slower_fires_slower_and_recovers() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	var mid := _find_open_center(sim, 6)
	var victim := sim.spawn_unit("rifleman", 0, mid)
	var shooter := sim.spawn_unit("scout_car", 1, mid + Vector2i(3, 0))
	var saw_event := false
	for i: int in 60:
		sim.step()
		for ev: Dictionary in sim.events:
			if ev["type"] == "suppressed" and int(ev.get("id", -1)) == victim.id:
				saw_event = true
		if saw_event:
			break
	check(saw_event, "incoming MG fire emitted a suppressed event")
	check(victim.is_suppressed(), "infantry squad is pinned above the suppression threshold")
	shooter.dead = true
	sim.step()
	var pinned := sim.spawn_unit("rifleman", 0, mid + Vector2i(-4, -2))
	var fresh := sim.spawn_unit("rifleman", 0, mid + Vector2i(-4, 2))
	pinned.suppression = Entity.SUPPRESSION_MAX
	var start_pinned := pinned.pos
	var start_fresh := fresh.pos
	SimHelpers.issue(sim, Command.make(Command.Type.MOVE, 0, [pinned.id], mid + Vector2i(5, -2)))
	SimHelpers.issue(sim, Command.make(Command.Type.MOVE, 0, [fresh.id], mid + Vector2i(5, 2)))
	SimHelpers.run(sim, 35)
	var dist_pinned := Fx.dist(start_pinned, pinned.pos)
	var dist_fresh := Fx.dist(start_fresh, fresh.pos)
	check(
		dist_pinned * 100 < dist_fresh * 65,
		"pinned squad moved about half as far (%d vs %d)" % [dist_pinned, dist_fresh]
	)
	pinned.dead = true
	fresh.dead = true
	victim.dead = true
	sim.step()
	var slow_a := sim.spawn_unit("rifleman", 0, mid + Vector2i(-3, -2))
	var norm_b := sim.spawn_unit("rifleman", 0, mid + Vector2i(-3, 2))
	var dummy_a := sim.spawn_unit("engineer", 1, mid + Vector2i(0, -2))
	var dummy_b := sim.spawn_unit("engineer", 1, mid + Vector2i(0, 2))
	dummy_a.hp = 500
	dummy_b.hp = 500
	var shots_pinned := 0
	var shots_normal := 0
	for i: int in 80:
		slow_a.suppression = Entity.SUPPRESSION_MAX
		sim.step()
		for ev: Dictionary in sim.events:
			if ev["type"] == "shot":
				var from_id := int(ev.get("from", -1))
				if from_id == slow_a.id:
					shots_pinned += 1
				elif from_id == norm_b.id:
					shots_normal += 1
	check(
		shots_pinned < shots_normal,
		"pinned squad fires less often (%d vs %d shots)" % [shots_pinned, shots_normal]
	)
	dummy_a.dead = true
	dummy_b.dead = true
	norm_b.dead = true
	sim.step()
	SimHelpers.run(sim, 120)
	check(not slow_a.is_suppressed(), "suppression decays back below threshold out of fire")


func test_unit_stats_panel_lists_stats_and_weapons() -> void:
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.start("usa", 7, 5, false)
	var game: Game = main.get_node("Game")
	var sidebar: Sidebar = main.get_node("UI/Sidebar")
	var input: PlayerInput = main.get_node("UI/PlayerInput")
	var abrams := game.sim.spawn_unit("abrams", 0, Vector2i(20, 20))
	input.selected = [abrams.id]
	input.selection_changed.emit(input.selected)
	var text := sidebar.info_text()
	check(text.contains("Cost $800"), "panel shows unit cost")
	check(text.contains("Armor 100"), "panel shows armor value")
	check(text.contains("Sight 5"), "panel shows sight")
	check(text.contains("Speed 115"), "panel shows speed")
	check(text.contains("120 mm M256"), "panel lists Abrams main gun")
	check(text.contains("M2 .50 cal"), "panel lists Abrams roof MG")
	check(text.contains("Pen 130") and text.contains("Rng 5.0"), "panel shows pen and range")
	check(text.contains("/s"), "panel shows weapon fire rate")
	var bmp := game.sim.spawn_unit("ifv", 1, Vector2i(25, 25))
	input.selected = [bmp.id]
	input.selection_changed.emit(input.selected)
	var ru_text := sidebar.info_text()
	check(ru_text.contains("2A42 30 mm"), "panel uses Russian autocannon name for BMP-3")
	check(ru_text.contains("PKT 7.62 mm"), "panel lists BMP-3 coaxial MG")
	check(ru_text.contains("9M117 Bastion ATGM"), "panel lists BMP-3 ATGM")
	var squad := game.sim.spawn_unit("rifleman", 0, Vector2i(22, 22))
	squad.suppression = Entity.SUPPRESSION_MAX
	input.selected = [squad.id]
	input.selection_changed.emit(input.selected)
	check(sidebar.info_text().contains("PINNED"), "panel shows PINNED when infantry is suppressed")
	main.queue_free()
	await tree.process_frame
	ModelLibrary.clear_cache()
