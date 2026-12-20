## Deterministic national economy: GDP, oil regions, industry, imports, and coalition sanctions.
class_name CampaignEconomy
extends RefCounted

const GDP_TAX_PCT := 35
const INDUSTRY_INCOME_PER_FACTORY := 30
const SANCTIONED_IMPORTS_PCT := 35
const IMPOSING_FRICTION_PCT := 80


## Recomputes integer GDP, oil income, industry level, imports, and net income for every nation.
static func recompute_all(sim: CampaignSim) -> void:
	for nid: String in CampaignWorldData.ALL_NATION_ORDER:
		if not sim.nations.has(nid):
			continue
		var n: Dictionary = sim.nations[nid]
		n["gdp"] = int(n.get("base_gdp", 100))
		n["oil_income"] = 0
		n["industry_level"] = 0
	for r: Dictionary in sim.regions:
		var own := str(r["owner"])
		if not sim.nations.has(own):
			continue
		var n: Dictionary = sim.nations[own]
		var reg_gdp := int(r.get("gdp", int(r.get("income", 150))))
		var reg_oil := int(r.get("oil_output", 0))
		n["gdp"] = int(n["gdp"]) + reg_gdp
		n["oil_income"] = int(n["oil_income"]) + reg_oil
		n["industry_level"] = int(n["industry_level"]) + int(r.get("factories", 0))
		r["income"] = reg_gdp + reg_oil
	for nid: String in CampaignWorldData.ALL_NATION_ORDER:
		if not sim.nations.has(nid):
			continue
		var n: Dictionary = sim.nations[nid]
		var team := int(n["team"])
		var team_sanctioned := team >= 0 and sim.is_team_sanctioned(team)
		var is_sanctioned := team_sanctioned or CampaignDiplomacy.is_nation_sanctioned(sim, nid)
		var imposing_team := team >= 0 and sim.is_team_sanctioned(1 - team)
		var imposing := imposing_team or CampaignDiplomacy.is_imposing_nation_sanctions(sim, nid)
		var base_imp := int(n.get("base_imports", 100))
		var eff_imp := base_imp
		if is_sanctioned:
			eff_imp = Fx.div(base_imp * SANCTIONED_IMPORTS_PCT, 100)
		elif imposing:
			eff_imp = Fx.div(base_imp * IMPOSING_FRICTION_PCT, 100)
		n["sanctioned"] = is_sanctioned
		n["imports"] = eff_imp
		var gdp_tax := Fx.div(int(n["gdp"]) * GDP_TAX_PCT, 100)
		var ind_bonus := int(n["industry_level"]) * INDUSTRY_INCOME_PER_FACTORY
		n["income"] = gdp_tax + int(n["oil_income"]) + ind_bonus + eff_imp


## Applies a coalition-wide sanctions toggle command and refreshes national incomes.
static func set_sanctions(sim: CampaignSim, cmd: CampaignCommand) -> Dictionary:
	var actor_team := sim.nation_team(cmd.nation)
	if actor_team < 0 or cmd.target_team < 0 or cmd.target_team > 1:
		return {"ok": false, "reason": "invalid_team"}
	if cmd.target_team == actor_team:
		return {"ok": false, "reason": "cannot_sanction_self"}
	if sim.sanctions_on_team[cmd.target_team] == cmd.sanctions_active:
		return {"ok": false, "reason": "unchanged"}
	sim.sanctions_on_team[cmd.target_team] = cmd.sanctions_active
	recompute_all(sim)
	var target_lbl := "Blue" if cmd.target_team == 0 else "Red"
	var verb := "imposed on" if cmd.sanctions_active else "lifted from"
	sim.record_log("Coalition sanctions %s %s (imports adjusted)." % [verb, target_lbl])
	var ev := {
		"type": "sanctions_changed",
		"target_team": cmd.target_team,
		"active": cmd.sanctions_active,
	}
	sim.events.append(ev)
	return {"ok": true, "target_team": cmd.target_team, "active": cmd.sanctions_active}


## Pays each nation's recomputed turn income into its treasury.
static func pay_turn_income(sim: CampaignSim) -> void:
	recompute_all(sim)
	for nid: String in CampaignWorldData.ALL_NATION_ORDER:
		if sim.nations.has(nid):
			var n: Dictionary = sim.nations[nid]
			n["treasury"] = int(n["treasury"]) + int(n["income"])


## Returns the total per-turn income of a coalition (0 = Blue, 1 = Red).
static func coalition_income(sim: CampaignSim, team: int) -> int:
	var total := 0
	for nid: String in CampaignWorldData.ALL_NATION_ORDER:
		if not sim.nations.has(nid):
			continue
		var n: Dictionary = sim.nations[nid]
		if int(n["team"]) == team:
			total += int(n["income"])
	return total
