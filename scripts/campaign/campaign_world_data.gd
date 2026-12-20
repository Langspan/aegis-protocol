## Deterministic integer strategic dataset for Campaign Fronts (Variant C).
## Coordinates are WGS-84 milli-degrees (1000 = 1 deg) so CampaignSim uses integers only.
class_name CampaignWorldData
extends RefCounted

const COORD_SCALE := 1000
const NATION_ORDER: Array[String] = ["usa", "poland", "ukraine", "russia", "iran", "china"]
const DIVISION_TEMPLATES: Array[String] = ["mechanized", "armored", "air_assault"]
const DIVISION_TEMPLATE_NAMES := {
	"mechanized": "Mechanized",
	"armored": "Armored",
	"air_assault": "Air Assault",
}
const THEATER_NAMES := {
	"europe": "Eastern Europe",
	"mideast": "Middle East",
	"asia": "East Asia",
}


## Returns the 6 nations across Blue (team 0) and Red (team 1) coalitions.
static func make_nations() -> Dictionary:
	return {
		"usa": _nation("usa", "United States", 0, "usa", [61, 143, 250], 420),
		"poland": _nation("poland", "Poland", 0, "usa", [36, 209, 235], 240),
		"ukraine": _nation("ukraine", "Ukraine", 0, "usa", [245, 204, 46], 220),
		"russia": _nation("russia", "Russia", 1, "russia", [240, 69, 69], 380),
		"iran": _nation("iran", "Iran", 1, "russia", [20, 199, 128], 260),
		"china": _nation("china", "China", 1, "russia", [250, 122, 36], 400),
	}


## Returns the 15 operational theater regions spanning Eastern Europe, Middle East, East Asia.
static func make_regions() -> Array[Dictionary]:
	return [
		_region(
			"nato_central",
			"Central Europe",
			"usa",
			"europe",
			Vector2i(11000, 50500),
			[[5500, 53500], [15000, 54000], [15500, 47500], [6500, 47000]],
			140,
			4,
			"temperate",
			MapData.MAP_RANDOM
		),
		_region(
			"poland_reg",
			"Poland",
			"poland",
			"europe",
			Vector2i(19500, 52200),
			[[15000, 54300], [23500, 54000], [23500, 49200], [15500, 49200]],
			180,
			4,
			"temperate",
			MapData.MAP_CROSSROADS
		),
		_region(
			"west_ukraine",
			"West Ukraine",
			"ukraine",
			"europe",
			Vector2i(27500, 49600),
			[[23500, 51800], [31500, 51800], [31500, 46200], [23500, 47500]],
			190,
			3,
			"temperate",
			MapData.MAP_CROSSROADS
		),
		_region(
			"east_ukraine",
			"East Ukraine",
			"ukraine",
			"europe",
			Vector2i(35000, 49500),
			[[31500, 51800], [38500, 51200], [38000, 46800], [31500, 46200]],
			130,
			2,
			"temperate",
			MapData.MAP_CROSSROADS
		),
		_region(
			"west_russia",
			"Western Russia",
			"russia",
			"europe",
			Vector2i(35500, 55800),
			[[28000, 59500], [44000, 59000], [43500, 51500], [29000, 52000]],
			240,
			5,
			"temperate",
			MapData.MAP_RANDOM
		),
		_region(
			"south_russia",
			"Southern Russia",
			"russia",
			"europe",
			Vector2i(42500, 47800),
			[[38000, 51500], [48000, 51000], [47500, 43000], [38000, 44500]],
			210,
			4,
			"temperate",
			MapData.MAP_CROSSROADS
		),
		_region(
			"levant",
			"Anatolia & Iraq",
			"usa",
			"mideast",
			Vector2i(40500, 35000),
			[[32500, 39500], [45500, 39000], [46000, 30800], [35000, 31500]],
			160,
			3,
			"desert",
			MapData.MAP_RIDGE_LINE
		),
		_region(
			"arabian_gulf",
			"Arabian Gulf",
			"usa",
			"mideast",
			Vector2i(49500, 25500),
			[[43000, 30500], [54500, 26800], [54000, 21500], [43500, 22000]],
			220,
			3,
			"desert",
			MapData.MAP_RANDOM
		),
		_region(
			"west_iran",
			"Western Iran",
			"iran",
			"mideast",
			Vector2i(48000, 34000),
			[[45500, 39200], [51200, 38500], [51000, 29000], [46000, 29500]],
			200,
			3,
			"desert",
			MapData.MAP_RIDGE_LINE
		),
		_region(
			"central_iran",
			"Central Iran",
			"iran",
			"mideast",
			Vector2i(54000, 32000),
			[[51200, 38500], [60500, 37500], [59500, 25500], [51000, 27000]],
			240,
			4,
			"desert",
			MapData.MAP_RIDGE_LINE
		),
		_region(
			"russian_far_east",
			"Russian Far East",
			"russia",
			"asia",
			Vector2i(130000, 48000),
			[[118000, 56000], [140000, 55000], [136000, 42000], [124000, 43000]],
			190,
			3,
			"temperate",
			MapData.MAP_RIDGE_LINE
		),
		_region(
			"north_china",
			"North China",
			"china",
			"asia",
			Vector2i(120500, 42000),
			[[111000, 48000], [129000, 48500], [126000, 36500], [111000, 36500]],
			290,
			5,
			"temperate",
			MapData.MAP_RANDOM
		),
		_region(
			"east_china",
			"East China Coast",
			"china",
			"asia",
			Vector2i(117500, 29000),
			[[111000, 36500], [122500, 35000], [120500, 22000], [110500, 22000]],
			260,
			5,
			"temperate",
			MapData.MAP_CROSSROADS
		),
		_region(
			"taiwan_strait",
			"Taiwan & Ryukyu",
			"usa",
			"asia",
			Vector2i(124500, 25500),
			[[120000, 28000], [130000, 28500], [129500, 21800], [119800, 21800]],
			170,
			3,
			"temperate",
			MapData.MAP_RANDOM
		),
		_region(
			"japan_pacific",
			"Japan & Guam",
			"usa",
			"asia",
			Vector2i(140000, 31000),
			[[131000, 41000], [147000, 40000], [147000, 12000], [135000, 24000]],
			210,
			4,
			"temperate",
			MapData.MAP_RANDOM
		),
	]


## Returns the 19 border adjacency pairs between operational regions.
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
	return str(DIVISION_TEMPLATE_NAMES.get(kind, "Armored"))


static func _nation(
	nid: String, title: String, team: int, battle_faction: String, color_rgb: Array[int], cash: int
) -> Dictionary:
	return {
		"id": nid,
		"name": title,
		"team": team,
		"battle_faction": battle_faction,
		"color_rgb": color_rgb,
		"treasury": cash,
		"income": 0,
	}


static func _region(
	rid: String,
	title: String,
	owner_nation: String,
	theater: String,
	center_mdeg: Vector2i,
	poly_pairs: Array,
	income: int,
	rail_cap: int,
	biome: String,
	battle_map: String
) -> Dictionary:
	var poly: Array[Vector2i] = []
	for p: Array in poly_pairs:
		poly.append(Vector2i(int(p[0]), int(p[1])))
	return {
		"id": rid,
		"name": title,
		"owner": owner_nation,
		"theater": theater,
		"center_mdeg": center_mdeg,
		"poly_mdeg": poly,
		"income": income,
		"rail_cap": rail_cap,
		"biome": biome,
		"battle_map": battle_map,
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
