## Deterministic bridge between CampaignSim and real-time Aegis skirmish battles.
## Derives map, biome, starting credits, and allowed units from divisions and applies outcomes.
class_name CampaignBattle
extends RefCounted

const CORE_STRUCTURES: Array[String] = [
	"construction_yard",
	"power_plant",
	"refinery",
	"barracks",
	"war_factory",
	"radar",
	"guard_turret",
	"wall",
	"bunker",
	"repair_depot",
	"tanker",
	"mcv",
]
const MECHANIZED_UNITS: Array[String] = [
	"rifleman",
	"rocket_soldier",
	"aa_soldier",
	"engineer",
	"sniper",
	"scout_car",
	"ifv",
	"mshorad",
	"pantsir",
	"basij_militia",
	"irgc_infantry",
	"toophan_team",
	"zu23_technical",
	"boragh_ifv",
	"ababil3",
	"stryker_dragoon",
	"avenger",
	"toufan_mrap",
]
const ARMORED_UNITS: Array[String] = [
	"abrams",
	"t90m",
	"rocket_artillery",
	"howitzer",
	"tos1",
	"ew_truck",
	"reaper",
	"geran",
	"tech_center",
	"zulfiqar",
	"karrar",
	"fajr5",
	"fateh110",
	"shahed136",
	"mohajer6",
	"m10_booker",
	"m109a7",
	"switchblade600",
	"t14_armata",
	"bmpt",
	"malka",
	"tor_m2",
	"lancet3",
	"arash2",
	"kowsar_mlrs",
	"sayyad_sam",
	"raad2",
	"shahed129",
]
const AIR_ASSAULT_UNITS: Array[String] = [
	"airfield",
	"helipad",
	"sam_site",
	"point_defense",
	"attack_heli",
	"transport_heli",
	"f35",
	"su34",
	"delta",
	"spetsnaz",
	"strategic_us",
	"strategic_ru",
	"kowsar",
	"bavar373",
	"quds_commando",
	"strategic_ir",
	"ah1z",
	"f15ex",
	"mi28nm",
	"su57",
	"su22_ir",
]
const AIR_DEFENSE_UNITS: Array[String] = [
	"sam_site",
	"point_defense",
	"mshorad",
	"pantsir",
	"ew_truck",
	"tech_center",
	"bavar373",
	"zu23_technical",
	"avenger",
	"tor_m2",
	"sayyad_sam",
]
const ARTILLERY_UNITS: Array[String] = [
	"rocket_artillery",
	"howitzer",
	"tos1",
	"tech_center",
	"fajr5",
	"fateh110",
	"m109a7",
	"malka",
	"raad2",
	"kowsar_mlrs",
]
const NATION_PERSONALITIES := {
	"russia": "boom",
	"iran": "rush",
	"china": "tech",
	"usa": "boom",
	"poland": "turtle",
	"ukraine": "rush",
	"uk": "turtle",
	"france": "rush",
	"germany": "boom",
	"turkey": "tech",
	"india": "boom",
	"north_korea": "rush",
	"belarus": "turtle",
}


## Builds a deterministic skirmish setup dictionary for fighting across front_id.
static func build_setup(sim: CampaignSim, front_id: String, attacker_team: int = 0) -> Dictionary:
	var front := sim.find_front(front_id)
	if front.is_empty():
		return {}
	var atk_rid := str(front["a"]) if attacker_team == 0 else str(front["b"])
	var def_rid := str(front["b"]) if attacker_team == 0 else str(front["a"])
	var atk_reg: Dictionary = sim.regions_by_id[atk_rid]
	var def_reg: Dictionary = sim.regions_by_id[def_rid]
	var atk_nation: Dictionary = sim.nations[str(atk_reg["owner"])]
	var def_nation: Dictionary = sim.nations[str(def_reg["owner"])]
	var player_faction := str(atk_nation["battle_faction"])
	var enemy_faction := str(def_nation["battle_faction"])

	var atk_divs := sim.divisions_in(atk_rid)
	var def_divs := sim.divisions_in(def_rid)
	player_faction = _battle_faction_for_side(sim, atk_reg, atk_divs, player_faction)
	enemy_faction = _battle_faction_for_side(sim, def_reg, def_divs, enemy_faction)
	var atk_str := sim.strength_in(atk_rid)
	var def_str := sim.strength_in(def_rid)
	var atk_sup := sim.region_supply_pct(atk_rid)
	var def_sup := sim.region_supply_pct(def_rid)

	var player_credits := _credits_for(atk_str, atk_sup)
	var enemy_credits := _credits_for(def_str, def_sup)
	var diff_data := _difficulty_for(def_str, def_sup)
	var raw_hash := absi(hash([sim.seed_value, sim.turn, front_id]))
	var map_seed := 1 + (raw_hash % 9999)

	return {
		"front_id": front_id,
		"attacker_region_id": atk_rid,
		"defender_region_id": def_rid,
		"attacker_region_name": str(atk_reg["name"]),
		"defender_region_name": str(def_reg["name"]),
		"attacker_team": attacker_team,
		"player_faction": player_faction,
		"enemy_faction": enemy_faction,
		"map_id": str(def_reg["battle_map"]),
		"biome": str(def_reg["biome"]),
		"map_seed": map_seed,
		"difficulty": str(diff_data["difficulty"]),
		"aggression": int(diff_data["aggression"]),
		"personality": str(NATION_PERSONALITIES.get(enemy_faction, "auto")),
		"player_credits": player_credits,
		"enemy_credits": enemy_credits,
		"player_allowed_defs": allowed_defs_for_divisions(player_faction, atk_divs),
		"enemy_allowed_defs": allowed_defs_for_divisions(enemy_faction, def_divs),
		"attacker_strength": atk_str,
		"defender_strength": def_str,
		"attacker_supply": atk_sup,
		"defender_supply": def_sup,
		"attacker_kinds": _division_kinds(atk_divs),
		"defender_kinds": _division_kinds(def_divs),
	}


## Returns the allowed Rules def ids derived from stationed divisions for faction.
static func allowed_defs_for_divisions(
	faction: String, divisions: Array[Dictionary]
) -> Array[String]:
	var pool: Dictionary = {}
	for did: String in CORE_STRUCTURES:
		pool[did] = true
	for did: String in MECHANIZED_UNITS:
		pool[did] = true
	for d: Dictionary in divisions:
		var k := str(d.get("kind", "mechanized"))
		if k == "armored":
			_add_all(pool, ARMORED_UNITS)
		elif k == "air_assault":
			_add_all(pool, ARMORED_UNITS)
			_add_all(pool, AIR_ASSAULT_UNITS)
		elif k == "air_defense":
			_add_all(pool, AIR_DEFENSE_UNITS)
		elif k == "artillery":
			_add_all(pool, ARTILLERY_UNITS)
	var out: Array[String] = []
	for did: String in Rules.all_ids():
		var def := Rules.get_def(did)
		if def == null or not Rules.faction_allows(faction, def):
			continue
		var in_pool := pool.has(did) or (def.base_def_id != "" and pool.has(def.base_def_id))
		if in_pool:
			out.append(did)
	return out


## Summarizes a completed Aegis battle Sim into win/loss and surviving force % per side.
static func evaluate_battle_result(
	battle_sim: Sim, local_player: int, setup: Dictionary
) -> Dictionary:
	var enemy_player := 1 if local_player == 0 else 0
	var won := battle_sim.winner == local_player
	var atk_base := maxi(int(setup.get("player_credits", 5000)), 2500)
	var def_base := maxi(int(setup.get("enemy_credits", 5000)), 2500)
	var atk_val := _surviving_value(battle_sim, local_player)
	var def_val := _surviving_value(battle_sim, enemy_player)
	var atk_pct := clampi(Fx.div(atk_val * 100, atk_base), 10 if won else 0, 100)
	var def_pct := clampi(Fx.div(def_val * 100, def_base), 0 if won else 10, 100)
	var super_used := 0
	for p: PlayerState in battle_sim.players:
		super_used += p.superweapons_used
	return {
		"front_id": str(setup.get("front_id", "")),
		"attacker_won": won,
		"attacker_surv_pct": atk_pct,
		"defender_surv_pct": def_pct,
		"attacker_value": atk_val,
		"defender_value": def_val,
		"superweapons_used": super_used,
	}


## Applies a battle result dictionary back into CampaignSim via CampaignCommand.
static func apply_result(campaign: CampaignSim, result: Dictionary) -> Dictionary:
	var cmd := CampaignCommand.resolve_battle(
		campaign.player_nation,
		str(result.get("front_id", "")),
		bool(result.get("attacker_won", false)),
		int(result.get("attacker_surv_pct", 50)),
		int(result.get("defender_surv_pct", 50)),
		int(result.get("superweapons_used", 0))
	)
	return campaign.issue(cmd)


static func _battle_faction_for_side(
	sim: CampaignSim, reg: Dictionary, divs: Array[Dictionary], fallback: String
) -> String:
	var owner_id := str(reg["owner"])
	var ally_best := ""
	var ally_str := -1
	for d: Dictionary in divs:
		var d_owner := str(d.get("owner", ""))
		if d_owner == "" or d_owner == owner_id or not sim.nations.has(d_owner):
			continue
		var dn: Dictionary = sim.nations[d_owner]
		var bf := str(dn.get("battle_faction", ""))
		if bool(dn.get("is_neutral_actor", false)) and bf == d_owner:
			if Rules.all_factions().has(bf) and int(d.get("strength", 0)) > ally_str:
				ally_best = bf
				ally_str = int(d.get("strength", 0))
	if ally_best != "":
		return ally_best
	var best_own := ""
	var best_str := -1
	for d: Dictionary in divs:
		var d_owner := str(d.get("owner", ""))
		if not sim.nations.has(d_owner):
			continue
		var bf := str((sim.nations[d_owner] as Dictionary).get("battle_faction", ""))
		if bf != "" and Rules.all_factions().has(bf) and int(d.get("strength", 0)) > best_str:
			best_own = bf
			best_str = int(d.get("strength", 0))
	return best_own if best_own != "" else fallback


static func _add_all(pool: Dictionary, ids: Array[String]) -> void:
	for did: String in ids:
		pool[did] = true


static func _credits_for(strength: int, supply_pct: int) -> int:
	var scaled := 3000 + Fx.div(strength * supply_pct, 4)
	return clampi(scaled, 3000, 9000)


static func _difficulty_for(def_str: int, def_sup: int) -> Dictionary:
	var power := Fx.div(def_str * def_sup, 100)
	if power >= 95:
		return {"difficulty": AiDifficulty.HARD, "aggression": 8}
	if power <= 55:
		return {"difficulty": AiDifficulty.EASY, "aggression": 3}
	return {"difficulty": AiDifficulty.NORMAL, "aggression": 5}


static func _surviving_value(battle_sim: Sim, player_id: int) -> int:
	if battle_sim == null or player_id < 0 or player_id >= battle_sim.players.size():
		return 0
	var total := Fx.div(battle_sim.players[player_id].credits, 2)
	for e: Entity in battle_sim.entities.values():
		if e.dead or e.owner != player_id:
			continue
		var base_cost := e.def.cost if e.def.cost > 0 else 1500
		var hp_ratio_val := Fx.div(base_cost * maxi(e.hp, 0), maxi(e.def.max_hp, 1))
		total += hp_ratio_val
	return total


static func _division_kinds(divisions: Array[Dictionary]) -> Array[String]:
	var seen: Dictionary = {}
	var out: Array[String] = []
	for d: Dictionary in divisions:
		var k := str(d.get("kind", "mechanized"))
		if not seen.has(k):
			seen[k] = true
			out.append(k)
	return out
