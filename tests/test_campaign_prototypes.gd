extends TestCase
## Headless tests verifying all 3 campaign prototypes (data, logistics, combat, AI, scenes).


## Verifies Natural Earth outline JSON, 6 nations, real-coordinate nodes, and graph edges.
func test_campaign_world_outline_and_data_valid() -> void:
	var outline := CampaignWorld.load_outline()
	var land: Array = outline.get("land", [])
	var nation_polys: Dictionary = outline.get("nations", {})
	check(land.size() > 50, "world_outline.json should contain Natural Earth land polygons")
	for nid: String in ["usa", "poland", "ukraine", "russia", "iran", "china"]:
		check(nation_polys.has(nid), "missing nation outline for %s" % nid)

	var g := CampaignGraph.new()
	g.reset(7)
	check_eq(g.nations.size(), 6, "expected 6 nations")
	check(g.nodes.size() >= 30, "expected >= 30 real-world nodes across 3 theaters")
	for e: Dictionary in g.edges:
		check(g.nodes_by_id.has(e["a"] as String), "edge endpoint a must exist")
		check(g.nodes_by_id.has(e["b"] as String), "edge endpoint b must exist")


## Verifies Variant A: rail is 3x faster than road, cut-off armies lose strength, economy ticks.
func test_campaign_variant_a_rail_movement_and_supply_cut() -> void:
	var scene: Control = (
		(load("res://prototypes/campaign/rail_network.tscn") as PackedScene).instantiate()
	)
	tree.root.add_child(scene)
	await tree.process_frame

	var graph: CampaignGraph = scene.get("graph") as CampaignGraph
	var us_corps := graph.find_army(1)
	check_eq(us_corps["node"] as String, "ramstein", "US V Corps starts at Ramstein AB")
	var reach := graph.reachable_nodes(us_corps, 1, 3, 2)
	check(reach.has("lviv"), "rail (1 MP/edge) should reach Lviv in 2 hops from Ramstein")
	check(reach.has("kyiv"), "rail (1 MP/edge) should reach Kyiv in 3 hops from Ramstein")

	var baltic := graph.find_army(12)
	check(not bool(baltic["supplied"]), "Kaliningrad exclave should start cut off")
	var before_cash: int = int((graph.nations["usa"] as Dictionary)["treasury"])
	var before_str: int = int(baltic["strength"])

	scene.call("select_army", 1)
	check(bool(scene.call("command_move", "rzeszow")), "US V Corps moves to Rzeszow")
	scene.call("end_turn")
	check_eq(int(scene.get("turn")), 2, "turn advances to 2")
	var after_cash: int = int((graph.nations["usa"] as Dictionary)["treasury"])
	check(after_cash > before_cash, "economy tick pays USA income")
	if not graph.find_army(12).is_empty():
		check(int(baltic["strength"]) < before_str, "cut-off army loses strength on end_turn")

	scene.queue_free()
	await tree.process_frame


## Verifies Variant B: depot radius supply, building a forward depot, and convoy raiding.
func test_campaign_variant_b_depot_radius_and_convoy_raid() -> void:
	var scene: Control = (
		(load("res://prototypes/campaign/supply_range.tscn") as PackedScene).instantiate()
	)
	tree.root.add_child(scene)
	await tree.process_frame

	var graph: CampaignGraph = scene.get("graph") as CampaignGraph
	var baghdad_army := graph.find_army(2)
	check(bool(baghdad_army.get("raided", false)), "Baghdad convoy starts raided by Iran")

	var cash_before: int = int((graph.nations["usa"] as Dictionary)["treasury"])
	check(bool(scene.call("build_depot", "usa", "baghdad")), "USA builds forward depot")
	check_eq(
		int((graph.nations["usa"] as Dictionary)["treasury"]),
		cash_before - 180,
		"building depot deducts $180"
	)
	check(bool(baghdad_army["supplied"]), "Baghdad depot puts local US army in supply")

	scene.call("end_turn")
	check_eq(int(scene.get("turn")), 2, "Variant B turn advances cleanly")
	scene.queue_free()
	await tree.process_frame


## Verifies Variant C: active fronts, front pushing, rail upgrades, and regional redeployment.
func test_campaign_variant_c_fronts_push_and_rail_capacity() -> void:
	var scene: Control = (
		(load("res://prototypes/campaign/fronts.tscn") as PackedScene).instantiate()
	)
	tree.root.add_child(scene)
	await tree.process_frame

	var fronts: Array = scene.get("fronts") as Array
	check(fronts.size() > 5, "Variant C generates active fronts across all 3 theaters")
	var sup_before: int = int(scene.call("region_supply_pct", "east_ukraine"))
	check(sup_before < 100, "East Ukraine starts supply-constrained by rail cap 2")

	var regions_by_id: Dictionary = scene.get("regions_by_id") as Dictionary
	var before_cap: int = int((regions_by_id["east_ukraine"] as Dictionary)["rail_cap"])
	check(bool(scene.call("upgrade_rail", "east_ukraine")), "upgrading rail succeeds")
	check_eq(
		int((regions_by_id["east_ukraine"] as Dictionary)["rail_cap"]),
		before_cap + 2,
		"rail upgrade adds +2 capacity"
	)
	check(
		int(scene.call("region_supply_pct", "east_ukraine")) > sup_before,
		"rail upgrade raises regional front supply %"
	)

	check(bool(scene.call("redeploy_army", 1, "poland_reg")), "rail-redeploys US V Corps")
	var push_res: Dictionary = scene.call("push_front", 0, 0) as Dictionary
	check(push_res.has("delta"), "push_front resolves battle and returns delta")
	scene.call("end_turn")
	check_eq(int(scene.get("turn")), 2, "Variant C turn advances cleanly")

	scene.queue_free()
	await tree.process_frame
