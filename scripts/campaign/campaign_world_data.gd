## Deterministic integer strategic dataset for Campaign Fronts (Variant C).
## Coordinates are WGS-84 milli-degrees (1000 = 1 deg) so CampaignSim uses integers only.
class_name CampaignWorldData
extends RefCounted

const COORD_SCALE := 1000
const NATION_ORDER: Array[String] = ["usa", "poland", "ukraine", "russia", "iran", "china"]
const NEUTRAL_NATION_ORDER: Array[String] = ["turkey", "saudi_arabia", "india", "kazakhstan"]
const ALL_NATION_ORDER: Array[String] = [
	"usa",
	"poland",
	"ukraine",
	"russia",
	"iran",
	"china",
	"turkey",
	"saudi_arabia",
	"india",
	"kazakhstan",
]
const DIVISION_TEMPLATES: Array[String] = [
	"mechanized", "armored", "air_assault", "air_defense", "artillery"
]
const DIVISION_SPECS := {
	"mechanized": {"name": "Mechanized", "tag": "MEC", "cost": 200, "turns": 2, "strength": 85},
	"armored": {"name": "Armored", "tag": "ARM", "cost": 260, "turns": 3, "strength": 95},
	"air_assault": {"name": "Air Assault", "tag": "AIR", "cost": 300, "turns": 3, "strength": 90},
	"air_defense": {"name": "Air Defense", "tag": "SAM", "cost": 220, "turns": 2, "strength": 80},
	"artillery": {"name": "Artillery", "tag": "ART", "cost": 240, "turns": 2, "strength": 85},
}
const THEATER_NAMES := {
	"europe": "Eastern Europe",
	"mideast": "Middle East",
	"asia": "East Asia",
}
const REGION_TRAITS := {
	"nato_central": ["C. Europe", 140, 4, "temperate", MapData.MAP_RANDOM, "port", 0, "", 2],
	"poland_reg": ["Poland", 180, 4, "temperate", MapData.MAP_CROSSROADS, "capital", 0, "", 1],
	"west_ukraine":
	["W. Ukraine", 190, 3, "temperate", MapData.MAP_CROSSROADS, "capital", 0, "", 1],
	"east_ukraine": ["E. Ukraine", 130, 2, "temperate", MapData.MAP_CROSSROADS, "", 0, "", 0],
	"west_russia": ["W. Russia", 240, 5, "temperate", MapData.MAP_RANDOM, "capital", 0, "", 2],
	"south_russia":
	["S. Russia", 210, 4, "temperate", MapData.MAP_CROSSROADS, "", 140, "Caspian", 1],
	"levant": ["Anatolia", 160, 3, "desert", MapData.MAP_RIDGE_LINE, "port", 0, "", 1],
	"arabian_gulf": ["Arab. Gulf", 220, 3, "desert", MapData.MAP_RANDOM, "", 180, "Gulf", 0],
	"west_iran": ["W. Iran", 200, 3, "desert", MapData.MAP_RIDGE_LINE, "", 90, "Gulf", 0],
	"central_iran": ["C. Iran", 240, 4, "desert", MapData.MAP_RIDGE_LINE, "capital", 0, "", 2],
	"russian_far_east":
	["Far East", 190, 3, "temperate", MapData.MAP_RIDGE_LINE, "", 120, "Siberia", 0],
	"north_china": ["N. China", 290, 5, "temperate", MapData.MAP_RANDOM, "capital", 0, "", 2],
	"east_china": ["E. China", 260, 5, "temperate", MapData.MAP_CROSSROADS, "", 0, "", 1],
	"taiwan_strait": ["Taiwan", 170, 3, "temperate", MapData.MAP_RANDOM, "", 0, "", 0],
	"japan_pacific": ["Japan", 210, 4, "temperate", MapData.MAP_RANDOM, "port", 0, "", 1],
}


## Returns the 6 belligerent nations plus 4 neutral diplomatic actors.
static func make_nations() -> Dictionary:
	var out := {
		"usa":
		make_nation_entry("usa", "United States", 0, "usa", [61, 143, 250], 420, 300, 140, 60, 20),
		"poland":
		make_nation_entry("poland", "Poland", 0, "poland", [36, 209, 235], 240, 110, 90, 40, 14),
		"ukraine":
		make_nation_entry("ukraine", "Ukraine", 0, "ukraine", [245, 204, 46], 220, 90, 110, 40, 14),
		"russia":
		make_nation_entry("russia", "Russia", 1, "russia", [240, 69, 69], 380, 180, 130, 60, 20),
		"iran": make_nation_entry("iran", "Iran", 1, "iran", [20, 199, 128], 260, 100, 100, 40, 14),
		"china":
		make_nation_entry("china", "China", 1, "china", [250, 122, 36], 400, 260, 160, 60, 20),
	}
	CampaignNeutralData.populate_neutrals(out)
	return out


## Returns the 15 operational theater regions spanning Eastern Europe, Middle East, East Asia.
static func make_regions() -> Array[Dictionary]:
	return [
		_region(
			"nato_central",
			"Central Europe",
			"usa",
			"europe",
			Vector2i(11000, 50500),
			[[5500, 53500], [15000, 54000], [15500, 47500], [6500, 47000]]
		),
		_region(
			"poland_reg",
			"Poland",
			"poland",
			"europe",
			Vector2i(19500, 52200),
			[[15000, 54300], [23500, 54000], [23500, 49200], [15500, 49200]]
		),
		_region(
			"west_ukraine",
			"West Ukraine",
			"ukraine",
			"europe",
			Vector2i(27500, 49600),
			[[23500, 51800], [31500, 51800], [31500, 46200], [23500, 47500]]
		),
		_region(
			"east_ukraine",
			"East Ukraine",
			"ukraine",
			"europe",
			Vector2i(35000, 49500),
			[[31500, 51800], [38500, 51200], [38000, 46800], [31500, 46200]]
		),
		_region(
			"west_russia",
			"Western Russia",
			"russia",
			"europe",
			Vector2i(35500, 55800),
			[[28000, 59500], [44000, 59000], [43500, 51500], [29000, 52000]]
		),
		_region(
			"south_russia",
			"Southern Russia",
			"russia",
			"europe",
			Vector2i(42500, 47800),
			[[38000, 51500], [48000, 51000], [47500, 43000], [38000, 44500]]
		),
		_region(
			"levant",
			"Anatolia & Iraq",
			"usa",
			"mideast",
			Vector2i(40500, 35000),
			[[32500, 39500], [45500, 39000], [46000, 30800], [35000, 31500]]
		),
		_region(
			"arabian_gulf",
			"Arabian Gulf",
			"usa",
			"mideast",
			Vector2i(49500, 25500),
			[[43000, 30500], [54500, 26800], [54000, 21500], [43500, 22000]]
		),
		_region(
			"west_iran",
			"Western Iran",
			"iran",
			"mideast",
			Vector2i(48000, 34000),
			[[45500, 39200], [51200, 38500], [51000, 29000], [46000, 29500]]
		),
		_region(
			"central_iran",
			"Central Iran",
			"iran",
			"mideast",
			Vector2i(54000, 32000),
			[[51200, 38500], [60500, 37500], [59500, 25500], [51000, 27000]]
		),
		_region(
			"russian_far_east",
			"Russian Far East",
			"russia",
			"asia",
			Vector2i(130000, 48000),
			[[118000, 56000], [140000, 55000], [136000, 42000], [124000, 43000]]
		),
		_region(
			"north_china",
			"North China",
			"china",
			"asia",
			Vector2i(120500, 42000),
			[[111000, 48000], [129000, 48500], [126000, 36500], [111000, 36500]]
		),
		_region(
			"east_china",
			"East China Coast",
			"china",
			"asia",
			Vector2i(117500, 29000),
			[[111000, 36500], [122500, 35000], [120500, 22000], [110500, 22000]]
		),
		_region(
			"taiwan_strait",
			"Taiwan & Ryukyu",
			"usa",
			"asia",
			Vector2i(124500, 25500),
			[[120000, 28000], [130000, 28500], [129500, 21800], [119800, 21800]]
		),
		_region(
			"japan_pacific",
			"Japan & Guam",
			"usa",
			"asia",
			Vector2i(140000, 31000),
			[[131000, 41000], [147000, 40000], [147000, 12000], [135000, 24000]]
		),
	]


## Returns the 19 border adjacency / rail link pairs between operational regions.
static func make_links() -> Array[Array]:
	return [
		["nato_central", "poland_reg"],
		["poland_reg", "west_ukraine"],
		["poland_reg", "west_russia"],
		["west_ukraine", "east_ukraine"],
		["west_ukraine", "west_russia"],
		["east_ukraine", "west_russia"],
		["east_ukraine", "south_russia"],
		["west_russia", "south_russia"],
		["south_russia", "west_iran"],
		["levant", "west_iran"],
		["levant", "arabian_gulf"],
		["arabian_gulf", "west_iran"],
		["arabian_gulf", "central_iran"],
		["west_iran", "central_iran"],
		["russian_far_east", "north_china"],
		["russian_far_east", "japan_pacific"],
		["north_china", "east_china"],
		["east_china", "taiwan_strait"],
		["taiwan_strait", "japan_pacific"],
	]


## Returns starting regional divisions across all 6 nations.
static func make_divisions() -> Array[Dictionary]:
	return [
		_div(1, "US V Corps", "usa", "nato_central", "armored", 90),
		_div(2, "PL 18th Mech", "poland", "poland_reg", "mechanized", 85),
		_div(3, "UA Donbas Group", "ukraine", "east_ukraine", "armored", 95),
		_div(4, "UA Kyiv Reserve", "ukraine", "west_ukraine", "mechanized", 75),
		_div(5, "RU Western Group", "russia", "west_russia", "armored", 100),
		_div(6, "RU Southern Group", "russia", "south_russia", "mechanized", 90),
		_div(7, "US CENTCOM Corps", "usa", "levant", "air_assault", 90),
		_div(8, "US Gulf Task Force", "usa", "arabian_gulf", "armored", 85),
		_div(9, "IR Western Corps", "iran", "west_iran", "mechanized", 90),
		_div(10, "IR Tehran Guard", "iran", "central_iran", "armored", 80),
		_div(11, "CN Eastern Theater", "china", "east_china", "air_assault", 100),
		_div(12, "CN Northern Group", "china", "north_china", "armored", 85),
		_div(13, "RU Pacific Corps", "russia", "russian_far_east", "mechanized", 75),
		_div(14, "US 7th Fleet / MEF", "usa", "taiwan_strait", "air_assault", 95),
		_div(15, "US Pacific Reserve", "usa", "japan_pacific", "armored", 80),
	]


## Returns the player-readable label for a division template kind.
static func template_name(kind: String) -> String:
	var spec: Dictionary = DIVISION_SPECS.get(kind, DIVISION_SPECS["armored"])
	return str(spec["name"])


## Returns the 3-letter tactical tag for a division template kind.
static func template_tag(kind: String) -> String:
	var spec: Dictionary = DIVISION_SPECS.get(kind, DIVISION_SPECS["armored"])
	return str(spec["tag"])


## Returns the spec dictionary (cost, turns, strength, name, tag) for a division template.
static func template_spec(kind: String) -> Dictionary:
	return DIVISION_SPECS.get(kind, DIVISION_SPECS["armored"]) as Dictionary


## Returns the preferred reinforcement target region for ally_nation when aligned with team.
static func reinforce_region_for(ally_nation: String, team: int) -> String:
	return CampaignNeutralData.reinforce_region_for(ally_nation, team)


## Returns the preferred division template kind sent by ally_nation as reinforcements.
static func reinforce_kind_for(ally_nation: String) -> String:
	return CampaignNeutralData.reinforce_kind_for(ally_nation)


## Returns starting relation of neutral_id toward coalition team (0 = Blue, 1 = Red).
static func neutral_initial_relation(neutral_id: String, team: int) -> int:
	return CampaignNeutralData.initial_relation(neutral_id, team)


## Builds one nation state dictionary for belligerent or neutral actors.
static func make_nation_entry(
	nid: String,
	title: String,
	team: int,
	battle_faction: String,
	color_rgb: Array[int],
	cash: int,
	base_gdp: int,
	base_imports: int,
	influence: int = 40,
	influence_regen: int = 14
) -> Dictionary:
	return {
		"id": nid,
		"name": title,
		"team": team,
		"battle_faction": battle_faction,
		"color_rgb": color_rgb,
		"treasury": cash,
		"base_gdp": base_gdp,
		"gdp": base_gdp,
		"oil_income": 0,
		"industry_level": 0,
		"base_imports": base_imports,
		"imports": base_imports,
		"sanctioned": false,
		"income": 0,
		"strike_used": false,
		"influence": influence,
		"influence_regen": influence_regen,
		"is_neutral_actor": false,
		"theater": "",
		"center_mdeg": Vector2i.ZERO,
		"div_kind": "mechanized",
	}


static func _region(
	rid: String,
	title: String,
	owner_nation: String,
	theater: String,
	center_mdeg: Vector2i,
	poly_pairs: Array
) -> Dictionary:
	var poly: Array[Vector2i] = []
	for p: Array in poly_pairs:
		poly.append(Vector2i(int(p[0]), int(p[1])))
	var t: Array = REGION_TRAITS[rid]
	var gdp_val := int(t[1])
	var oil_val := int(t[6])
	var hub := str(t[5])
	var queue: Array[Dictionary] = []
	return {
		"id": rid,
		"name": title,
		"short_name": str(t[0]),
		"owner": owner_nation,
		"theater": theater,
		"center_mdeg": center_mdeg,
		"poly_mdeg": poly,
		"gdp": gdp_val,
		"income": gdp_val + oil_val,
		"rail_cap": int(t[2]),
		"biome": str(t[3]),
		"battle_map": str(t[4]),
		"supply_hub": hub,
		"oil_output": oil_val,
		"oil_basin": str(t[7]),
		"factories": int(t[8]),
		"supplied": true,
		"supply_source": rid if hub != "" else "",
		"cut_penalty": 0,
		"production_queue": queue,
	}


static func _div(
	div_id: int, title: String, owner_nation: String, reg_id: String, kind: String, strength: int
) -> Dictionary:
	return {
		"id": div_id,
		"name": title,
		"owner": owner_nation,
		"region": reg_id,
		"kind": kind,
		"strength": strength,
		"max_strength": 100,
		"moved": false,
	}
