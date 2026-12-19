class_name CampaignRegions
extends RefCounted
## Operational regions, neighbor links, and starting divisions for Variant C (Fronts).


## Returns the 15 operational theater regions spanning Eastern Europe, Middle East, East Asia.
static func make_regions() -> Array[Dictionary]:
	return [
		_r(
			"nato_central",
			"Central Europe",
			"usa",
			Vector2(11.0, 50.5),
			[[5.5, 53.5], [15.0, 54.0], [15.5, 47.5], [6.5, 47.0]],
			140,
			4
		),
		_r(
			"poland_reg",
			"Poland",
			"poland",
			Vector2(19.5, 52.2),
			[[15.0, 54.3], [23.5, 54.0], [23.5, 49.2], [15.5, 49.2]],
			180,
			4
		),
		_r(
			"west_ukraine",
			"West Ukraine",
			"ukraine",
			Vector2(27.5, 49.6),
			[[23.5, 51.8], [31.5, 51.8], [31.5, 46.2], [23.5, 47.5]],
			190,
			3
		),
		_r(
			"east_ukraine",
			"East Ukraine",
			"ukraine",
			Vector2(35.0, 49.5),
			[[31.5, 51.8], [38.5, 51.2], [38.0, 46.8], [31.5, 46.2]],
			130,
			2
		),
		_r(
			"west_russia",
			"Western Russia",
			"russia",
			Vector2(35.5, 55.8),
			[[28.0, 59.5], [44.0, 59.0], [43.5, 51.5], [29.0, 52.0]],
			240,
			5
		),
		_r(
			"south_russia",
			"Southern Russia",
			"russia",
			Vector2(42.5, 47.8),
			[[38.0, 51.5], [48.0, 51.0], [47.5, 43.0], [38.0, 44.5]],
			210,
			4
		),
		_r(
			"levant",
			"Anatolia & Iraq",
			"usa",
			Vector2(40.5, 35.0),
			[[32.5, 39.5], [45.5, 39.0], [46.0, 30.8], [35.0, 31.5]],
			160,
			3
		),
		_r(
			"arabian_gulf",
			"Arabian Gulf",
			"usa",
			Vector2(49.5, 25.5),
			[[43.0, 30.5], [54.5, 26.8], [54.0, 21.5], [43.5, 22.0]],
			220,
			3
		),
		_r(
			"west_iran",
			"Western Iran",
			"iran",
			Vector2(48.0, 34.0),
			[[45.5, 39.2], [51.2, 38.5], [51.0, 29.0], [46.0, 29.5]],
			200,
			3
		),
		_r(
			"central_iran",
			"Central Iran",
			"iran",
			Vector2(54.0, 32.0),
			[[51.2, 38.5], [60.5, 37.5], [59.5, 25.5], [51.0, 27.0]],
			240,
			4
		),
		_r(
			"russian_far_east",
			"Russian Far East",
			"russia",
			Vector2(130.0, 48.0),
			[[118.0, 56.0], [140.0, 55.0], [136.0, 42.0], [124.0, 43.0]],
			190,
			3
		),
		_r(
			"north_china",
			"North China",
			"china",
			Vector2(120.5, 42.0),
			[[111.0, 48.0], [129.0, 48.5], [126.0, 36.5], [111.0, 36.5]],
			290,
			5
		),
		_r(
			"east_china",
			"East China Coast",
			"china",
			Vector2(117.5, 29.0),
			[[111.0, 36.5], [122.5, 35.0], [120.5, 22.0], [110.5, 22.0]],
			260,
			5
		),
		_r(
			"taiwan_strait",
			"Taiwan & Ryukyu",
			"usa",
			Vector2(124.5, 25.5),
			[[120.0, 28.0], [130.0, 28.5], [129.5, 21.8], [119.8, 21.8]],
			170,
			3
		),
		_r(
			"japan_pacific",
			"Japan & Guam",
			"usa",
			Vector2(140.0, 31.0),
			[[131.0, 41.0], [147.0, 40.0], [147.0, 12.0], [135.0, 24.0]],
			210,
			4
		),
	]


## Returns border adjacency pairs between operational regions.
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


## Returns starting regional army groups across all 6 nations for Variant C.
static func make_armies() -> Array[Dictionary]:
	return [
		_a(1, "US V Corps", "usa", "nato_central", 90),
		_a(2, "PL 18th Mech", "poland", "poland_reg", 85),
		_a(3, "UA Donbas Group", "ukraine", "east_ukraine", 95),
		_a(4, "UA Kyiv Reserve", "ukraine", "west_ukraine", 75),
		_a(5, "RU Western Group", "russia", "west_russia", 100),
		_a(6, "RU Southern Group", "russia", "south_russia", 90),
		_a(7, "US CENTCOM Corps", "usa", "levant", 90),
		_a(8, "US Gulf Task Force", "usa", "arabian_gulf", 85),
		_a(9, "IR Western Corps", "iran", "west_iran", 90),
		_a(10, "IR Tehran Guard", "iran", "central_iran", 80),
		_a(11, "CN Eastern Theater", "china", "east_china", 100),
		_a(12, "CN Northern Group", "china", "north_china", 85),
		_a(13, "RU Pacific Corps", "russia", "russian_far_east", 75),
		_a(14, "US 7th Fleet / MEF", "usa", "taiwan_strait", 95),
		_a(15, "US Pacific Reserve", "usa", "japan_pacific", 80),
	]


static func _r(
	id: String,
	title: String,
	owner: String,
	center: Vector2,
	poly_pairs: Array,
	income: int,
	rail_cap: int
) -> Dictionary:
	var poly: Array[Vector2] = []
	for p: Array in poly_pairs:
		poly.append(Vector2(float(p[0]), float(p[1])))
	return {
		"id": id,
		"name": title,
		"owner": owner,
		"center": center,
		"poly": poly,
		"income": income,
		"rail_cap": rail_cap,
	}


static func _a(id: int, title: String, owner: String, reg_id: String, strength: int) -> Dictionary:
	return {
		"id": id,
		"name": title,
		"owner": owner,
		"region": reg_id,
		"strength": strength,
		"moved": false,
	}
