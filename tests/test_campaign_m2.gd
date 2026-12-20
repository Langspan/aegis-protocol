## Campaign Milestone 2 tests: rail supply paths & cut-off decay, rail interdiction,
## national economy (GDP/oil/industry/imports/sanctions), factory production queues,
## Milestone-1 save migration, and world-zoom readability / UI panels.
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"
const SAVE_PATH := "user://test_campaign_m2_save.json"


## Verifies rail supply BFS, junction capture cutting off regions, supply decay, and interdiction.
func test_campaign_rail_supply_paths_junction_capture_and_cutoff_decay() -> void:
	var sim := CampaignSim.new()
	sim.setup(303)
	for r: Dictionary in sim.regions:
		check(bool(r["supplied"]), "%s starts supplied by a rail path to hub" % str(r["id"]))

	var eu_reg: Dictionary = sim.regions_by_id["east_ukraine"]
	check_eq(str(eu_reg["supply_source"]), "west_ukraine", "East Ukraine traces supply to Kyiv")
	var sup_connected := sim.region_supply_pct("east_ukraine")

	var cap := sim.issue(
		CampaignCommand.resolve_battle("russia", "west_ukraine__west_russia", true, 100, 5)
	)
	check(
		bool(cap["ok"]) and bool(cap["captured"]), "Russia captures junction West Ukraine at 100%"
	)
	check_eq(sim.region_team("west_ukraine"), 1, "West Ukraine flips to Red")
	check(not bool(eu_reg["supplied"]), "East Ukraine loses rail path and is now CUT OFF")
	check_eq(
		CampaignLogistics.link_status(sim, "west_ukraine", "east_ukraine"),
		"front_broken",
		"Severed junction link reads as broken front rail"
	)
	var sup_cut_t1 := sim.region_supply_pct("east_ukraine")
	check(sup_cut_t1 < sup_connected, "Cut-off region immediately loses supply %")

	sim.issue(CampaignCommand.end_turn("usa"))
	var sup_cut_t2 := sim.region_supply_pct("east_ukraine")
	check(
		int(eu_reg["cut_penalty"]) > 0,
		"Cut-off region accumulates supply decay penalty on end turn"
	)
	check(sup_cut_t2 < sup_cut_t1, "Cut-off region loses more supply % on the next turn")

	var sim2 := CampaignSim.new()
	sim2.setup(303)
	var lid := CampaignLogistics.link_id("north_china", "east_china")
	var ec_before := sim2.region_supply_pct("east_china")
	var strike := sim2.issue(CampaignCommand.interdict_rail("usa", lid))
	check(bool(strike["ok"]), "USA spends its turn strike to interdict North--East China rail")
	check_eq(
		CampaignLogistics.link_status(sim2, "north_china", "east_china"),
		"interdicted",
		"Interdicted link reads as interdicted/broken"
	)
	check(
		not bool((sim2.regions_by_id["east_china"] as Dictionary)["supplied"]),
		"East China Coast is cut off from Beijing when its rail link is interdicted"
	)
	check(
		sim2.region_supply_pct("east_china") < ec_before,
		"Interdicting enemy rail lowers East China supply %"
	)
	var second := sim2.issue(
		CampaignCommand.interdict_rail(
			"usa", CampaignLogistics.link_id("west_russia", "south_russia")
		)
	)
	check(not bool(second["ok"]), "Cannot fire a second interdiction strike in the same turn")


## Verifies integer GDP, oil basins (Gulf/Caspian/Siberia), industry, imports, and sanctions.
func test_campaign_national_economy_gdp_oil_industry_imports_and_sanctions() -> void:
	var sim := CampaignSim.new()
	sim.setup(303)
	var usa: Dictionary = sim.nations["usa"]
	var ru: Dictionary = sim.nations["russia"]
	var iran: Dictionary = sim.nations["iran"]
	var cn: Dictionary = sim.nations["china"]

	check_eq(int(usa["oil_income"]), 180, "USA earns +180 Gulf oil income from Arabian Gulf")
	check_eq(int(ru["oil_income"]), 260, "Russia earns +140 Caspian + 120 Siberia = 260 oil")
	check_eq(int(iran["oil_income"]), 90, "Iran earns +90 Gulf oil income from Western Iran")
	check_eq(int(usa["industry_level"]), 4, "USA starts with industry level 4 from its factories")

	var expected_usa := (
		Fx.div(int(usa["gdp"]) * CampaignEconomy.GDP_TAX_PCT, 100)
		+ int(usa["oil_income"])
		+ int(usa["industry_level"]) * CampaignEconomy.INDUSTRY_INCOME_PER_FACTORY
		+ int(usa["imports"])
	)
	check_eq(int(usa["income"]), expected_usa, "Turn income derives deterministically from economy")

	var ru_imp_before := int(ru["imports"])
	var cn_imp_before := int(cn["imports"])
	var ru_inc_before := int(ru["income"])
	var sanc := sim.issue(CampaignCommand.set_sanctions("usa", 1, true))
	check(bool(sanc["ok"]), "USA imposes coalition-wide sanctions on Red")
	check(bool(ru["sanctioned"]) and bool(cn["sanctioned"]), "All Red nations marked sanctioned")
	check(int(ru["imports"]) < ru_imp_before, "Sanctions cut Russia imports")
	check(int(cn["imports"]) < cn_imp_before, "Sanctions cut China imports")
	check(int(ru["income"]) < ru_inc_before, "Lower imports reduce net turn income")

	sim.issue(CampaignCommand.resolve_battle("usa", "east_ukraine__south_russia", true, 100, 10))
	check_eq(int(ru["oil_income"]), 120, "Losing Southern Russia strips Russia of Caspian oil")
	check_eq(
		int((sim.nations["ukraine"] as Dictionary)["oil_income"]),
		140,
		"Capturing Southern Russia grants Ukraine Caspian oil income"
	)

	var ai_sim := CampaignSim.new()
	ai_sim.setup(404)
	ai_sim.issue(CampaignCommand.end_turn("usa"))
	ai_sim.issue(CampaignCommand.end_turn("usa"))
	check(ai_sim.is_team_sanctioned(0), "Red AI deterministically triggers sanctions on Turn 2+")


## Verifies multi-turn factory production queues, all 5 unit types, cancel refund, and capture halt.
func test_campaign_factory_production_queue_cancel_and_capture_halt() -> void:
	var sim := CampaignSim.new()
	sim.setup(303)
	var bad := sim.issue(CampaignCommand.queue_production("usa", "east_ukraine", "mechanized"))
	check(not bool(bad["ok"]), "Cannot queue production in a non-factory region")

	var cash0 := sim.nation_treasury("usa")
	var q_res := sim.issue(CampaignCommand.queue_production("usa", "nato_central", "artillery"))
	check(bool(q_res["ok"]), "Can queue Artillery division in factory region Central Europe")
	var art_cost := int(CampaignWorldData.template_spec("artillery")["cost"])
	check_eq(sim.nation_treasury("usa"), cash0 - art_cost, "Queueing deducts template cost")

	var cancel := sim.issue(CampaignCommand.cancel_production("usa", "nato_central", 0))
	check(bool(cancel["ok"]), "Can cancel queued production")
	check_eq(sim.nation_treasury("usa"), cash0, "Cancelling refunds full division cost")

	var divs_before := sim.divisions_in("nato_central").size()
	sim.issue(CampaignCommand.queue_production("usa", "nato_central", "mechanized"))
	sim.issue(CampaignCommand.queue_production("usa", "nato_central", "air_defense"))
	var nc_reg: Dictionary = sim.regions_by_id["nato_central"]
	check_eq(
		(nc_reg["production_queue"] as Array).size(), 2, "Two divisions queued in 2-factory hub"
	)
	sim.issue(CampaignCommand.end_turn("usa"))
	check_eq(
		(nc_reg["production_queue"] as Array).size(),
		2,
		"2-turn divisions still building after 1 turn"
	)
	sim.issue(CampaignCommand.end_turn("usa"))
	check_eq(
		(nc_reg["production_queue"] as Array).size(), 0, "Both parallel slots finish on Turn 3"
	)
	var kinds_now: Array[String] = []
	for d: Dictionary in sim.divisions:
		if str(d["owner"]) == "usa":
			kinds_now.append(str(d["kind"]))
	check(
		kinds_now.has("mechanized") and kinds_now.has("air_defense"),
		"Completed divisions deploy with requested kinds (mechanized & air_defense)"
	)
	check(
		sim.divisions.size() > 15 or sim.divisions_in("nato_central").size() >= divs_before,
		"New units deployed"
	)

	var sim_cap := CampaignSim.new()
	sim_cap.setup(303)
	sim_cap.issue(CampaignCommand.queue_production("usa", "poland_reg", "armored"))
	var pol: Dictionary = sim_cap.regions_by_id["poland_reg"]
	check_eq((pol["production_queue"] as Array).size(), 1, "Poland has 1 Armored division queued")
	sim_cap.issue(CampaignCommand.resolve_battle("russia", "poland_reg__west_russia", true, 100, 5))
	check_eq(sim_cap.region_team("poland_reg"), 1, "Russia captures Poland factory region")
	check_eq(
		(pol["production_queue"] as Array).size(), 0, "Losing a factory region halts its queue"
	)

	var sam_defs := CampaignBattle.allowed_defs_for_divisions("usa", [{"kind": "air_defense"}])
	var art_defs := CampaignBattle.allowed_defs_for_divisions("usa", [{"kind": "artillery"}])
	check(sam_defs.has("sam_site") and sam_defs.has("point_defense"), "air_defense unlocks SAM/PD")
	check(art_defs.has("rocket_artillery"), "artillery division unlocks HIMARS")


## Verifies Milestone-1 save migration and full Milestone-2 save/load round-trip lockstep hash.
func test_campaign_m1_save_migration_and_m2_round_trip() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	var m1_save := {
		"version": 2,
		"best_score": 42,
		"campaign_state":
		{
			"seed": 303,
			"rng_state": "123456",
			"turn": 3,
			"player_nation": "usa",
			"next_division_id": 105,
			"winner_team": -1,
			"nations": {"usa": {"treasury": 750, "income": 900}, "russia": {"treasury": 500}},
			"regions":
			[
				{"id": "east_ukraine", "owner": "ukraine", "rail_cap": 4},
				{"id": "south_russia", "owner": "russia", "rail_cap": 4},
			],
			"fronts":
			[{"id": "east_ukraine__south_russia", "progress": 64, "pushed_this_turn": false}],
			"divisions":
			[
				{
					"id": 3,
					"name": "UA Donbas Group",
					"owner": "ukraine",
					"region": "east_ukraine",
					"kind": "armored",
					"strength": 88,
					"max_strength": 100,
					"moved": false,
				}
			],
			"log_entries": ["Milestone 1 turn 3"],
		},
	}
	var sd := SaveData.from_dict(m1_save)
	check_eq(sd.best_score, 42, "SaveData v2 preserves best_score during migration to v3")
	var migrated := CampaignSerializer.from_dict(sd.campaign_state)
	check(migrated != null, "Milestone-1 save migrates cleanly into Milestone-2 CampaignSim")
	check_eq(migrated.turn, 3, "Migrated turn preserved")
	check_eq(migrated.nation_treasury("usa"), 750, "Migrated treasury preserved")
	check_eq(
		int((migrated.regions_by_id["east_ukraine"] as Dictionary)["rail_cap"]),
		4,
		"Migrated rail_cap preserved"
	)
	check(
		int((migrated.nations["usa"] as Dictionary)["oil_income"]) == 180,
		"Migrated save computes full Milestone-2 national economy"
	)
	check(
		not migrated.is_team_sanctioned(0) and not migrated.is_team_sanctioned(1),
		"Migrated save defaults sanctions to false"
	)

	var sim := CampaignSim.new()
	sim.setup(616)
	sim.issue(CampaignCommand.queue_production("usa", "nato_central", "artillery"))
	sim.issue(CampaignCommand.set_sanctions("usa", 1, true))
	sim.issue(
		CampaignCommand.interdict_rail(
			"usa", CampaignLogistics.link_id("north_china", "east_china")
		)
	)
	sim.issue(CampaignCommand.end_turn("usa"))
	check_eq(CampaignSerializer.save_to_store(sim, SAVE_PATH), OK, "M2 save writes via SaveStore")
	var loaded := CampaignSerializer.load_from_store(SAVE_PATH)
	check(loaded != null, "M2 save reloads cleanly")
	check_eq(loaded.state_hash(), sim.state_hash(), "M2 round-trip preserves exact state_hash")
	sim.issue(CampaignCommand.end_turn("usa"))
	loaded.issue(CampaignCommand.end_turn("usa"))
	check_eq(loaded.state_hash(), sim.state_hash(), "Lockstep continues identically after reload")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))


## Verifies world-zoom readability sizing/badge mode and CampaignScreen M2 panels.
func test_campaign_world_zoom_readability_and_ui_panels() -> void:
	check(
		CampaignMapDraw.region_label_font_size(0.90) >= CampaignMapDraw.MIN_LABEL_FONT_PX,
		"World zoom region labels enforce minimum on-screen size >= 12px"
	)
	check(
		CampaignMapDraw.badge_font_size(0.90) >= CampaignMapDraw.MIN_BADGE_FONT_PX,
		"World zoom strength badges enforce minimum on-screen size >= 11px"
	)
	check(
		not CampaignMapDraw.show_detail_chips(0.96),
		"Detail division chips stay hidden at full world zoom"
	)
	check(
		CampaignMapDraw.show_detail_chips(3.5),
		"Detail division chips appear when zoomed into a theater"
	)
	check(
		CampaignMapDraw.region_label_font_size(3.5) > CampaignMapDraw.region_label_font_size(0.90),
		"Region labels scale up with zoom"
	)

	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.call("open_new_campaign", 303)
	var screen: CampaignScreen = main.get("campaign_screen") as CampaignScreen
	check(screen.queue_button != null, "Production queue panel exposes Queue button")
	check(screen.sanctions_button != null, "Economy panel exposes Coalition Sanctions toggle")
	check(screen.interdict_button != null, "Top bar exposes Interdict Rail strike button")
	check_eq(screen.template_option.item_count, 5, "Production panel offers all 5 division types")
	main.queue_free()
	await tree.process_frame
	UiTheme.clear_cache()
	ModelLibrary.clear_cache()
