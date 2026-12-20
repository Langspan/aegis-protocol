## Campaign Milestone 3 (Diplomacy) tests: pair relations & states, neutral actors,
## bilateral sanctions tied to economy, alliance flow, allied reinforcements, ceasefires,
## escalation ladder (0-5) with AI de-escalation & shared nuclear loss, AI determinism,
## and Milestone-2 save migration / Milestone-3 round-trip.
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"
const SAVE_PATH := "user://test_campaign_m3_save.json"


## Verifies pair relations (-100..100), state thresholds, neutral actors, improve & sanctions.
func test_campaign_diplomacy_relations_states_and_neutral_actors() -> void:
	var sim := CampaignSim.new()
	sim.setup(303)
	check_eq(
		CampaignDiplomacy.pair_state(sim, "usa", "poland"),
		"allied",
		"Coalition partners start allied"
	)
	check_eq(
		CampaignDiplomacy.pair_state(sim, "usa", "russia"),
		"at_war",
		"Opposing coalitions start at war"
	)
	for nid: String in ["turkey", "saudi_arabia", "india", "kazakhstan"]:
		check(sim.nations.has(nid), "Neutral actor %s exists" % nid)
		check_eq(sim.nation_team(nid), -1, "%s starts unaligned (team -1)" % nid)
		check_eq(
			CampaignDiplomacy.pair_state(sim, "usa", nid),
			"neutral",
			"%s starts neutral toward USA" % nid
		)

	check_eq(CampaignDiplomacy.relation_state(70), "allied", ">=60 maps to allied")
	check_eq(CampaignDiplomacy.relation_state(30), "friendly", "25..59 maps to friendly")
	check_eq(CampaignDiplomacy.relation_state(0), "neutral", "-24..24 maps to neutral")
	check_eq(CampaignDiplomacy.relation_state(-40), "hostile", "-59..-25 maps to hostile")
	check_eq(CampaignDiplomacy.relation_state(-80), "at_war", "<=-60 maps to at_war")

	var rel0 := CampaignDiplomacy.get_relation(sim, "usa", "turkey")
	var cash0 := sim.nation_treasury("usa")
	var inf0 := sim.nation_influence("usa")
	var imp := sim.issue(CampaignCommand.improve_relations("usa", "turkey"))
	check(bool(imp["ok"]), "Improve relations with Turkey succeeds")
	check_eq(
		CampaignDiplomacy.get_relation(sim, "usa", "turkey"),
		rel0 + CampaignDiplomacy.IMPROVE_DELTA,
		"Relation score increases by +25"
	)
	check_eq(
		CampaignDiplomacy.pair_state(sim, "usa", "turkey"),
		"friendly",
		"Turkey transitions from neutral to friendly"
	)
	check_eq(
		sim.nation_treasury("usa"),
		cash0 - CampaignDiplomacy.IMPROVE_COST_CASH,
		"Improve relations deducts cash"
	)
	check_eq(
		sim.nation_influence("usa"),
		inf0 - CampaignDiplomacy.IMPROVE_COST_INF,
		"Improve relations deducts influence"
	)
	var dup := sim.issue(CampaignCommand.improve_relations("usa", "turkey"))
	check(not bool(dup["ok"]), "Cannot improve relations with the same target twice in one turn")

	var kz_imp0 := int((sim.nations["kazakhstan"] as Dictionary)["imports"])
	var kz_rel0 := CampaignDiplomacy.get_relation(sim, "usa", "kazakhstan")
	var sanc_on := sim.issue(CampaignCommand.sanction_nation("usa", "kazakhstan", true))
	check(bool(sanc_on["ok"]), "Bilateral sanctions on Kazakhstan succeed")
	check(
		bool((sim.nations["kazakhstan"] as Dictionary)["sanctioned"]),
		"Target nation marked sanctioned in CampaignEconomy"
	)
	check(
		int((sim.nations["kazakhstan"] as Dictionary)["imports"]) < kz_imp0,
		"Bilateral sanctions cut target nation imports in CampaignEconomy"
	)
	check_eq(
		CampaignDiplomacy.get_relation(sim, "usa", "kazakhstan"),
		kz_rel0 + CampaignDiplomacy.SANCTION_REL_DELTA,
		"Imposing sanctions lowers relation by -20"
	)
	var sanc_off := sim.issue(CampaignCommand.sanction_nation("usa", "kazakhstan", false))
	check(bool(sanc_off["ok"]), "Lifting sanctions succeeds")
	check_eq(
		int((sim.nations["kazakhstan"] as Dictionary)["imports"]),
		kz_imp0,
		"Lifting sanctions restores target imports"
	)
	check(
		(
			CampaignDiplomacy.get_relation(sim, "usa", "kazakhstan")
			> kz_rel0 + CampaignDiplomacy.SANCTION_REL_DELTA
		),
		"Lifting sanctions improves relations"
	)


## Verifies courting a neutral into an alliance, allied reinforcements arrival, and front ceasefire.
func test_campaign_diplomacy_alliance_flow_and_allied_reinforcements() -> void:
	var sim := CampaignSim.new()
	sim.setup(303)
	var early_eval := CampaignDiplomacyActions.evaluate_alliance_offer(sim, "usa", "turkey")
	check(not bool(early_eval["accepted"]), "Turkey will not ally on Turn 1 at +15 relation")

	sim.issue(CampaignCommand.improve_relations("usa", "turkey"))
	sim.issue(CampaignCommand.end_turn("usa"))
	sim.issue(CampaignCommand.improve_relations("usa", "turkey"))
	var ready_eval := CampaignDiplomacyActions.evaluate_alliance_offer(sim, "usa", "turkey")
	check(bool(ready_eval["accepted"]), "After courting, Turkey accepts Blue alliance")
	var ally_res := sim.issue(CampaignCommand.offer_alliance("usa", "turkey"))
	check(bool(ally_res["ok"]) and bool(ally_res["accepted"]), "Alliance offer accepted")
	check_eq(sim.nation_team("turkey"), 0, "Turkey joins Blue coalition (team 0)")
	check_eq(CampaignDiplomacy.pair_state(sim, "usa", "turkey"), "allied", "USA-Turkey allied")
	check_eq(
		CampaignDiplomacy.pair_state(sim, "russia", "turkey"), "at_war", "Russia-Turkey at war"
	)

	var divs_before := sim.divisions.size()
	var target_reg := CampaignDiplomacyActions.best_reinforcement_region(sim, "turkey", 0)
	var str_before := sim.strength_in(target_reg)
	var reinf := sim.issue(CampaignCommand.request_reinforcements("usa", "turkey", target_reg))
	check(bool(reinf["ok"]), "Request allied reinforcements from Turkey succeeds")
	check_eq(sim.divisions.size(), divs_before + 1, "Allied reinforcement division spawned")
	check(sim.strength_in(target_reg) > str_before, "Reinforcement adds strength to shared front")
	var div := sim.find_division(int(reinf["division_id"]))
	check_eq(str(div["owner"]), "turkey", "Reinforcement division belongs to allied Turkey")
	check_eq(str(div["region"]), target_reg, "Reinforcement deploys on the requested theater front")
	var cd_block := sim.issue(CampaignCommand.request_reinforcements("usa", "turkey", target_reg))
	check(not bool(cd_block["ok"]), "Reinforcement cooldown blocks immediate second call")

	sim.issue(CampaignCommand.end_turn("usa"))
	var fid := "levant__west_iran"
	if sim.find_front(fid).is_empty():
		fid = str(sim.fronts[0]["id"])
	sim.escalation = 3
	var cf := sim.issue(CampaignCommand.offer_ceasefire("usa", fid))
	check(bool(cf["ok"]) and bool(cf["accepted"]), "Ceasefire offer accepted on pressured front")
	check(CampaignDiplomacy.ceasefire_turns_left(sim, fid) > 0, "Front enters 2-turn ceasefire")
	check_eq(sim.escalation, 2, "Signing a ceasefire lowers escalation by 1")
	var blocked := sim.issue(CampaignCommand.push_front("usa", fid))
	check(not bool(blocked["ok"]), "Cannot push a front during active ceasefire")


## Verifies escalation triggers (superweapon battle, capital, homeland strike), AI de-escalation,
## and shared nuclear defeat at level 5 (including UI banner).
func test_campaign_escalation_ladder_triggers_ai_deescalation_and_nuclear_loss() -> void:
	var sim := CampaignSim.new()
	sim.setup(303)
	check_eq(sim.escalation, 2, "Campaign starts at Escalation Lv 2 (Limited War)")

	var battle_sim := Sim.new()
	battle_sim.setup(91, ["usa", "russia"], [false, true])
	battle_sim.players[0].superweapons_used = 1
	battle_sim.winner = 0
	var setup := CampaignBattle.build_setup(sim, "east_ukraine__south_russia", 0)
	var bres := CampaignBattle.evaluate_battle_result(battle_sim, 0, setup)
	check_eq(int(bres["superweapons_used"]), 1, "Battle evaluation captures superweapon usage")
	CampaignBattle.apply_result(sim, bres)
	check_eq(sim.escalation, 3, "Superweapon battle raises escalation from Lv 2 to Lv 3")

	var strike := sim.issue(
		CampaignCommand.interdict_rail(
			"usa", CampaignLogistics.link_id("north_china", "east_china")
		)
	)
	check(bool(strike["ok"]), "Homeland capital rail strike executes")
	check_eq(sim.escalation, 4, "Homeland strike raises escalation from Lv 3 to Lv 4 (Total War)")

	var ai_sim := CampaignSim.new()
	ai_sim.setup(404)
	ai_sim.escalation = 4
	ai_sim.issue(CampaignCommand.end_turn("usa"))
	check(
		ai_sim.escalation <= 3 and ai_sim.winner_team == -1,
		"AI actively de-escalates near Level 5 to avoid mutual nuclear defeat"
	)

	var cap := sim.issue(
		CampaignCommand.resolve_battle("russia", "west_ukraine__west_russia", true, 100, 5, 0)
	)
	check(bool(cap["ok"]) and bool(cap["captured"]), "Capturing West Ukraine capital triggers Lv 5")
	check_eq(sim.escalation, 5, "Escalation reaches Lv 5 (Nuclear Threshold)")
	check_eq(
		sim.winner_team,
		CampaignSim.OUTCOME_SHARED_LOSS,
		"At Escalation 5 both nuclear powers lose (shared defeat)"
	)
	var blocked := sim.issue(CampaignCommand.upgrade_rail("usa", "nato_central"))
	check(not bool(blocked["ok"]), "Commands are locked after mutual nuclear defeat")

	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.call("open_new_campaign", 303)
	var screen: CampaignScreen = main.get("campaign_screen") as CampaignScreen
	screen.sim.escalation = 4
	(
		screen
		. apply_battle_result(
			{
				"front_id": "east_ukraine__south_russia",
				"attacker_won": true,
				"attacker_surv_pct": 80,
				"defender_surv_pct": 10,
				"superweapons_used": 1,
			}
		)
	)
	check_eq(screen.sim.winner_team, CampaignSim.OUTCOME_SHARED_LOSS, "UI enters shared loss")
	check(screen.escalation_label.text.contains("5/5"), "Top-bar gauge displays 5/5 Nuclear")
	main.queue_free()
	await tree.process_frame
	UiTheme.clear_cache()
	ModelLibrary.clear_cache()


## Verifies multi-turn AI diplomacy determinism and neutral alignment favoring winning/richer side.
func test_campaign_diplomacy_ai_determinism_and_neutral_alignment() -> void:
	var a := CampaignSim.new()
	var b := CampaignSim.new()
	a.setup(717)
	b.setup(717)
	for _t: int in 4:
		a.issue(CampaignCommand.end_turn("usa"))
		b.issue(CampaignCommand.end_turn("usa"))
	check_eq(a.state_hash(), b.state_hash(), "Multi-turn AI diplomacy is strictly deterministic")
	var any_courted := false
	for nid: String in CampaignWorldData.NEUTRAL_NATION_ORDER:
		if (
			CampaignDiplomacy.get_relation(a, "russia", nid)
			!= CampaignWorldData.neutral_initial_relation(nid, 1)
		):
			any_courted = true
			break
	check(any_courted, "AI nations deterministically court neutral actors across turns")

	var c := CampaignSim.new()
	c.setup(818)
	for _t: int in 4:
		c.issue(CampaignCommand.end_turn("usa"))
	check(c.state_hash() != a.state_hash(), "Different seeds diverge deterministically")

	var win_sim := CampaignSim.new()
	win_sim.setup(303)
	var base_eval := CampaignDiplomacyActions.evaluate_alliance_offer(
		win_sim, "usa", "saudi_arabia"
	)
	win_sim.issue(CampaignCommand.resolve_battle("usa", "east_ukraine__south_russia", true, 100, 5))
	(win_sim.nations["usa"] as Dictionary)["treasury"] = 900
	var winning_eval := CampaignDiplomacyActions.evaluate_alliance_offer(
		win_sim, "usa", "saudi_arabia"
	)
	check(
		int(winning_eval["score"]) > int(base_eval["score"]),
		"Neutrals favor the coalition winning more fronts and paying better"
	)


## Verifies Milestone-2 save migration to Milestone-3 and full M3 SaveStore lockstep round-trip.
func test_campaign_m2_save_migration_and_m3_round_trip() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	var m2_save := {
		"version": 3,
		"best_score": 88,
		"campaign_state":
		{
			"campaign_version": 2,
			"seed": 303,
			"rng_state": "654321",
			"turn": 4,
			"player_nation": "usa",
			"next_division_id": 108,
			"next_queue_id": 5,
			"winner_team": -1,
			"sanctions_on_team": [false, true],
			"interdicted_links": {},
			"nations": {"usa": {"treasury": 620, "strike_used": false}},
			"regions":
			[{"id": "east_ukraine", "owner": "ukraine", "rail_cap": 4, "cut_penalty": 0}],
			"fronts":
			[{"id": "east_ukraine__south_russia", "progress": 60, "pushed_this_turn": false}],
			"divisions":
			[
				{
					"id": 3,
					"name": "UA Donbas Group",
					"owner": "ukraine",
					"region": "east_ukraine",
					"kind": "armored",
					"strength": 90,
					"max_strength": 100,
					"moved": false,
				}
			],
			"log_entries": ["Milestone 2 turn 4"],
		},
	}
	var sd := SaveData.from_dict(m2_save)
	check_eq(sd.best_score, 88, "SaveData v3 preserves best_score during migration to v4")
	var migrated := CampaignSerializer.from_dict(sd.campaign_state)
	check(migrated != null, "Milestone-2 save migrates cleanly into Milestone-3 CampaignSim")
	check_eq(migrated.turn, 4, "Migrated M2 turn preserved")
	check_eq(migrated.escalation, 2, "Migrated M2 save defaults escalation to Lv 2 (Limited War)")
	check(migrated.is_team_sanctioned(1), "Migrated M2 coalition sanctions preserved")
	check(migrated.nations.has("turkey"), "Migrated M2 save initializes neutral diplomatic actors")
	check_eq(
		CampaignDiplomacy.pair_state(migrated, "usa", "turkey"),
		"neutral",
		"Migrated M2 save initializes default relations"
	)

	var sim := CampaignSim.new()
	sim.setup(909)
	sim.issue(CampaignCommand.improve_relations("usa", "turkey"))
	sim.issue(CampaignCommand.sanction_nation("usa", "kazakhstan", true))
	sim.issue(CampaignCommand.resolve_battle("usa", "east_ukraine__south_russia", true, 85, 20, 1))
	sim.issue(CampaignCommand.end_turn("usa"))
	sim.issue(CampaignCommand.improve_relations("usa", "turkey"))
	sim.issue(CampaignCommand.offer_alliance("usa", "turkey"))
	sim.issue(CampaignCommand.request_reinforcements("usa", "turkey"))

	check_eq(CampaignSerializer.save_to_store(sim, SAVE_PATH), OK, "M3 save writes via SaveStore")
	var loaded := CampaignSerializer.load_from_store(SAVE_PATH)
	check(loaded != null, "M3 save reloads cleanly")
	check_eq(loaded.state_hash(), sim.state_hash(), "M3 round-trip preserves exact state_hash")
	sim.issue(CampaignCommand.end_turn("usa"))
	loaded.issue(CampaignCommand.end_turn("usa"))
	check_eq(loaded.state_hash(), sim.state_hash(), "Lockstep continues identically after reload")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
