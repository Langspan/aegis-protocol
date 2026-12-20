## Deterministic Campaign (Variant C — Fronts) tests: lockstep hash, SaveStore round-trip,
## front capture at 100%, rail supply %, AI determinism, battle hand-off, and real-input bot.
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"
const SAVE_PATH := "user://test_campaign_save.json"
const CampaignBot := preload("res://tools/campaign_bot.gd")


## Verifies identical commands and seeds produce identical lockstep hashes across two runs.
func test_campaign_lockstep_hash_matches_across_two_runs() -> void:
	var a := CampaignSim.new()
	var b := CampaignSim.new()
	a.setup(707)
	b.setup(707)
	check_eq(a.state_hash(), b.state_hash(), "fresh campaigns with same seed share hash")

	var cmds: Array[CampaignCommand] = [
		CampaignCommand.upgrade_rail("usa", "east_ukraine"),
		CampaignCommand.redeploy("usa", 1, "east_ukraine"),
		CampaignCommand.push_front("usa", "east_ukraine__south_russia"),
		CampaignCommand.end_turn("usa"),
		CampaignCommand.raise_division("usa", "poland_reg", "air_assault"),
		CampaignCommand.push_front("usa", "poland_reg__west_russia"),
		CampaignCommand.end_turn("usa"),
		CampaignCommand.end_turn("usa"),
	]
	for cmd: CampaignCommand in cmds:
		a.issue(cmd)
		b.issue(cmd)
		check_eq(a.state_hash(), b.state_hash(), "lockstep hash matches after cmd %d" % cmd.kind)

	var c := CampaignSim.new()
	c.setup(808)
	for cmd: CampaignCommand in cmds:
		c.issue(cmd)
	check(c.state_hash() != a.state_hash(), "different seed produces a different campaign hash")


## Verifies SaveStore round-trip preserves exact campaign state and RNG continuation.
func test_campaign_save_load_round_trip_through_save_store() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	var sim := CampaignSim.new()
	sim.setup(404)
	sim.issue(CampaignCommand.upgrade_rail("usa", "east_ukraine"))
	sim.issue(CampaignCommand.redeploy("usa", 1, "east_ukraine"))
	sim.issue(CampaignCommand.raise_division("usa", "levant", "air_assault"))
	sim.issue(CampaignCommand.push_front("usa", "levant__west_iran"))
	sim.issue(CampaignCommand.end_turn("usa"))

	check_eq(CampaignSerializer.save_to_store(sim, SAVE_PATH), OK, "campaign saves via SaveStore")
	check(CampaignSerializer.has_saved_campaign(SAVE_PATH), "saved campaign detected")
	var loaded := CampaignSerializer.load_from_store(SAVE_PATH)
	check(loaded != null, "saved campaign loads cleanly")
	check_eq(loaded.state_hash(), sim.state_hash(), "loaded state_hash matches saved state")

	var follow_up := CampaignCommand.push_front("usa", "east_ukraine__south_russia")
	sim.issue(follow_up)
	loaded.issue(follow_up)
	sim.issue(CampaignCommand.end_turn("usa"))
	loaded.issue(CampaignCommand.end_turn("usa"))
	check_eq(
		loaded.state_hash(),
		sim.state_hash(),
		"continued simulation stays lockstep identical after save/load"
	)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))


## Verifies pushing a front to 100% captures the enemy region, moves divisions, and rebuilds fronts.
func test_campaign_front_capture_at_100_transfers_region_and_rebuilds_fronts() -> void:
	var sim := CampaignSim.new()
	sim.setup(303)
	var fid := "east_ukraine__south_russia"
	check_eq(sim.region_team("south_russia"), 1, "Southern Russia starts Red")
	var r1 := sim.issue(CampaignCommand.resolve_battle("usa", fid, true, 100, 10))
	check(bool(r1["ok"]), "first decisive battle succeeds")
	check(bool(r1["captured"]), "pushing 50% + 50% hits 100% and captures Southern Russia")
	check_eq(sim.region_team("south_russia"), 0, "Southern Russia is now owned by Blue coalition")
	check(sim.find_front(fid).is_empty(), "captured border is no longer an opposing front")
	check(
		sim.strength_in("south_russia") > 0,
		"an attacking Blue division advances into the captured region"
	)
	check(
		not sim.find_front("south_russia__west_iran").is_empty(),
		"new active front opens between captured Southern Russia and Western Iran"
	)


## Verifies regional supply % derives deterministically from integer rail capacity vs demand.
func test_campaign_supply_pct_scales_with_rail_capacity_and_upgrades() -> void:
	var sim := CampaignSim.new()
	sim.setup(303)
	var sup0 := sim.region_supply_pct("east_ukraine")
	check_eq(sup0, 67, "East Ukraine (rail 2 * 32 = 64 vs STR 95) computes 67% supply")
	var cash0 := sim.nation_treasury("usa")
	var up := sim.issue(CampaignCommand.upgrade_rail("usa", "east_ukraine"))
	check(bool(up["ok"]), "rail upgrade succeeds")
	check_eq(sim.nation_treasury("usa"), cash0 - CampaignSim.RAIL_UPGRADE_COST, "deducts $200")
	var sup1 := sim.region_supply_pct("east_ukraine")
	check_eq(sup1, 100, "rail cap 4 * 32 = 128 vs STR 95 raises supply to 100%")
	var front := sim.find_front("east_ukraine__south_russia")
	check_eq(int(front["blue_supply"]), 100, "front blue_supply reflects upgraded regional rail")

	sim.issue(CampaignCommand.redeploy("usa", 1, "east_ukraine"))
	var sup2 := sim.region_supply_pct("east_ukraine")
	check(sup2 < 100 and sup2 >= 25, "stacking another division lowers supply % deterministically")


## Verifies AI nations run deterministically: upgrade rail, redeploy reserves, and push fronts.
func test_campaign_ai_turns_are_deterministic_and_take_strategic_actions() -> void:
	var a := CampaignSim.new()
	var b := CampaignSim.new()
	a.setup(515)
	b.setup(515)
	var north_china_div_before := str(a.find_division(12)["region"])
	check_eq(north_china_div_before, "north_china", "CN Northern Group starts in rear North China")

	for _t: int in 3:
		a.issue(CampaignCommand.end_turn("usa"))
		b.issue(CampaignCommand.end_turn("usa"))
	check_eq(a.state_hash(), b.state_hash(), "multi-turn AI execution is strictly deterministic")
	check(
		str(a.find_division(12)["region"]) != "north_china",
		"AI redeploys rear reserve division toward an active front"
	)
	var any_front_moved := false
	for f: Dictionary in a.fronts:
		if int(f["progress"]) != CampaignSim.FRONT_START_PROGRESS:
			any_front_moved = true
			break
	check(any_front_moved, "AI pushes fronts during its turns")


## Verifies battle hand-off builds the right skirmish setup and applies battle results back.
func test_campaign_battle_handoff_setup_and_result_apply() -> void:
	var sim := CampaignSim.new()
	sim.setup(303)
	var eu_setup := CampaignBattle.build_setup(sim, "east_ukraine__south_russia", 0)
	check_eq(str(eu_setup["map_id"]), MapData.MAP_CROSSROADS, "Southern Russia uses Crossroads map")
	check_eq(str(eu_setup["biome"]), "temperate", "Southern Russia uses temperate biome")
	var me_setup := CampaignBattle.build_setup(sim, "levant__west_iran", 0)
	check_eq(str(me_setup["map_id"]), MapData.MAP_RIDGE_LINE, "Western Iran uses Ridge Line map")
	check_eq(str(me_setup["biome"]), "desert", "Western Iran uses desert biome")

	var mech_defs := CampaignBattle.allowed_defs_for_divisions("usa", [{"kind": "mechanized"}])
	var arm_defs := CampaignBattle.allowed_defs_for_divisions("usa", [{"kind": "armored"}])
	var air_defs := CampaignBattle.allowed_defs_for_divisions("usa", [{"kind": "air_assault"}])
	check(mech_defs.has("ifv") and not mech_defs.has("abrams"), "mechanized has IFV, not Abrams")
	check(arm_defs.has("abrams") and not arm_defs.has("f35"), "armored unlocks Abrams, not F-35")
	check(air_defs.has("f35") and air_defs.has("attack_heli"), "air_assault unlocks F-35 & Apache")

	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.call("open_new_campaign", 303)
	var camp_screen: CampaignScreen = main.get("campaign_screen") as CampaignScreen
	var poland_setup := CampaignBattle.build_setup(camp_screen.sim, "poland_reg__west_russia", 0)
	main.call("start_campaign_battle", poland_setup)
	await tree.process_frame

	var game: Game = main.get_node("Game") as Game
	check(game.is_running(), "Fight this battle launches a real Aegis skirmish")
	check_eq(game.biome, "temperate", "battle biome matches region biome")
	check_eq(
		game.sim.players[0].credits,
		int(poland_setup["player_credits"]),
		"starting credits derive from stationed divisions and supply %"
	)
	check(
		not game.sim.players[0].meets_requirements(Rules.get_def("abrams")),
		"Poland mechanized-only force cannot build Abrams until armored support arrives"
	)

	game.sim.winner = 0
	var prog_before := int(camp_screen.sim.find_front("poland_reg__west_russia")["progress"])
	var applied: Dictionary = main.call("finish_campaign_battle") as Dictionary
	check(bool(applied.get("attacker_won", false)), "battle evaluation detects player victory")
	check(camp_screen.visible and not game.is_running(), "returns cleanly to Campaign screen")
	var f_after := camp_screen.sim.find_front("poland_reg__west_russia")
	check(
		f_after.is_empty() or int(f_after["progress"]) > prog_before,
		"winning the battle advances the campaign front"
	)

	main.queue_free()
	await tree.process_frame
	UiTheme.clear_cache()
	ModelLibrary.clear_cache()


## Runs the real-input Campaign bot via Viewport.push_input (start, zoom/pan, rail, push, turn).
func test_campaign_real_input_playthrough_and_map_controls() -> void:
	var runner := CampaignBot.BotRunner.new(tree, "", true)
	var result := await runner.run_all()
	var steps: Array = result["steps"]
	check_eq(steps.size(), 10, "campaign bot executes all 10 real-input steps")
	for s_v: Variant in steps:
		var s := s_v as Dictionary
		check(
			bool(s["ok"]),
			"Campaign Step %d (%s) failed: %s" % [int(s["num"]), str(s["title"]), str(s["detail"])]
		)
	var errs: Array = result["errors"]
	var first_err := str(errs[0]) if not errs.is_empty() else ""
	check(errs.is_empty(), "campaign bot logged %d error(s): %s" % [errs.size(), first_err])
