## Verifies hand-made skirmish maps: JSON loading, exact mirror symmetry, reachability,
## StartMenu picker wiring, AI-vs-AI completion across 3 seeds, and lockstep determinism.
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"
const HANDMADE_MAPS: Array[String] = [MapData.MAP_CROSSROADS, MapData.MAP_RIDGE_LINE]
const MAX_MATCH_TICKS := 20 * 60 * Rules.TICKS_PER_SECOND


func test_handmade_maps_load_mirror_and_reachability() -> void:
	var rand_map := MapData.load_map(MapData.MAP_RANDOM, 7)
	check_eq(rand_map.map_id, MapData.MAP_RANDOM, "random id uses seeded generator")
	check(MapLoader.is_mirrored(rand_map), "random map mirrors cleanly")

	for map_id: String in HANDMADE_MAPS:
		var map := MapData.load_map(map_id, 7)
		check_eq(map.map_id, map_id, "%s loaded with matching id" % map_id)
		check_eq(map.width, MapData.SIZE, "%s width is 96" % map_id)
		check_eq(map.height, MapData.SIZE, "%s height is 96" % map_id)
		check_eq(map.heights.size(), map.width * map.height, "%s has integer heights" % map_id)
		check(map.total_oil() > 4000, "%s has rich oil economy (%d)" % [map_id, map.total_oil()])
		check_eq(map.derricks.size(), 2, "%s has two mirrored oil derricks" % map_id)
		check(MapLoader.is_mirrored(map), "%s is exactly point-symmetric" % map_id)
		check(MapLoader.is_fair(map), "%s bases, wells and derricks are all reachable" % map_id)
		var base0 := map.oil_near(map.starts[0], 16)
		var base1 := map.oil_near(map.starts[1], 16)
		check_eq(base0, base1, "%s mirrored starting base oil matches" % map_id)
		check(base0 >= 800, "%s bases each have two safe oil fields (%d)" % [map_id, base0])
		check_eq(map.base_field_centers(0).size(), 2, "%s records 2 base fields per side" % map_id)
		check_eq(
			map.expansion_field_centers(0).size(),
			2,
			"%s records 2 expansion fields per side" % map_id
		)

	var cross := MapData.load_map(MapData.MAP_CROSSROADS, 7)
	var bridge_count := 0
	var water_count := 0
	for i: int in cross.terrain.size():
		if cross.bridges[i] > 0:
			bridge_count += 1
		if cross.terrain[i] == MapData.Terrain.WATER:
			water_count += 1
	check(bridge_count >= 40, "Crossroads has two wide river bridges (%d cells)" % bridge_count)
	check(water_count >= 200, "Crossroads has flank rivers (%d water cells)" % water_count)
	check(
		_crossroads_flank_sealed_without_bridges(cross),
		"Crossroads rivers isolate flank expansions except via the two bridges"
	)

	var ridge := MapData.load_map(MapData.MAP_RIDGE_LINE, 7)
	var high_ridge_cells := 0
	for i: int in ridge.heights.size():
		if ridge.heights[i] >= 2:
			high_ridge_cells += 1
	check(high_ridge_cells >= 100, "Ridge Line has a tall central ridge (%d)" % high_ridge_cells)
	check_eq(
		_count_diagonal_passes(ridge),
		3,
		"Ridge Line central ridge has exactly three mountain passes"
	)


func test_start_menu_map_picker_wires_through_main_start() -> void:
	ModelLibrary.clear_cache()
	UiTheme.clear_cache()
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	var menu: StartMenu = main.get_node("UI/StartMenu")
	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	check_eq(menu.selected_map(), MapData.MAP_RANDOM, "StartMenu map picker defaults to Random")

	menu.select_map(MapData.MAP_CROSSROADS)
	check_eq(menu.selected_map(), MapData.MAP_CROSSROADS, "StartMenu selects Crossroads")
	menu.call("_on_start")
	await tree.process_frame
	check_eq(game.sim.map.map_id, MapData.MAP_CROSSROADS, "StartMenu launches Crossroads match")
	var bridges_node: Node = world.terrain.get_node_or_null("Bridges")
	check(
		bridges_node != null and bridges_node.get_child_count() == 2, "Crossroads renders 2 bridges"
	)

	main.call(
		"start", "usa", 5, 7, false, "auto", "desert", AiDifficulty.NORMAL, MapData.MAP_RIDGE_LINE
	)
	await tree.process_frame
	check_eq(game.sim.map.map_id, MapData.MAP_RIDGE_LINE, "main.start launches Ridge Line match")

	main.queue_free()
	await tree.process_frame
	UiTheme.clear_cache()
	ModelLibrary.clear_cache()


func test_ai_vs_ai_finishes_within_20_min_on_each_handmade_map() -> void:
	for map_id: String in HANDMADE_MAPS:
		for map_seed: int in [1, 2, 3]:
			var sim := Sim.new()
			sim.tuning.ai_aggression = 5
			sim.setup(map_seed, ["usa", "russia"], [true, true], map_id)
			while sim.winner < 0 and sim.tick < MAX_MATCH_TICKS:
				sim.step()
			var mins := Fx.div(sim.tick, 900)
			var secs := Fx.div(sim.tick, 15) % 60
			check(
				sim.winner >= 0,
				(
					"%s seed %d AI-vs-AI must finish within 20:00 (ended at %d:%02d, winner %d)"
					% [map_id, map_seed, mins, secs, sim.winner]
				)
			)


func test_handmade_maps_stay_lockstep_deterministic() -> void:
	var hashes: Dictionary[String, int] = {}
	for map_id: String in HANDMADE_MAPS:
		var a := Sim.new()
		var b := Sim.new()
		a.setup(7, ["usa", "russia"], [true, true], map_id)
		b.setup(7, ["usa", "russia"], [true, true], map_id)
		SimHelpers.run(a, 1800)
		SimHelpers.run(b, 1800)
		check_eq(
			a.state_hash(), b.state_hash(), "%s lockstep hash matches across two runs" % map_id
		)
		hashes[map_id] = a.state_hash()
	check(
		hashes[MapData.MAP_CROSSROADS] != hashes[MapData.MAP_RIDGE_LINE],
		"Crossroads and Ridge Line produce distinct simulation hashes"
	)


func _crossroads_flank_sealed_without_bridges(map: MapData) -> bool:
	var reached := {}
	var frontier: Array[Vector2i] = [map.starts[0]]
	reached[map.starts[0]] = true
	while not frontier.is_empty():
		var c: Vector2i = frontier.pop_back()
		for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var n := c + d
			if map.is_passable(n) and not map.is_bridge(n) and not reached.has(n):
				reached[n] = true
				frontier.append(n)
	return (
		reached.has(map.starts[1])
		and not reached.has(Vector2i(16, 15))
		and not reached.has(Vector2i(79, 80))
	)


func _count_diagonal_passes(map: MapData) -> int:
	var passes := 0
	var in_open := false
	for i: int in map.width:
		var open := map.terrain_at(Vector2i(i, i)) == MapData.Terrain.GROUND
		if open and not in_open:
			passes += 1
			in_open = true
		elif not open:
			in_open = false
	return passes
