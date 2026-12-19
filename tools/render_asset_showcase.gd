## Renders 4 inspection views of scenes/asset_showcase.tscn into a directory.
## Usage: godot --path . -s res://tools/render_asset_showcase.gd -- <out_dir>
extends SceneTree

const SHOTS: Array[Dictionary] = [
	{
		"file": "01_overview_rts.png",
		"pos": Vector3(2.0, 23.0, 31.0),
		"target": Vector3(0.0, 1.0, 0.0),
		"fov": 46.0,
	},
	{
		"file": "02_vehicles_closeup.png",
		"pos": Vector3(-3.0, 6.5, 16.5),
		"target": Vector3(0.5, 1.8, 4.0),
		"fov": 44.0,
	},
	{
		"file": "03_infantry_closeup.png",
		"pos": Vector3(-0.1, 1.9, 17.6),
		"target": Vector3(0.2, 1.0, 11.5),
		"fov": 42.0,
	},
	{
		"file": "04_buildings_foliage.png",
		"pos": Vector3(-18.0, 9.5, 4.0),
		"target": Vector3(0.0, 1.5, -10.0),
		"fov": 48.0,
	},
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0] if args.size() > 0 else OS.get_user_data_dir().path_join("asset_shots")
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	var packed := load("res://scenes/asset_showcase.tscn") as PackedScene
	var scene := packed.instantiate() as Node3D
	root.add_child(scene)
	var cam := scene.get_node("ShowcaseCamera") as Camera3D
	for i in 12:
		await process_frame
	for shot: Dictionary in SHOTS:
		cam.fov = float(shot["fov"])
		cam.look_at_from_position(shot["pos"] as Vector3, shot["target"] as Vector3)
		cam.make_current()
		for i in 6:
			await process_frame
		await RenderingServer.frame_post_draw
		var out_path := out_dir.path_join(str(shot["file"]))
		root.get_texture().get_image().save_png(out_path)
		print("saved " + out_path)
	ModelLibrary.clear_cache()
	quit(0)
