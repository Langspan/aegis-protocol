## Tests for Nations Step 2: 150+ unit roster, deepened USA/Russia/Iran skirmish tiers,
## 7 new national variant rosters (UK, France, Germany, Turkey, India, DPRK, Belarus),
## AI adoption of new skirmish units, and campaign battle rosters for Turkey and India.
extends TestCase

const NEW_SKIRMISH_UNITS := {
	"usa":
	["m10_booker", "stryker_dragoon", "m109a7", "avenger", "switchblade600", "ah1z", "f15ex"],
	"russia": ["t14_armata", "bmpt", "malka", "tor_m2", "lancet3", "mi28nm", "su57"],
	"iran": ["arash2", "kowsar_mlrs", "sayyad_sam", "raad2", "toufan_mrap", "shahed129", "su22_ir"],
}
const NEW_NATIONS := {
	"uk":
	{
		"base": "usa",
		"units":
		[
			"uk_rifles",
			"starstreak_team",
			"jackal",
			"ajax_ifv",
			"challenger3",
			"as90",
			"stormer_hvm",
			"typhoon_uk",
		],
	},
	"france":
	{
		"base": "usa",
		"units":
		[
			"fr_rifles",
			"mmp_team",
			"ebrc_jaguar",
			"vbci",
			"leclerc_xlr",
			"caesar_sph",
			"tiger_had",
			"rafale",
		],
	},
	"germany":
	{
		"base": "usa",
		"units":
		[
			"de_rifles",
			"fennek",
			"puma_ifv",
			"boxer_crv",
			"leopard_2a8",
			"gepard",
			"pzh2000",
			"iris_t_slm",
		],
	},
	"turkey":
	{
		"base": "usa",
		"units":
		[
			"tr_rifles",
			"kirpi",
			"tulpar_ifv",
			"altay",
			"korkut_aa",
			"firtina",
			"tb2_bayraktar",
			"akinci_ucav",
			"hisar_o",
		],
	},
	"india":
	{
		"base": "russia",
		"units":
		[
			"in_rifles",
			"kalyani_m4",
			"abhay_ifv",
			"arjun_mk1a",
			"k9_vajra",
			"pinaka_mlrs",
			"akash_sam",
			"prachand_heli",
			"tejas_mk1a",
		],
	},
	"north_korea":
	{
		"base": "russia",
		"units":
		[
			"kpa_infantry",
			"bulsae_team",
			"chonma_ifv",
			"m2020_mbt",
			"koksan",
			"kn25_mlrs",
			"pongae5",
			"saetbyol9",
		],
	},
	"belarus":
	{
		"base": "russia",
		"units":
		[
			"by_rifles",
			"cayman_scout",
			"volat_v2",
			"t72b3m_by",
			"polonez_m",
			"buk_mb3k",
			"groza_ew",
		],
	},
}


## Verifies every unit data file loads cleanly, total count >= 150, and every model/icon resolves.
func test_nations2_all_data_files_load_and_total_at_least_150() -> void:
	var res := Rules.reload_data()
	check(bool(res["ok"]), "all unit data files load without errors: %s" % str(res["error"]))
	var disk_files: Array[String] = []
	for fname: String in DirAccess.get_files_at(RulesLoader.UNITS_DIR):
		if fname.ends_with(".json"):
			disk_files.append(fname)
	for fname: String in disk_files:
		check(RulesLoader.ROSTER_FILES.has(fname), "RulesLoader loads data/units/%s" % fname)

	var all_ids := Rules.all_ids()
	check(all_ids.size() >= 150, "Total distinct units/buildings >= 150 (got %d)" % all_ids.size())

	var manifest := ModelLibrary.manifest()
	for did: String in all_ids:
		var def := Rules.get_def(did)
		check(def != null, "def '%s' exists" % did)
		if def == null:
			continue
		check(def.display_name != "", "def '%s' has non-empty display_name" % did)
		var fac := def.faction if def.faction != "" else "usa"
		var role := ModelLibrary.role_for_def(did, fac)
		var resolved_role: String = str(ModelLibrary.FALLBACK_ROLE.get(role, role))
		var role_ok: bool = (
			manifest.has(resolved_role)
			or def.id == "b2"
			or def.category == EntityDef.Category.INFANTRY
		)
		check(role_ok, "def '%s' model role '%s' resolves in manifest" % [did, resolved_role])
		var model := ModelLibrary.build(def, fac)
		check(model != null and model.get_child_count() > 0, "def '%s' builds 3D model" % did)
		model.free()
		check(UiTheme.icon_for_def(did, fac) != null, "def '%s' resolves portrait icon" % did)

	for fac: String in NEW_SKIRMISH_UNITS:
		var ids: Array = NEW_SKIRMISH_UNITS[fac]
		for did_v: Variant in ids:
			var did := str(did_v)
			var def := Rules.get_def(did)
			check(def != null and def.faction == fac, "new %s unit '%s' loaded" % [fac, did])
			if def != null:
				for req: String in def.requires:
					check(
						Rules.get_def(req) != null,
						"prereq '%s' for '%s' exists in Rules" % [req, did]
					)
	ModelLibrary.clear_cache()
	UiTheme.clear_cache()


## Verifies all 7 new national variant rosters extend real bases and valid replacement targets.
func test_nations2_new_nations_extends_and_replaces_valid() -> void:
	var factions := Rules.all_factions()
	for nation: String in NEW_NATIONS:
		check(factions.has(nation), "nation '%s' metadata loaded" % nation)
		if not factions.has(nation):
			continue
		var info: Dictionary = factions[nation]
		var spec: Dictionary = NEW_NATIONS[nation]
		var expected_base := str(spec["base"])
		check_eq(str(info["base_faction"]), expected_base, "'%s' base faction" % nation)
		check(Rules.FACTIONS.has(expected_base), "'%s' extends playable base faction" % nation)
		var rep: Dictionary = info.get("replaces", {})
		check(not rep.is_empty(), "'%s' defines replacement mappings" % nation)
		for base_id: String in rep:
			var target_id := str(rep[base_id])
			check(
				Rules.get_def(base_id) != null,
				"'%s' replaces target '%s' exists" % [nation, base_id]
			)
			check(
				Rules.get_def(target_id) != null,
				"'%s' replacement '%s' exists" % [nation, target_id]
			)
			check(
				not Rules.faction_allows(nation, Rules.get_def(base_id)),
				"'%s' excludes replaced base '%s'" % [nation, base_id]
			)
			check(
				Rules.faction_allows(nation, Rules.get_def(target_id)),
				"'%s' allows replacement '%s'" % [nation, target_id]
			)
		var unit_list: Array = spec["units"]
		check(unit_list.size() >= 6, "'%s' has at least 6 variants" % nation)
		for uid_v: Variant in unit_list:
			var uid := str(uid_v)
			var udef := Rules.get_def(uid)
			check(udef != null, "'%s' variant '%s' exists" % [nation, uid])
			if udef == null:
				continue
			check(
				udef.base_def_id != "" and Rules.get_def(udef.base_def_id) != null,
				"'%s' variant '%s' extends real base '%s'" % [nation, uid, udef.base_def_id]
			)
			check(Rules.faction_allows(nation, udef), "'%s' can build '%s'" % [nation, uid])
			check(
				not Rules.faction_allows(expected_base, udef),
				"base '%s' cannot build foreign variant '%s'" % [expected_base, uid]
			)


## Verifies the skirmish AI builds at least one new unit for USA, Russia, and Iran, plus counters.
func test_nations2_skirmish_ai_builds_new_units_for_each_faction() -> void:
	var built_new := {"usa": {}, "russia": {}, "iran": {}}
	var matchups := [["usa", "russia"], ["iran", "usa"]]
	for pair: Array in matchups:
		var f0 := str(pair[0])
		var f1 := str(pair[1])
		var sim := Sim.new()
		sim.tuning.ai_aggression = 5
		sim.setup(2, [f0, f1], [true, true])
		for _step: int in 9000:
			sim.step()
			if sim.tick % 30 == 0:
				for pid: int in 2:
					var fac := sim.players[pid].faction
					var wanted: Array = NEW_SKIRMISH_UNITS[fac]
					for u: Entity in sim.units_of(pid):
						if wanted.has(u.def.id):
							(built_new[fac] as Dictionary)[u.def.id] = true
				if (
					not (built_new[f0] as Dictionary).is_empty()
					and not (built_new[f1] as Dictionary).is_empty()
				):
					break
			if sim.winner >= 0:
				break
	for fac: String in ["usa", "russia", "iran"]:
		var seen: Dictionary = built_new[fac]
		check(
			not seen.is_empty(),
			"%s AI built at least one new Step-2 unit (built: %s)" % [fac, str(seen.keys())]
		)

	var csim := Sim.new()
	csim.setup(7, ["usa", "russia"], [false, false])
	SimHelpers.deploy_mcv(csim, 0)
	var ai := AiController.new(0)
	for bid: String in ["power_plant", "power_plant", "refinery", "war_factory", "radar"]:
		csim.spawn_building(bid, 0, ai.find_spot(csim, Rules.get_def(bid)))
		SimEconomy.refresh_owned(csim)
	var q_sb := Command.make(Command.Type.QUEUE, 0)
	q_sb.def_id = "switchblade600"
	SimHelpers.issue(csim, q_sb)
	SimHelpers.run(csim, 200)
	var sb_count := 0
	for u: Entity in csim.units_of(0):
		if u.def.id == "switchblade600":
			sb_count += 1
	check_eq(sb_count, 4, "Switchblade 600 spawns in salvos of 4")

	var tor := csim.spawn_unit("tor_m2", 1, Vector2i(40, 40))
	var f15 := csim.spawn_unit("f15ex", 0, Vector2i(40, 44))
	f15.air_state = Entity.AirState.PASS
	f15.work_ticks = 999
	f15.facing = Vector2i.ZERO
	var booker := csim.spawn_unit("m10_booker", 0, Vector2i(42, 40))
	SimHelpers.run(csim, 75)
	check(f15.hp < f15.def.max_hp, "Tor-M2 SAM damages enemy F-15EX aircraft")
	check_eq(booker.hp, booker.def.max_hp, "Tor-M2 air-only SAM does not shoot ground M10 Booker")
	check(not tor.dead or f15.hp < f15.def.max_hp, "Tor-M2 engaged air target cleanly")


## Verifies campaign allied reinforcements from Turkey and India use their own national rosters.
func test_nations2_campaign_turkey_and_india_use_own_units() -> void:
	var tr_camp := CampaignSim.new()
	tr_camp.setup(303)
	CampaignDiplomacyActions.join_coalition(tr_camp, "turkey", 0, "United States")
	check_eq(
		str((tr_camp.nations["turkey"] as Dictionary)["battle_faction"]),
		"turkey",
		"Allied Turkey keeps its own battle_faction"
	)
	var tr_reinf := tr_camp.issue(CampaignCommand.request_reinforcements("usa", "turkey", "levant"))
	check(bool(tr_reinf["ok"]), "Turkish allied reinforcement deploys to Levant")
	var tr_setup := CampaignBattle.build_setup(tr_camp, "levant__west_iran", 0)
	check_eq(str(tr_setup["player_faction"]), "turkey", "Levant battle uses Turkey's roster")
	var tr_defs: Array = tr_setup["player_allowed_defs"] as Array
	check(
		tr_defs.has("tr_rifles") and tr_defs.has("tulpar_ifv") and tr_defs.has("altay"),
		"Turkish campaign battle unlocks Turkish units (got %d defs)" % tr_defs.size()
	)
	check(not tr_defs.has("abrams"), "Turkish campaign battle excludes replaced Abrams")

	var in_camp := CampaignSim.new()
	in_camp.setup(303)
	CampaignDiplomacyActions.join_coalition(in_camp, "india", 0, "United States")
	check_eq(
		str((in_camp.nations["india"] as Dictionary)["battle_faction"]),
		"india",
		"Allied India keeps its own battle_faction"
	)
	var in_reinf := in_camp.issue(
		CampaignCommand.request_reinforcements("usa", "india", "taiwan_strait")
	)
	check(bool(in_reinf["ok"]), "Indian allied reinforcement deploys to Taiwan Strait")
	var in_setup := CampaignBattle.build_setup(in_camp, "taiwan_strait__east_china", 0)
	check_eq(str(in_setup["player_faction"]), "india", "Taiwan Strait battle uses India's roster")
	var in_defs: Array = in_setup["player_allowed_defs"] as Array
	check(
		in_defs.has("arjun_mk1a") and in_defs.has("tejas_mk1a") and in_defs.has("akash_sam"),
		"Indian air_assault battle unlocks Arjun, Tejas, and Akash SAM"
	)
	check(not in_defs.has("t90m"), "Indian campaign battle excludes replaced T-90M")

	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.call("open_new_campaign", 303)
	main.call("start_campaign_battle", tr_setup)
	await tree.process_frame
	var game := main.get_node("Game") as Game
	check_eq(game.sim.players[0].faction, "turkey", "Campaign battle spawns Turkey as player")
	main.call("start_campaign_battle", in_setup)
	await tree.process_frame
	check_eq(game.sim.players[0].faction, "india", "Campaign battle spawns India as player")
	main.queue_free()
	await tree.process_frame
	ModelLibrary.clear_cache()
	UiTheme.clear_cache()
