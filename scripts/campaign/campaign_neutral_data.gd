## Deterministic strategic definitions for neutral diplomatic actors and allied reinforcement
## theater defaults in Campaign Fronts (Milestone 3 — Diplomacy).
class_name CampaignNeutralData
extends RefCounted

const NEUTRAL_SPECS := {
	"turkey":
	{
		"name": "Turkey",
		"battle_faction": "turkey",
		"cash": 300,
		"gdp": 180,
		"imports": 110,
		"inf": 35,
		"regen": 12,
		"theater": "mideast",
		"mdeg": Vector2i(29500, 40500),
		"blue_reg": "levant",
		"red_reg": "west_iran",
		"kind": "mechanized",
		"init_blue": 15,
		"init_red": 0,
	},
	"saudi_arabia":
	{
		"name": "Saudi Arabia",
		"cash": 360,
		"gdp": 210,
		"imports": 120,
		"inf": 35,
		"regen": 12,
		"theater": "mideast",
		"mdeg": Vector2i(43000, 19500),
		"blue_reg": "arabian_gulf",
		"red_reg": "west_iran",
		"kind": "armored",
		"init_blue": 10,
		"init_red": -5,
	},
	"india":
	{
		"name": "India",
		"battle_faction": "india",
		"cash": 340,
		"gdp": 240,
		"imports": 130,
		"inf": 40,
		"regen": 14,
		"theater": "asia",
		"mdeg": Vector2i(79000, 22000),
		"blue_reg": "taiwan_strait",
		"red_reg": "north_china",
		"kind": "air_assault",
		"init_blue": 5,
		"init_red": 10,
	},
	"kazakhstan":
	{
		"name": "Kazakhstan",
		"cash": 240,
		"gdp": 150,
		"imports": 95,
		"inf": 30,
		"regen": 10,
		"theater": "europe",
		"mdeg": Vector2i(67000, 48000),
		"blue_reg": "east_ukraine",
		"red_reg": "south_russia",
		"kind": "artillery",
		"init_blue": -5,
		"init_red": 15,
	},
}
const ALLY_DEFAULTS := {
	"usa": ["nato_central", "armored"],
	"poland": ["poland_reg", "mechanized"],
	"ukraine": ["east_ukraine", "armored"],
	"russia": ["west_russia", "armored"],
	"iran": ["west_iran", "mechanized"],
	"china": ["east_china", "air_assault"],
}


## Populates the 4 neutral diplomatic actors into the nations dictionary.
static func populate_neutrals(out: Dictionary) -> void:
	for nid: String in CampaignWorldData.NEUTRAL_NATION_ORDER:
		var s: Dictionary = NEUTRAL_SPECS[nid]
		var entry := CampaignWorldData.make_nation_entry(
			nid,
			str(s["name"]),
			-1,
			str(s.get("battle_faction", "")),
			[210, 175, 92],
			int(s["cash"]),
			int(s["gdp"]),
			int(s["imports"]),
			int(s["inf"]),
			int(s["regen"])
		)
		entry["is_neutral_actor"] = true
		entry["theater"] = str(s["theater"])
		entry["center_mdeg"] = s["mdeg"] as Vector2i
		entry["div_kind"] = str(s["kind"])
		out[nid] = entry


## Returns preferred theater front region for ally_nation when aligned with team.
static func reinforce_region_for(ally_nation: String, team: int) -> String:
	if NEUTRAL_SPECS.has(ally_nation):
		var s: Dictionary = NEUTRAL_SPECS[ally_nation]
		return str(s["blue_reg"]) if team == 0 else str(s["red_reg"])
	if ALLY_DEFAULTS.has(ally_nation):
		return str((ALLY_DEFAULTS[ally_nation] as Array)[0])
	return ""


## Returns preferred division template kind sent by ally_nation as reinforcements.
static func reinforce_kind_for(ally_nation: String) -> String:
	if NEUTRAL_SPECS.has(ally_nation):
		return str((NEUTRAL_SPECS[ally_nation] as Dictionary)["kind"])
	if ALLY_DEFAULTS.has(ally_nation):
		return str((ALLY_DEFAULTS[ally_nation] as Array)[1])
	return "mechanized"


## Returns starting relation of neutral_id toward coalition team (0 = Blue, 1 = Red).
static func initial_relation(neutral_id: String, team: int) -> int:
	if not NEUTRAL_SPECS.has(neutral_id):
		return 0
	var s: Dictionary = NEUTRAL_SPECS[neutral_id]
	return int(s["init_blue"]) if team == 0 else int(s["init_red"])
