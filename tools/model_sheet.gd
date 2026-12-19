## Renders every model in assets/models/manifest.json on a labelled grid, each
## scaled to fit one tile and turned to face the camera, to check looks and facing.
## Usage: godot --path . -s res://tools/model_sheet.gd -- <out_png> [columns]
extends SceneTree

const TILE := 6.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else OS.get_user_data_dir().path_join("models.png")
	var columns := int(args[1]) if args.size() > 1 else 8
	var roles: Array[String] = []
	var manifest := ModelLibrary.manifest()
	for key: String in manifest:
		var entry: Variant = manifest[key]
		if entry is Dictionary and (entry as Dictionary).has("size_m"):
			roles.append(key)
	roles.sort()
	var rows := ceili(roles.size() / float(columns))
	root.size = Vector2i(columns * 300, rows * 300)
	var scene := Node3D.new()
	root.add_child(scene)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	scene.add_child(env)
	scene.add_child(sun)
	WorldLook.apply(env.environment, sun)
	env.environment.fog_enabled = false
	for i in roles.size():
		var at := Vector3((i % columns) * TILE, 0, floorf(i / float(columns)) * TILE)
		_add_tile(scene, roles[i], manifest[roles[i]], at)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = rows * TILE
	cam.position = Vector3((columns - 1) * TILE / 2.0, 40, (rows - 1) * TILE / 2.0 + 22)
	cam.rotation_degrees = Vector3(-60, 0, 0)
	cam.position.z = (rows - 1) * TILE / 2.0 + 40 * tan(deg_to_rad(30))
	scene.add_child(cam)
	cam.make_current()
	for i in 30:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out)
	print("saved %s (%d models)" % [out, roles.size()])
	quit()


func _add_tile(scene: Node3D, role: String, entry: Dictionary, at: Vector3) -> void:
	var pad := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(TILE - 0.3, TILE - 0.3)
	pad.mesh = plane
	pad.material_override = ModelLibrary.flat(Color(0.78, 0.68, 0.52))
	pad.position = at
	scene.add_child(pad)
	var path := str(entry.get("path", ""))
	if ResourceLoader.exists(path):
		var model: Node3D = (load(path) as PackedScene).instantiate()
		var size: Array = entry["size_m"]
		var biggest := maxf(maxf(float(size[0]), float(size[1])), float(size[2]))
		model.scale = Vector3.ONE * ((TILE * 0.7) / maxf(biggest, 0.01))
		if str(entry.get("forward", "")) == "+z":
			model.rotation.y = PI
		model.position = at
		scene.add_child(model)
	var label := Label3D.new()
	label.text = role
	label.font_size = 96
	label.pixel_size = 0.01
	label.outline_size = 16
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = at + Vector3(0, 0.2, TILE * 0.42)
	scene.add_child(label)
