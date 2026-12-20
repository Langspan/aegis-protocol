## Tests for data-driven unit rosters, Iran faction, and campaign national variants.
extends TestCase

## Golden stat vectors for all 44 pre-refactor USA/Russia/shared defs:
## [cost, build_ticks, max_hp, armor, armor_val, speed, sight, w_cnt, dmg, pen, rng, rel, splash]
const GOLDEN_BASE_STATS := {
	"aa_soldier": [400, 105, 45, 0, 0, 55, 7, 1, 70, 90, 7000, 40, 0],
	"abrams": [800, 150, 500, 2, 100, 115, 5, 2, 62, 130, 5000, 20, 0],
	"airfield": [1500, 225, 900, 3, 35, 0, 7, 0, 0, 0, 0, 0, 0],
	"attack_heli": [1100, 180, 260, 4, 20, 170, 8, 2, 95, 150, 5000, 18, 0],
	"b2": [0, 1, 550, 4, 25, 360, 10, 1, 360, 140, 1000, 1, 2800],
	"barracks": [400, 150, 500, 3, 35, 0, 6, 0, 0, 0, 0, 0, 0],
	"bunker": [750, 150, 850, 3, 75, 0, 9, 2, 95, 150, 7500, 25, 0],
	"construction_yard": [0, 0, 1500, 3, 45, 0, 9, 0, 0, 0, 0, 0, 0],
	"delta": [1000, 180, 90, 0, 5, 75, 7, 1, 9, 16, 5000, 10, 0],
	"engineer": [500, 105, 25, 0, 0, 55, 5, 0, 0, 0, 0, 0, 0],
	"ew_truck": [1100, 180, 320, 1, 25, 95, 8, 0, 0, 0, 0, 0, 0],
	"f35": [1650, 210, 260, 4, 10, 420, 8, 1, 220, 120, 1000, 1, 1500],
	"geran": [550, 150, 30, 4, 0, 115, 7, 1, 115, 85, 650, 15, 1400],
	"guard_turret": [550, 120, 500, 3, 60, 0, 8, 2, 40, 110, 6000, 20, 0],
	"helipad": [1000, 180, 700, 3, 35, 0, 6, 0, 0, 0, 0, 0, 0],
	"howitzer": [1150, 210, 340, 1, 30, 75, 7, 1, 140, 80, 15000, 80, 2000],
	"ifv": [550, 105, 300, 1, 45, 135, 6, 3, 9, 55, 5000, 12, 0],
	"mcv": [2000, 270, 700, 2, 60, 65, 6, 0, 0, 0, 0, 0, 0],
	"mshorad": [650, 120, 290, 1, 35, 120, 8, 2, 8, 45, 7000, 10, 0],
	"oil_derrick": [0, 0, 900, 3, 50, 0, 6, 0, 0, 0, 0, 0, 0],
	"pantsir": [650, 120, 320, 1, 30, 105, 8, 2, 8, 45, 6500, 10, 0],
	"point_defense": [500, 105, 450, 3, 60, 0, 8, 1, 12, 45, 7000, 8, 0],
	"power_plant": [300, 120, 400, 3, 35, 0, 6, 0, 0, 0, 0, 0, 0],
	"radar": [1000, 180, 600, 3, 35, 0, 12, 0, 0, 0, 0, 0, 0],
	"reaper": [600, 120, 140, 4, 5, 190, 9, 1, 22, 130, 4000, 18, 0],
	"refinery": [2000, 270, 900, 3, 35, 0, 6, 0, 0, 0, 0, 0, 0],
	"repair_depot": [1000, 180, 800, 3, 35, 0, 6, 0, 0, 0, 0, 0, 0],
	"rifleman": [100, 60, 50, 0, 0, 55, 6, 2, 4, 12, 4500, 12, 0],
	"rocket_artillery": [1200, 210, 240, 1, 15, 105, 7, 1, 130, 85, 16000, 75, 1600],
	"rocket_soldier": [300, 90, 45, 0, 0, 55, 6, 2, 55, 145, 5500, 30, 0],
	"sam_site": [1200, 180, 650, 3, 60, 0, 14, 1, 110, 140, 14000, 28, 0],
	"scout_car": [400, 75, 220, 1, 25, 160, 9, 1, 7, 28, 4500, 10, 0],
	"sniper": [500, 120, 40, 0, 0, 50, 10, 1, 35, 22, 9500, 28, 0],
	"spetsnaz": [1000, 180, 90, 0, 5, 75, 7, 1, 7, 18, 4500, 10, 0],
	"strategic_ru": [3500, 420, 1100, 3, 50, 0, 8, 0, 0, 0, 0, 0, 0],
	"strategic_us": [3500, 420, 1100, 3, 50, 0, 8, 0, 0, 0, 0, 0, 0],
	"su34": [1550, 210, 400, 4, 25, 360, 7, 1, 160, 115, 1000, 1, 1500],
	"t90m": [1000, 180, 620, 2, 115, 80, 5, 2, 84, 135, 5000, 30, 0],
	"tanker": [1400, 180, 600, 2, 35, 80, 5, 0, 0, 0, 0, 0, 0],
	"tech_center": [2000, 270, 800, 3, 35, 0, 6, 0, 0, 0, 0, 0, 0],
	"tos1": [1350, 225, 440, 2, 80, 70, 7, 1, 175, 65, 8000, 90, 3000],
	"transport_heli": [800, 150, 300, 4, 15, 180, 7, 0, 0, 0, 0, 0, 0],
	"wall": [50, 15, 250, 3, 55, 0, 2, 0, 0, 0, 0, 0, 0],
	"war_factory": [2000, 270, 1000, 3, 35, 0, 6, 0, 0, 0, 0, 0, 0],
}
const GOLDEN_LOCKSTEP_HASH_SEED11_1500 := 3378458622


## Verifies every pre-refactor unit and building loads from data/units/*.json with identical stats.
func test_data_driven_roster_matches_golden_baseline() -> void:
	var res := Rules.reload_data()
	check(bool(res["ok"]), "default unit data files load cleanly: %s" % str(res["error"]))
	for id: String in GOLDEN_BASE_STATS:
		var def := Rules.get_def(id)
		check(def != null, "golden def '%s' exists" % id)
		if def == null:
			continue
		var w0: WeaponDef = def.weapons[0] if not def.weapons.is_empty() else null
		var actual := [
			def.cost,
			def.build_ticks,
			def.max_hp,
			int(def.armor),
			def.armor_value,
			def.speed,
			def.sight,
			def.weapons.size(),
			w0.damage if w0 != null else 0,
			w0.penetration if w0 != null else 0,
			w0.weapon_range if w0 != null else 0,
			w0.reload_ticks if w0 != null else 0,
			w0.splash if w0 != null else 0,
		]
		check_eq(actual, GOLDEN_BASE_STATS[id], "golden stats for '%s'" % id)
	check_eq(Rules.get_def("geran").batch_size, 5, "Geran-2 batch_size preserved")
	check(Rules.get_def("geran").is_kamikaze, "Geran-2 is_kamikaze preserved")
	check_eq(Rules.get_def("ew_truck").ew_radius, 12000, "Krasukha EW radius preserved")
	check_eq(Rules.get_def("ifv").carry_capacity, 1, "IFV carry_capacity preserved")
	check_eq(Rules.get_def("f35").stealth, true, "F-35A stealth preserved")
	check_eq(Rules.get_def("b2").is_super_bomber, true, "B-2 is_super_bomber preserved")
	check_eq(
		Rules.get_def("oil_derrick").income_amount,
		SimDerricks.INCOME_AMOUNT,
		"Oil Derrick income_amount preserved"
	)
	check_eq(Rules.get_def("rifleman").name_for("usa"), "Rifle Squad (M4)", "US rifle name")
	check_eq(
		Rules.get_def("rifleman").name_for("russia"),
		"Motor Rifle Squad (AK-12)",
		"Russia rifle name"
	)


## Verifies the fixed-seed USA vs Russia lockstep hash is bit-for-bit unchanged after data move.
func test_data_driven_roster_preserves_lockstep_hash() -> void:
	var sim := SimHelpers.new_match(11, [true, true])
	SimHelpers.run(sim, 1500)
	check_eq(
		sim.state_hash(),
		GOLDEN_LOCKSTEP_HASH_SEED11_1500,
		"seed 11 1500-tick USA vs Russia lockstep hash unchanged"
	)


## Verifies malformed or invalid unit data files fail cleanly with clear diagnostic messages.
func test_bad_unit_data_file_fails_with_clear_message() -> void:
	var missing := RulesLoader.load_files(["res://data/units/does_not_exist.json"])
	check(not bool(missing["ok"]), "missing file fails")
	check(
		str(missing["error"]).contains("not found"),
		"missing file error mentions not found: %s" % str(missing["error"])
	)

	var bad_json := RulesLoader.load_from_json("{not valid json", "broken.json")
	check(not bool(bad_json["ok"]), "invalid JSON fails")
	check(
		str(bad_json["error"]).contains("Invalid JSON"),
		"invalid JSON error is clear: %s" % str(bad_json["error"])
	)

	var no_units := RulesLoader.load_from_json('{"faction": "test"}', "empty.json")
	check(not bool(no_units["ok"]), "missing units array fails")
	check(
		str(no_units["error"]).contains("units"),
		"missing units error names 'units': %s" % str(no_units["error"])
	)

	var frac_stat := RulesLoader.load_from_json(
		'{"units": [{"id": "bad_tank", "display_name": "Bad", "max_hp": 500, "cost": 12.5}]}',
		"float.json"
	)
	check(not bool(frac_stat["ok"]), "fractional non-integer stat fails")
	check(
		str(frac_stat["error"]).contains("whole integer"),
		"float stat error explains integer requirement: %s" % str(frac_stat["error"])
	)

	var bad_enum := RulesLoader.load_from_json(
		'{"units": [{"id": "bad_enum", "display_name": "Bad", "max_hp": 100, "armor": "mithril"}]}',
		"enum.json"
	)
	check(not bool(bad_enum["ok"]), "unknown armor enum fails")
	check(
		str(bad_enum["error"]).contains("unknown armor"),
		"unknown enum error names bad field: %s" % str(bad_enum["error"])
	)

	var bad_ext := RulesLoader.load_from_json(
		'{"units": [{"id": "orphan", "extends": "no_such_unit"}]}', "ext.json"
	)
	check(not bool(bad_ext["ok"]), "unknown extends target fails")
	check(
		str(bad_ext["error"]).contains("extends unknown def"),
		"unknown extends error is clear: %s" % str(bad_ext["error"])
	)


## Verifies Iran's asymmetric roster, mechanics, powers, StartMenu entry, models, and AI play.
func test_iran_roster_loads_plays_and_builds_all_models() -> void:
	check(Rules.FACTIONS.has("iran"), "Iran is a skirmish faction in Rules.FACTIONS")
	check_eq(Rules.faction_name("iran"), "Iran", "Iran display name")
	var iran_ids: Array[String] = [
		"basij_militia",
		"irgc_infantry",
		"toophan_team",
		"quds_commando",
		"zu23_technical",
		"boragh_ifv",
		"zulfiqar",
		"karrar",
		"fajr5",
		"fateh110",
		"shahed136",
		"mohajer6",
		"ababil3",
		"kowsar",
		"bavar373",
		"strategic_ir",
	]
	for did: String in iran_ids:
		var def := Rules.get_def(did)
		check(def != null, "Iran def '%s' loaded" % did)
		if def == null:
			continue
		check_eq(def.faction, "iran", "'%s' belongs to Iran" % did)
		var model := ModelLibrary.build(def, "iran")
		check(model != null and model.get_child_count() > 0, "'%s' builds a 3D model" % did)
		model.free()
		check(UiTheme.icon_for_def(did, "iran") != null, "'%s' resolves a portrait icon" % did)

	check_eq(Rules.get_def("shahed136").batch_size, 6, "Shahed-136 launches in swarms of 6")
	check(Rules.get_def("shahed136").is_kamikaze, "Shahed-136 is kamikaze")
	check(Rules.get_def("fateh110").min_range > 0, "Fateh-110 TEL has ballistic min range")
	check(Rules.get_def("bavar373").hits_air, "Bavar-373 hits air")
	check(Rules.get_def("zu23_technical").hits_air, "ZU-23 technical hits air and ground")
	check_eq(Rules.get_def("boragh_ifv").carry_capacity, 1, "Boragh IFV carries one squad")

	var sim := Sim.new()
	sim.setup(7, ["iran", "usa"], [false, false])
	SimHelpers.deploy_mcv(sim, 0)
	var ai := AiController.new(0)
	for b_id: String in [
		"power_plant",
		"power_plant",
		"power_plant",
		"refinery",
		"war_factory",
		"radar",
		"tech_center",
		"bavar373",
	]:
		sim.spawn_building(b_id, 0, ai.find_spot(sim, Rules.get_def(b_id)))
		SimEconomy.refresh_owned(sim)
	var wf := SimHelpers.first_building(sim, 0, "war_factory")
	var q_cmd := Command.make(Command.Type.QUEUE, 0)
	q_cmd.def_id = "shahed136"
	SimHelpers.issue(sim, q_cmd)
	SimHelpers.run(sim, 200)
	var shaheds := 0
	for u: Entity in sim.units_of(0):
		if u.def.id == "shahed136":
			shaheds += 1
	check_eq(shaheds, 6, "War Factory spawns 6 Shahed-136 drones per build")
	check(wf != null, "Iran War Factory built")
	var bavar_cell := SimHelpers.first_building(sim, 0, "bavar373").cell
	var jet := sim.spawn_unit("f35", 1, bavar_cell + Vector2i(0, 4))
	jet.air_state = Entity.AirState.PASS
	jet.work_ticks = 999
	jet.facing = Vector2i.ZERO
	SimHelpers.run(sim, 80)
	check(jet.hp < jet.def.max_hp, "Bavar-373 SAM hits enemy stealth jet")

	SimHelpers.run(sim, RulesStrikes.SUPPORT_COOLDOWN + 5)
	check(SimStrikes.is_ready(sim, 0, "qiam_strike"), "Iran Qiam-1 Strike recharges with Radar")
	var strike_cmd := Command.make(Command.Type.STRIKE, 0, [], sim.players[1].start_cell)
	strike_cmd.def_id = "qiam_strike"
	SimHelpers.issue(sim, strike_cmd)
	check(not sim.strikes.is_empty(), "Qiam-1 Strike spawns incoming missile")

	var ai_sim := Sim.new()
	ai_sim.tuning.ai_aggression = 10
	ai_sim.setup(5, ["usa", "iran"], [false, true])
	SimHelpers.deploy_mcv(ai_sim, 0)
	SimHelpers.run(ai_sim, 9000)
	check_eq(ai_sim.winner, 1, "Iran AI beats a passive US player cleanly")

	var menu := StartMenu.new()
	tree.root.add_child(menu)
	await tree.process_frame
	menu.select_faction("iran")
	check_eq(menu.selected_faction(), "iran", "StartMenu faction picker selects Iran")
	menu.queue_free()
	await tree.process_frame
	ModelLibrary.clear_cache()
	UiTheme.clear_cache()


## Verifies Poland, Ukraine and China data-only variants, unit totals, and campaign battle rosters.
func test_national_variants_poland_ukraine_china_and_campaign_rosters() -> void:
	var total := Rules.all_ids().size()
	check(total >= 70 and total <= 95, "Step 1 total unit/building count in 70-95 (got %d)" % total)

	var variant_checks := {
		"poland":
		[
			"k2pl",
			"leopard_2pl",
			"krab",
			"homar_k",
			"piorun_team",
			"borsuk",
			"rosomak",
			"grot_squad"
		],
		"ukraine":
		["bohdana", "stugna_team", "btr4", "t84_oplot", "kozak", "baba_yaga", "fpv_swarm"],
		"china":
		[
			"type99a",
			"pcl181",
			"hq9",
			"wing_loong",
			"j20",
			"zbd04a",
			"pgz09",
			"phl16",
			"dongfeng_mengshi",
		],
	}
	for nation: String in variant_checks:
		var list: Array = variant_checks[nation]
		for did_v: Variant in list:
			var did := str(did_v)
			var def := Rules.get_def(did)
			check(def != null, "%s variant '%s' loaded" % [nation, did])
			if def == null:
				continue
			check(Rules.faction_allows(nation, def), "%s can build '%s'" % [nation, did])
			check(
				not Rules.faction_allows("usa", def),
				"USA cannot build %s variant '%s'" % [nation, did]
			)
			var model := ModelLibrary.build(def, nation)
			check(model != null and model.get_child_count() > 0, "'%s' builds a 3D model" % did)
			model.free()
			check(UiTheme.icon_for_def(did, nation) != null, "'%s' resolves an icon" % did)

	check(not Rules.faction_allows("poland", Rules.get_def("abrams")), "Poland replaces Abrams")
	check(Rules.faction_allows("poland", Rules.get_def("f35")), "Poland inherits US F-35")
	check(not Rules.faction_allows("ukraine", Rules.get_def("ifv")), "Ukraine replaces generic IFV")
	check(not Rules.faction_allows("china", Rules.get_def("t90m")), "China replaces T-90M")
	check(Rules.faction_allows("china", Rules.get_def("ew_truck")), "China inherits Krasukha EW")

	var camp := CampaignSim.new()
	camp.setup(303)
	var iran_front := CampaignBattle.build_setup(camp, "levant__west_iran", 0)
	check_eq(str(iran_front["player_faction"]), "usa", "Levant attacker is USA")
	check_eq(str(iran_front["enemy_faction"]), "iran", "Western Iran defender uses Iran roster")
	check(
		(iran_front["enemy_allowed_defs"] as Array).has("irgc_infantry"),
		"Iran defender battle allowlist includes IRGC infantry"
	)

	var ua_front := CampaignBattle.build_setup(camp, "east_ukraine__south_russia", 0)
	check_eq(str(ua_front["player_faction"]), "ukraine", "East Ukraine uses Ukraine roster")
	check_eq(str(ua_front["enemy_faction"]), "russia", "South Russia uses Russia roster")
	check(
		(ua_front["player_allowed_defs"] as Array).has("bohdana"),
		"Ukrainian armored force unlocks 2S22 Bohdana"
	)

	var cn_front := CampaignBattle.build_setup(camp, "taiwan_strait__east_china", 0)
	check_eq(str(cn_front["enemy_faction"]), "china", "East China defender uses China roster")
	var cn_defs: Array = cn_front["enemy_allowed_defs"] as Array
	check(
		cn_defs.has("type99a") and cn_defs.has("hq9") and cn_defs.has("j20"),
		"China air_assault unlocks Type 99A, HQ-9, J-20"
	)

	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.call("open_new_campaign", 303)
	main.call("start_campaign_battle", cn_front)
	await tree.process_frame
	var game := main.get_node("Game") as Game
	check_eq(game.sim.players[1].faction, "china", "Campaign battle spawns China as enemy faction")
	main.queue_free()
	await tree.process_frame
	ModelLibrary.clear_cache()
	UiTheme.clear_cache()


## Slow AI-vs-AI balance sweep: Iran vs US and Iran vs Russia, 3 seeds each, 0 stalemates, both win.
func test_iran_vs_us_and_russia_balance_no_stalemates() -> void:
	for opp: String in ["usa", "russia"]:
		var iran_wins := 0
		var opp_wins := 0
		for map_seed: int in [1, 2, 3]:
			var sim := Sim.new()
			sim.tuning.ai_aggression = 5
			sim.setup(map_seed, ["iran", opp], [true, true])
			while sim.winner < 0 and sim.tick < 27000:
				sim.step()
			check(
				sim.winner >= 0,
				(
					"Iran vs %s seed %d finished without stalemate (tick %d)"
					% [opp, map_seed, sim.tick]
				)
			)
			if sim.winner == 0:
				iran_wins += 1
			elif sim.winner == 1:
				opp_wins += 1
		check(iran_wins >= 1, "Iran wins at least once vs %s (%d-%d)" % [opp, iran_wins, opp_wins])
		check(opp_wins >= 1, "%s wins at least once vs Iran (%d-%d)" % [opp, opp_wins, iran_wins])
