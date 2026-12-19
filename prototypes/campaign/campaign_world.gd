class_name CampaignWorld
extends RefCounted
## Real-world strategic dataset shared by all three campaign prototypes.
## Coordinates are real WGS-84 (longitude, latitude) degrees.

const OUTLINE_PATH := "res://prototypes/campaign/world_outline.json"


## Loads the simplified Natural Earth outline JSON once.
static func load_outline() -> Dictionary:
	var raw: String = FileAccess.get_file_as_string(OUTLINE_PATH)
	if raw.is_empty():
		return {"land": [], "nations": {}, "borders": []}
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary:
		return parsed as Dictionary
	return {"land": [], "nations": {}, "borders": []}


## Returns the 6 playable/AI nations across Blue (team 0) and Red (team 1) coalitions.
static func make_nations() -> Dictionary:
	return {
		"usa": _nation("usa", "United States", 0, Color(0.24, 0.56, 0.98), 420),
		"poland": _nation("poland", "Poland", 0, Color(0.14, 0.82, 0.92), 240),
		"ukraine": _nation("ukraine", "Ukraine", 0, Color(0.96, 0.80, 0.18), 220),
		"russia": _nation("russia", "Russia", 1, Color(0.94, 0.27, 0.27), 380),
		"iran": _nation("iran", "Iran", 1, Color(0.08, 0.78, 0.50), 260),
		"china": _nation("china", "China", 1, Color(0.98, 0.48, 0.14), 400),
	}


## Returns real-coordinate cities, oil fields, ports, and airbases across 3 theaters.
static func make_nodes() -> Array[Dictionary]:
	return [
		_node("norfolk", "Norfolk Naval", "usa", "capital", -76.3, 36.9, "global"),
		_node("sandiego", "San Diego", "usa", "port", -117.2, 32.7, "global"),
		_node("ramstein", "Ramstein AB", "usa", "airbase", 7.6, 49.4, "europe"),
		_node("gdansk", "Gdansk Port", "poland", "port", 18.6, 54.4, "europe"),
		_node("warsaw", "Warsaw", "poland", "capital", 21.0, 52.2, "europe"),
		_node("rzeszow", "Rzeszow Hub", "poland", "airbase", 22.0, 50.0, "europe"),
		_node("lviv", "Lviv", "ukraine", "city", 24.0, 49.8, "europe"),
		_node("kyiv", "Kyiv", "ukraine", "capital", 30.5, 50.4, "europe"),
		_node("odesa", "Odesa Port", "ukraine", "port", 30.7, 46.5, "europe"),
		_node("kharkiv", "Kharkiv", "ukraine", "city", 36.2, 50.0, "europe"),
		_node("kaliningrad", "Kaliningrad", "russia", "port", 20.5, 54.7, "europe"),
		_node("smolensk", "Smolensk", "russia", "city", 32.0, 54.8, "europe"),
		_node("moscow", "Moscow", "russia", "capital", 37.6, 55.8, "europe"),
		_node("rostov", "Rostov-on-Don", "russia", "city", 39.7, 47.2, "europe"),
		_node("volgograd", "Volgograd", "russia", "oil", 44.5, 48.7, "europe"),
		_node("incirlik", "Incirlik AB", "usa", "airbase", 35.4, 37.0, "mideast"),
		_node("baghdad", "Baghdad", "usa", "city", 44.4, 33.3, "mideast"),
		_node("dhahran", "Dhahran", "usa", "oil", 50.1, 26.3, "mideast"),
		_node("doha", "Al Udeid AB", "usa", "airbase", 51.5, 25.3, "mideast"),
		_node("basra", "Basra", "iran", "oil", 47.8, 30.5, "mideast"),
		_node("tabriz", "Tabriz", "iran", "city", 46.3, 38.1, "mideast"),
		_node("tehran", "Tehran", "iran", "capital", 51.4, 35.7, "mideast"),
		_node("isfahan", "Isfahan", "iran", "city", 51.7, 32.7, "mideast"),
		_node("bandar", "Bandar Abbas", "iran", "port", 56.3, 27.2, "mideast"),
		_node("novosibirsk", "Novosibirsk", "russia", "oil", 82.9, 55.0, "asia"),
		_node("vladivostok", "Vladivostok", "russia", "port", 131.9, 43.1, "asia"),
		_node("beijing", "Beijing", "china", "capital", 116.4, 39.9, "asia"),
		_node("shenyang", "Shenyang", "china", "city", 123.4, 41.8, "asia"),
		_node("daqing", "Daqing", "china", "oil", 125.1, 46.6, "asia"),
		_node("shanghai", "Shanghai", "china", "port", 121.5, 31.2, "asia"),
		_node("fuzhou", "Fuzhou AB", "china", "airbase", 119.3, 26.1, "asia"),
		_node("guangzhou", "Guangzhou", "china", "city", 113.3, 23.1, "asia"),
		_node("taipei", "Taipei", "usa", "port", 121.5, 25.0, "asia"),
		_node("okinawa", "Kadena AB", "usa", "airbase", 127.7, 26.3, "asia"),
		_node("yokosuka", "Yokosuka", "usa", "port", 139.7, 35.3, "asia"),
		_node("guam", "Andersen AB", "usa", "airbase", 144.8, 13.5, "asia"),
	]


## Returns real road, rail, and sea/airlift edges joining the strategic nodes.
static func make_edges() -> Array[Dictionary]:
	return [
		_edge("norfolk", "sandiego", "rail"),
		_edge("norfolk", "ramstein", "sea"),
		_edge("ramstein", "warsaw", "rail"),
		_edge("ramstein", "rzeszow", "rail"),
		_edge("ramstein", "incirlik", "sea"),
		_edge("gdansk", "warsaw", "rail"),
		_edge("gdansk", "kaliningrad", "road"),
		_edge("warsaw", "rzeszow", "rail"),
		_edge("warsaw", "kaliningrad", "road"),
		_edge("warsaw", "lviv", "road"),
		_edge("rzeszow", "lviv", "rail"),
		_edge("lviv", "kyiv", "rail"),
		_edge("lviv", "odesa", "road"),
		_edge("kyiv", "kharkiv", "rail"),
		_edge("kyiv", "odesa", "rail"),
		_edge("kyiv", "smolensk", "road"),
		_edge("kharkiv", "moscow", "rail"),
		_edge("kharkiv", "rostov", "road"),
		_edge("odesa", "rostov", "road"),
		_edge("odesa", "incirlik", "sea"),
		_edge("smolensk", "moscow", "rail"),
		_edge("moscow", "rostov", "rail"),
		_edge("moscow", "volgograd", "rail"),
		_edge("rostov", "volgograd", "rail"),
		_edge("volgograd", "tabriz", "road"),
		_edge("incirlik", "baghdad", "road"),
		_edge("incirlik", "tabriz", "road"),
		_edge("incirlik", "doha", "sea"),
		_edge("baghdad", "basra", "rail"),
		_edge("baghdad", "dhahran", "road"),
		_edge("baghdad", "tabriz", "road"),
		_edge("dhahran", "doha", "rail"),
		_edge("dhahran", "basra", "road"),
		_edge("doha", "bandar", "sea"),
		_edge("doha", "guam", "sea"),
		_edge("basra", "isfahan", "road"),
		_edge("basra", "tehran", "rail"),
		_edge("tabriz", "tehran", "rail"),
		_edge("tehran", "isfahan", "rail"),
		_edge("isfahan", "bandar", "rail"),
		_edge("moscow", "novosibirsk", "rail"),
		_edge("volgograd", "novosibirsk", "rail"),
		_edge("novosibirsk", "daqing", "rail"),
		_edge("novosibirsk", "vladivostok", "rail"),
		_edge("daqing", "vladivostok", "rail"),
		_edge("daqing", "shenyang", "rail"),
		_edge("vladivostok", "shenyang", "road"),
		_edge("vladivostok", "yokosuka", "sea"),
		_edge("shenyang", "beijing", "rail"),
		_edge("beijing", "shanghai", "rail"),
		_edge("beijing", "guangzhou", "rail"),
		_edge("shanghai", "fuzhou", "rail"),
		_edge("fuzhou", "guangzhou", "rail"),
		_edge("fuzhou", "taipei", "sea"),
		_edge("shanghai", "okinawa", "sea"),
		_edge("taipei", "okinawa", "sea"),
		_edge("okinawa", "yokosuka", "sea"),
		_edge("okinawa", "guam", "sea"),
		_edge("yokosuka", "guam", "sea"),
		_edge("guam", "sandiego", "sea"),
	]


## Returns starting field armies placed across all 3 theaters for Variants A & B.
static func make_armies() -> Array[Dictionary]:
	return [
		_army(1, "US V Corps", "usa", "ramstein", 90),
		_army(2, "US 3rd Armored", "usa", "baghdad", 85),
		_army(3, "US 5th Fleet Task", "usa", "doha", 80),
		_army(4, "US 7th Fleet", "usa", "okinawa", 95),
		_army(5, "US 3rd MEF", "usa", "taipei", 75),
		_army(6, "PL 18th Mech", "poland", "warsaw", 75),
		_army(7, "PL 12th Division", "poland", "rzeszow", 65),
		_army(8, "UA 93rd Brigade", "ukraine", "kyiv", 80),
		_army(9, "UA East Group", "ukraine", "kharkiv", 70),
		_army(10, "RU 1st Guards Tank", "russia", "smolensk", 90),
		_army(11, "RU Southern Group", "russia", "rostov", 85),
		_army(12, "RU Baltic Corps", "russia", "kaliningrad", 60),
		_army(13, "RU Pacific Group", "russia", "vladivostok", 75),
		_army(14, "IR IRGC 1st Corps", "iran", "tehran", 80),
		_army(15, "IR Gulf Division", "iran", "basra", 70),
		_army(16, "IR Strait Force", "iran", "bandar", 65),
		_army(17, "CN Eastern Theater", "china", "fuzhou", 95),
		_army(18, "CN Northern Group", "china", "beijing", 85),
		_army(19, "CN 72nd Group Army", "china", "shanghai", 80),
	]


## Returns income per turn for a node kind.
static func node_income(kind: String) -> int:
	match kind:
		"capital":
			return 120
		"oil":
			return 150
		"port":
			return 80
		"airbase":
			return 50
		_:
			return 70


static func _nation(id: String, title: String, team: int, color: Color, cash: int) -> Dictionary:
	return {
		"id": id,
		"name": title,
		"team": team,
		"color": color,
		"treasury": cash,
		"income": 0,
	}


static func _node(
	id: String, title: String, owner: String, kind: String, lon: float, lat: float, theater: String
) -> Dictionary:
	return {
		"id": id,
		"name": title,
		"owner": owner,
		"kind": kind,
		"lon": lon,
		"lat": lat,
		"theater": theater,
		"depot": kind == "capital",
	}


static func _edge(a: String, b: String, kind: String) -> Dictionary:
	return {"a": a, "b": b, "kind": kind}


static func _army(
	id: int, title: String, owner: String, node_id: String, strength: int
) -> Dictionary:
	return {
		"id": id,
		"name": title,
		"owner": owner,
		"node": node_id,
		"strength": strength,
		"max_strength": 100,
		"mp": 3,
		"supplied": true,
		"supply_pct": 100,
		"moved": false,
	}
