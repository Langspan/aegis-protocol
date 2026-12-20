## Terrain3D (addons/terrain_3d, MIT) loads on this Godot and builds a sculptable terrain
## without errors when it is given a camera before it enters the tree.
extends TestCase


func test_terrain3d_addon_loads_and_builds_a_region_headless() -> void:
	check(ClassDB.class_exists("Terrain3D"), "Terrain3D GDExtension is loaded")
	if not ClassDB.class_exists("Terrain3D"):
		return
	var holder := Node3D.new()
	var camera := Camera3D.new()
	holder.add_child(camera)
	var terrain: Node3D = ClassDB.instantiate("Terrain3D")
	terrain.call("set_camera", camera)
	terrain.set("free_editor_textures", false)
	holder.add_child(terrain)
	tree.root.add_child(holder)
	await tree.process_frame
	var data: Object = terrain.get("data")
	check(data != null, "Terrain3D creates its data object")
	data.call("add_region_blankp", Vector3(8.0, 0.0, 8.0))
	data.call("set_height", Vector3(8.0, 0.0, 8.0), 3.0)
	data.call("update_maps")
	var height: float = data.call("get_height", Vector3(8.0, 0.0, 8.0))
	check(absf(height - 3.0) < 0.05, "a sculpted height reads back (%s)" % height)
	holder.queue_free()
	await tree.process_frame
