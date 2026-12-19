## Integration: the real main scene starts a skirmish and survives play.
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"


func test_main_scene_starts_a_match_and_shows_entities() -> void:
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.start("bastion", 5, 3, false)
	await physics_frames(30)
	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	check(game.is_running(), "match running")
	check(main.get_viewport().get_camera_3d() != null, "an active camera exists")
	for e: Entity in game.sim.entities.values():
		check(world.view_of(e.id) != null, "%s has a view" % e.def.id)
	check(world.get_node("Terrain").get_child_count() > 2, "terrain built")
	main.queue_free()
	await tree.process_frame
	ModelLibrary.clear_cache()


func test_spectating_ai_vs_ai_runs_with_effects() -> void:
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.start("accord", 9, 4, true)
	var game: Game = main.get_node("Game")
	for i in 900:
		game.step_once()
		if i % 60 == 0:
			await tree.process_frame
	check(game.sim.buildings_of(0).size() >= 3, "AI 0 built a base")
	check(game.sim.buildings_of(1).size() >= 3, "AI 1 built a base")
	main.queue_free()
	await tree.process_frame
	ModelLibrary.clear_cache()
