## Renders screenshots of all 3 campaign prototypes (overview + theater action shots).
## Usage: godot --path . -s res://prototypes/campaign/shots.gd -- <out_dir>
extends SceneTree


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0] if args.size() > 0 else OS.get_user_data_dir()
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	await _shoot_rail(out_dir)
	await _shoot_supply_range(out_dir)
	await _shoot_fronts(out_dir)
	quit()


func _shoot_rail(out_dir: String) -> void:
	var scene: Control = (
		(load("res://prototypes/campaign/rail_network.tscn") as PackedScene).instantiate()
	)
	root.add_child(scene)
	await _frames(4)
	scene.call("select_army", 1)
	await _frames(4)
	await _shot(out_dir.path_join("variant_a_world.png"))

	scene.call("command_move", "rzeszow")
	scene.call("end_turn")
	scene.call("select_army", 2)
	(scene.get("map_view") as CampaignMapView).focus_theater("europe")
	await _frames(4)
	await _shot(out_dir.path_join("variant_a_europe.png"))
	scene.queue_free()
	await _frames(2)


func _shoot_supply_range(out_dir: String) -> void:
	var scene: Control = (
		(load("res://prototypes/campaign/supply_range.tscn") as PackedScene).instantiate()
	)
	root.add_child(scene)
	await _frames(4)
	scene.call("select_army", 2)
	await _frames(4)
	await _shot(out_dir.path_join("variant_b_world.png"))

	scene.call("build_depot", "usa", "baghdad")
	scene.call("end_turn")
	(scene.get("map_view") as CampaignMapView).focus_theater("mideast")
	await _frames(4)
	await _shot(out_dir.path_join("variant_b_mideast.png"))
	scene.queue_free()
	await _frames(2)


func _shoot_fronts(out_dir: String) -> void:
	var scene: Control = (
		(load("res://prototypes/campaign/fronts.tscn") as PackedScene).instantiate()
	)
	root.add_child(scene)
	await _frames(4)
	scene.set("selected_front_idx", 0)
	scene.call("_refresh_ui")
	await _frames(4)
	await _shot(out_dir.path_join("variant_c_world.png"))

	scene.call("push_front", 0, 0)
	scene.call("end_turn")
	(scene.get("map_view") as CampaignMapView).focus_theater("europe")
	await _frames(4)
	await _shot(out_dir.path_join("variant_c_europe.png"))
	scene.queue_free()
	await _frames(2)


func _frames(n: int) -> void:
	for i: int in n:
		await process_frame


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("saved " + path)
