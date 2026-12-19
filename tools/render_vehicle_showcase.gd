## Renders side-by-side OLD vs UPGRADED and LOD0 vs LOD1 vehicle comparison shots.
## Usage: godot --path . -s res://tools/render_vehicle_showcase.gd -- <out_dir>
extends SceneTree

const VEHICLES_DIR := "res://assets/models/vehicles/"
const SHOTS: Array[Dictionary] = [
	{
		"name": "01_hero_tanks_old_vs_hq.png",
		"pairs":
		[
			["tank_heavy", "modern_main_battle_tank.glb"],
			["tank_light", "light_recon_tank.glb"],
		],
		"mode": "old_vs_hq",
		"cam": Vector3(-0.6, 7.2, 18.8),
		"look": Vector3(-0.4, 1.2, 0.4),
	},
	{
		"name": "02_ifv_aa_howitzer_old_vs_hq.png",
		"pairs":
		[
			["ifv", "ifv.glb"],
			["aa_vehicle", "anti_aircraft_tank.glb"],
			["howitzer_sp", "howitzer_sp.glb"],
		],
		"mode": "old_vs_hq",
		"cam": Vector3(0.0, 7.6, 20.0),
		"look": Vector3(0.0, 1.4, 0.0),
	},
	{
		"name": "03_trucks_recon_old_vs_hq.png",
		"pairs":
		[
			["fuel_tanker", "military_fuel_tanker_6x6.glb"],
			["mcv", "communications_shelter_truck.glb"],
			["recon", "armored_scout_car.glb"],
			["rocket_artillery", "rocket_artillery.glb"],
		],
		"mode": "old_vs_hq",
		"cam": Vector3(0.0, 8.6, 24.5),
		"look": Vector3(0.0, 1.5, 0.0),
	},
	{
		"name": "04_lod0_vs_lod1_closeup.png",
		"pairs":
		[
			["tank_heavy", "tank_heavy_lod1.glb"],
			["ifv", "ifv_lod1.glb"],
			["fuel_tanker", "fuel_tanker_lod1.glb"],
		],
		"mode": "lod0_vs_lod1",
		"cam": Vector3(0.0, 7.2, 19.5),
		"look": Vector3(0.0, 1.4, 0.0),
	},
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0] if args.size() > 0 else OS.get_user_data_dir().path_join("vehicle_shots")
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 960)

	for shot: Dictionary in SHOTS:
		await _render_shot(out_dir, shot)

	await _render_full_showcase(out_dir)
	VehicleMaterials.clear_cache()
	ModelLibrary.clear_cache()
	print("saved vehicle showcase shots to %s" % out_dir)
	quit()


func _render_shot(out_dir: String, shot: Dictionary) -> void:
	var scene := Node3D.new()
	root.add_child(scene)
	_setup_env_and_ground(scene)

	var pairs: Array = shot["pairs"]
	var mode := str(shot["mode"])
	var count := pairs.size()
	var spacing := 7.2
	var start_x := -float(count - 1) * spacing * 0.5

	for i: int in count:
		var pair: Array = pairs[i]
		var role := str(pair[0])
		var alt_file := str(pair[1])
		var x := start_x + float(i) * spacing

		if mode == "old_vs_hq":
			var back_pos := Vector3(x, 0.0, -4.4)
			var front_pos := Vector3(x, 0.0, 3.6)
			_spawn(scene, VEHICLES_DIR + alt_file, back_pos, -0.58)
			var hq := _spawn(scene, VEHICLES_DIR + role + "_hq.glb", front_pos, -0.58)
			if hq != null:
				VehicleMaterials.apply_to(hq, role)
			_label(scene, role + " OLD", back_pos + Vector3(0.0, 4.4, 0.0))
			_label(scene, role + " UPGRADED", front_pos + Vector3(0.0, 0.25, 4.4))
		else:
			var left_pos := Vector3(x, 0.0, -4.2)
			var right_pos := Vector3(x, 0.0, 3.6)
			var lod0 := _spawn(scene, VEHICLES_DIR + role + "_hq.glb", left_pos, -0.58)
			var lod1 := _spawn(scene, VEHICLES_DIR + alt_file, right_pos, -0.58)
			if lod0 != null:
				VehicleMaterials.apply_to(lod0, role)
			if lod1 != null:
				VehicleMaterials.apply_to(lod1, role)
			_label(scene, role + " LOD0", left_pos + Vector3(0.0, 4.4, 0.0))
			_label(scene, role + " LOD1 (~36% tris)", right_pos + Vector3(0.0, 0.25, 4.4))

	var cam := Camera3D.new()
	cam.fov = 36.0
	cam.position = shot["cam"] as Vector3
	scene.add_child(cam)
	cam.look_at(shot["look"] as Vector3, Vector3.UP)
	cam.make_current()

	for _f: int in 14:
		await process_frame
	await RenderingServer.frame_post_draw
	var out_path := out_dir.path_join(str(shot["name"]))
	root.get_texture().get_image().save_png(out_path)
	print("  wrote %s" % out_path)
	scene.queue_free()
	for _f: int in 3:
		await process_frame


func _render_full_showcase(out_dir: String) -> void:
	var packed := load("res://scenes/vehicle_showcase.tscn") as PackedScene
	var scene := packed.instantiate() as VehicleShowcase
	root.add_child(scene)
	for _f: int in 4:
		await process_frame
	scene.camera.fov = 42.0
	scene.camera.position = Vector3(34.0, 34.0, 50.0)
	scene.camera.look_at(Vector3(34.0, 0.5, 13.0), Vector3.UP)
	for _f: int in 14:
		await process_frame
	await RenderingServer.frame_post_draw
	var out_path := out_dir.path_join("05_all_vehicles_showcase.png")
	root.get_texture().get_image().save_png(out_path)
	print("  wrote %s" % out_path)
	scene.queue_free()
	for _f: int in 3:
		await process_frame


func _setup_env_and_ground(scene: Node3D) -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	scene.add_child(env)
	scene.add_child(sun)
	WorldLook.apply(env.environment, sun)
	env.environment.fog_enabled = false

	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(120.0, 120.0)
	ground.mesh = plane
	var mat := StandardMaterial3D.new()
	var sand_alb := ModelLibrary.texture_path("sand", "albedo")
	var sand_norm := ModelLibrary.texture_path("sand", "normal")
	var sand_rgh := ModelLibrary.texture_path("sand", "roughness")
	if sand_alb != "" and ResourceLoader.exists(sand_alb):
		mat.albedo_texture = load(sand_alb) as Texture2D
		mat.albedo_color = Color(0.95, 0.89, 0.80)
		mat.uv1_scale = Vector3(20.0, 20.0, 1.0)
	else:
		mat.albedo_color = Color(0.76, 0.67, 0.53)
	if sand_norm != "" and ResourceLoader.exists(sand_norm):
		mat.normal_enabled = true
		mat.normal_texture = load(sand_norm) as Texture2D
		mat.normal_scale = 0.65
	if sand_rgh != "" and ResourceLoader.exists(sand_rgh):
		mat.roughness_texture = load(sand_rgh) as Texture2D
	mat.roughness = 0.92
	ground.material_override = mat
	scene.add_child(ground)


func _spawn(scene: Node3D, path: String, at: Vector3, yaw: float) -> Node3D:
	if not ResourceLoader.exists(path):
		return null
	var packed := load(path) as PackedScene
	if packed == null:
		return null
	var node := packed.instantiate() as Node3D
	if node == null:
		return null
	node.position = at
	node.rotation.y = yaw
	scene.add_child(node)
	return node


func _label(scene: Node3D, text: String, at: Vector3) -> void:
	var lbl := Label3D.new()
	lbl.text = text
	lbl.font_size = 64
	lbl.pixel_size = 0.008
	lbl.outline_size = 12
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.position = at
	scene.add_child(lbl)
