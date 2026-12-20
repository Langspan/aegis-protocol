## Verifies real-place hand-made maps (Oil Terminal, Airbase) and the modular road bridge:
## JSON loading, symmetry, reachability, landmark/pathing contract, bridge LOD0/LOD1 budgets,
## StartMenu picker wiring, AI-vs-AI completion across 3 seeds, and lockstep determinism.
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"
const REAL_MAPS: Array[String] = [MapData.MAP_OIL_TERMINAL, MapData.MAP_AIRBASE]
const MAX_MATCH_TICKS := 20 * 60 * Rules.TICKS_PER_SECOND
const MAX_BRIDGE_LOD0_TRIS := 8000


func test_real_place_maps_load_symmetry_reachability_and_landmarks() -> void:
	for map_id: String in REAL_MAPS:
		var map := MapData.load_map(map_id, 7)
		check_eq(map.map_id, map_id, "%s loaded with matching id" % map_id)
		check_eq(map.width, MapData.SIZE, "%s width is 96" % map_id)
		check_eq(map.height, MapData.SIZE, "%s height is 96" % map_id)
		check_eq(map.derricks.size(), 2, "%s has two mirrored oil derricks" % map_id)
		check(MapLoader.is_mirrored(map), "%s is exactly point-symmetric" % map_id)
		check(MapLoader.is_fair(map), "%s bases, wells and derricks are all reachable" % map_id)
		check_eq(
			map.oil_near(map.starts[0], 16),
			map.oil_near(map.starts[1], 16),
			"%s mirrored base oil matches" % map_id
		)
		check(
			map.landmarks.size() >= 20,
			"%s has themed landmarks (%d)" % [map_id, map.landmarks.size()]
		)
		_check_props_never_block_without_terrain(map)

	var term := MapData.load_map(MapData.MAP_OIL_TERMINAL, 7)
	var term_water := _count_terrain(term, MapData.Terrain.WATER)
	check(term_water >= 400, "Oil Terminal has coastal harbor bays (%d water cells)" % term_water)
	check(_has_landmark(term, "oil_tank_large"), "Oil Terminal has bulk storage tanks")
	check(_has_landmark(term, "oil_pipeline"), "Oil Terminal has pipelines")
	check(_has_landmark(term, "terminal_pier"), "Oil Terminal has coastal piers")
	check(
		term.oil_near(term.center_field_cell(), 14) >= 1800,
		(
			"Oil Terminal has large rich central oil fields (%d)"
			% term.oil_near(term.center_field_cell(), 14)
		)
	)
	check(
		_oil_terminal_has_two_land_approaches(term),
		"Oil Terminal has two independent land approaches from P0 base to center"
	)

	var air := MapData.load_map(MapData.MAP_AIRBASE, 7)
	var asphalt_cells := _count_surface(air, MapData.Surface.ASPHALT)
	check(asphalt_cells >= 400, "Airbase has long open asphalt runway (%d cells)" % asphalt_cells)
	check(_runway_is_open_kill_zone(air), "Airbase central runway is open passable kill zone")
	check(_has_landmark(air, "airbase_shelter"), "Airbase has hardened aircraft shelters")
	check(_has_landmark(air, "airbase_tower"), "Airbase has ATC control towers")
	check(_has_landmark(air, "fence"), "Airbase has perimeter fence")
	var air_center_oil := air.oil_near(air.center_field_cell(), 16)
	var air_base_oil := air.oil_near(air.starts[0], 16)
	check(
		air_center_oil > air_base_oil and air_center_oil >= 2000,
		(
			"Airbase richest oil sits under the airfield (%d vs base %d)"
			% [air_center_oil, air_base_oil]
		)
	)


func test_modular_bridge_has_lod0_under_8k_lod1_piers_ramps_and_deck_height() -> void:
	ModelLibrary.clear_cache()
	UiTheme.clear_cache()
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	var menu: StartMenu = main.get_node("UI/StartMenu")
	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")

	menu.select_map(MapData.MAP_OIL_TERMINAL)
	check_eq(menu.selected_map(), MapData.MAP_OIL_TERMINAL, "StartMenu selects Oil Terminal")
	menu.call("_on_start")
	await tree.process_frame
	check_eq(game.sim.map.map_id, MapData.MAP_OIL_TERMINAL, "StartMenu launches Oil Terminal")
	var lm_root := world.terrain.get_node_or_null("Landmarks/Landmarks")
	check(
		lm_root != null and lm_root.get_child_count() >= 20, "Oil Terminal renders landmark props"
	)

	menu.select_map(MapData.MAP_AIRBASE)
	check_eq(menu.selected_map(), MapData.MAP_AIRBASE, "StartMenu selects Airbase")
	menu.call("_on_start")
	await tree.process_frame
	check_eq(game.sim.map.map_id, MapData.MAP_AIRBASE, "StartMenu launches Airbase")
	var air_lm := world.terrain.get_node_or_null("Landmarks/Landmarks")
	check(air_lm != null and air_lm.get_child_count() >= 30, "Airbase renders airfield props")

	main.call(
		"start", "usa", 5, 7, false, "auto", "desert", AiDifficulty.NORMAL, MapData.MAP_CROSSROADS
	)
	await tree.process_frame
	var bridges := world.terrain.get_node_or_null("Bridges") as BridgeView
	check(
		bridges != null and bridges.get_child_count() == 2, "Crossroads renders 2 modular bridges"
	)
	var b0 := bridges.get_child(0) as Node3D
	check(b0.get_node_or_null("Deck_0") != null, "Bridge has modular Deck_0")
	check(b0.get_node_or_null("Pier_0") != null, "Bridge has river Pier_0")
	check(b0.get_node_or_null("Abutment_North") != null, "Bridge has North abutment ramp")
	check(b0.get_node_or_null("Abutment_South") != null, "Bridge has South abutment ramp")

	var lod0_tris := _count_named_tris(b0, "LOD0")
	var lod1_tris := _count_named_tris(b0, "LOD1")
	check(
		lod0_tris > 1500 and lod0_tris <= MAX_BRIDGE_LOD0_TRIS,
		"Modular bridge LOD0 within budget <=8k (%d tris)" % lod0_tris
	)
	check(
		lod1_tris > 300 and lod1_tris < lod0_tris,
		"Modular bridge ships lighter LOD1 (%d vs LOD0 %d)" % [lod1_tris, lod0_tris]
	)
	check(
		BridgeView.is_over_water_cell(game.sim.map, Vector2i(28, 28)),
		"Inner Crossroads bridge cell spans over water"
	)
	check(
		not BridgeView.is_over_water_cell(game.sim.map, Vector2i(28, 26)),
		"Bank abutment row stays on land"
	)
	var mid_y := BridgeView.deck_y_at(game.sim.map, WorldSpace.cell_center(Vector2i(28, 28)))
	var ramp_y := BridgeView.deck_y_at(game.sim.map, WorldSpace.cell_center(Vector2i(28, 26)))
	var off_y := BridgeView.deck_y_at(game.sim.map, WorldSpace.cell_center(Vector2i(12, 83)))
	check(absf(mid_y - BridgeView.DECK_TOP_Y) < 0.02, "Deck center elevates to DECK_TOP_Y")
	check(
		ramp_y > 0.1 and ramp_y < BridgeView.DECK_TOP_Y, "Abutment slopes smoothly (%.2f)" % ramp_y
	)
	check_eq(off_y, 0.0, "Off-bridge ground elevation stays 0.0")

	main.queue_free()
	await tree.process_frame
	UiTheme.clear_cache()
	ModelLibrary.clear_cache()


func test_ai_vs_ai_finishes_within_20_min_on_real_place_maps() -> void:
	for map_id: String in REAL_MAPS:
		for map_seed: int in [1, 2, 3]:
			var sim := Sim.new()
			sim.tuning.ai_aggression = 9
			sim.tuning.ai_difficulty = AiDifficulty.HARD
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


func test_real_place_maps_stay_lockstep_deterministic() -> void:
	var hashes: Dictionary[String, int] = {}
	for map_id: String in REAL_MAPS:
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
		hashes[MapData.MAP_OIL_TERMINAL] != hashes[MapData.MAP_AIRBASE],
		"Oil Terminal and Airbase produce distinct simulation hashes"
	)


func _check_props_never_block_without_terrain(map: MapData) -> void:
	for y: int in map.height:
		for x: int in map.width:
			var c := Vector2i(x, y)
			var expected := map.terrain_at(c) == MapData.Terrain.GROUND and not map.is_well(c)
			check_eq(
				map.is_passable(c),
				expected,
				"%s passability at %s driven strictly by terrain/wells" % [map.map_id, c]
			)


func _count_terrain(map: MapData, t: MapData.Terrain) -> int:
	var n := 0
	for i: int in map.terrain.size():
		if map.terrain[i] as MapData.Terrain == t:
			n += 1
	return n


func _count_surface(map: MapData, s: MapData.Surface) -> int:
	var n := 0
	for i: int in map.surfaces.size():
		if map.surfaces[i] as MapData.Surface == s:
			n += 1
	return n


func _has_landmark(map: MapData, kind: String) -> bool:
	for lm: Dictionary in map.landmarks:
		if str(lm.get("kind", "")) == kind:
			return true
	return false


func _oil_terminal_has_two_land_approaches(map: MapData) -> bool:
	var goal := Vector2i(47, 47)
	var west_ok := _bfs_avoiding_x_band(map, map.starts[0], goal, 32, 65, 65, 94)
	var south_ok := _bfs_avoiding_x_band(map, map.starts[0], goal, 1, 25, 32, 62)
	return west_ok and south_ok


func _bfs_avoiding_x_band(
	map: MapData, start: Vector2i, goal: Vector2i, x0: int, x1: int, y0: int, y1: int
) -> bool:
	var visited := {start: true}
	var queue: Array[Vector2i] = [start]
	var head := 0
	while head < queue.size():
		var c: Vector2i = queue[head]
		head += 1
		if c == goal:
			return true
		for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var n := c + d
			if not map.is_passable(n) or visited.has(n):
				continue
			if n.x >= x0 and n.x <= x1 and n.y >= y0 and n.y <= y1:
				continue
			visited[n] = true
			queue.append(n)
	return false


func _runway_is_open_kill_zone(map: MapData) -> bool:
	for y: int in range(44, 52):
		for x: int in range(18, 78):
			if not map.is_passable(Vector2i(x, y)):
				return false
	return true


func _count_named_tris(root: Node, branch_name: String) -> int:
	var total := 0
	for child: Node in root.find_children(branch_name, "Node3D", true, false):
		for mi_n: Node in child.find_children("*", "MeshInstance3D", true, false):
			var mi := mi_n as MeshInstance3D
			if mi == null or mi.mesh == null:
				continue
			for s: int in mi.mesh.get_surface_count():
				var arrays := mi.mesh.surface_get_arrays(s)
				var indices: Variant = arrays[Mesh.ARRAY_INDEX]
				if indices is PackedInt32Array and (indices as PackedInt32Array).size() > 0:
					total += Fx.div((indices as PackedInt32Array).size(), 3)
				else:
					var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
					total += Fx.div(verts.size(), 3)
	return total
