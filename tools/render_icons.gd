## Renders 192x192 transparent 3D portrait icons for every unit, building, and
## support strike from our own 3D models into assets/ui/icons/.
## Usage: godot --path . -s res://tools/render_icons.gd -- [out_dir] [sheet_png]
extends SceneTree

const ICON_SIZE := 192
const DEFAULT_OUT := "res://assets/ui/icons"
const FACTION_VARIANTS: Array[String] = [
	"rifleman",
	"rocket_soldier",
	"aa_soldier",
	"engineer",
	"sniper",
	"point_defense",
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("render_icons.gd requires GPU rendering; run without --headless.")
		quit(1)
		return
	var args := OS.get_cmdline_user_args()
	var out_dir := ProjectSettings.globalize_path(DEFAULT_OUT) if args.size() == 0 else str(args[0])
	var sheet_path := str(args[1]) if args.size() > 1 else ""
	DirAccess.make_dir_recursive_absolute(out_dir)

	root.size = Vector2i(ICON_SIZE, ICON_SIZE)
	var vp := SubViewport.new()
	vp.size = Vector2i(ICON_SIZE, ICON_SIZE)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_4X
	vp.own_world_3d = true
	root.add_child(vp)

	var rig := Node3D.new()
	vp.add_child(rig)
	_setup_studio_lighting(rig)
	var cam := Camera3D.new()
	cam.fov = 30.0
	cam.near = 0.05
	cam.far = 200.0
	rig.add_child(cam)
	cam.make_current()

	var stage := Node3D.new()
	rig.add_child(stage)

	var rendered: Array[Dictionary] = []
	var ids := Rules.all_ids()
	ids.sort()
	for def_id: String in ids:
		var def := Rules.get_def(def_id)
		var base_faction := def.faction if def.faction != "" else "usa"
		var img := await _render_def(vp, stage, cam, def, base_faction)
		var path := out_dir.path_join("%s.png" % def_id)
		img.save_png(path)
		rendered.append({"name": def_id, "img": img})
		if FACTION_VARIANTS.has(def_id):
			var ru_img := await _render_def(vp, stage, cam, def, "russia")
			var ru_path := out_dir.path_join("%s_russia.png" % def_id)
			ru_img.save_png(ru_path)
			rendered.append({"name": def_id + "_ru", "img": ru_img})

	for pid: String in ["tomahawk", "kinzhal", "b2_strike", "iskander"]:
		var simg := await _render_strike(vp, stage, cam, pid)
		var spath := out_dir.path_join("strike_%s.png" % pid)
		simg.save_png(spath)
		rendered.append({"name": "strike_" + pid, "img": simg})

	if sheet_path != "":
		_save_contact_sheet(rendered, sheet_path)

	print("rendered %d icons to %s" % [rendered.size(), out_dir])
	vp.queue_free()
	await process_frame
	ModelLibrary.clear_cache()
	quit()


func _setup_studio_lighting(rig: Node3D) -> void:
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.0, 0.0, 0.0, 0.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.76, 0.80, 0.86)
	env.ambient_light_energy = 0.95
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.08
	env_node.environment = env
	rig.add_child(env_node)

	var key := DirectionalLight3D.new()
	key.light_color = Color(1.0, 0.96, 0.89)
	key.light_energy = 2.15
	key.rotation_degrees = Vector3(-42.0, -34.0, 0.0)
	key.shadow_enabled = false
	rig.add_child(key)

	var rim := DirectionalLight3D.new()
	rim.light_color = Color(0.58, 0.82, 1.0)
	rim.light_energy = 1.35
	rim.rotation_degrees = Vector3(-24.0, 148.0, 0.0)
	rim.shadow_enabled = false
	rig.add_child(rim)

	var fill := DirectionalLight3D.new()
	fill.light_color = Color(0.78, 0.76, 0.72)
	fill.light_energy = 0.65
	fill.rotation_degrees = Vector3(22.0, 52.0, 0.0)
	fill.shadow_enabled = false
	rig.add_child(fill)


func _render_def(
	vp: SubViewport, stage: Node3D, cam: Camera3D, def: EntityDef, faction: String
) -> Image:
	_clear_stage(stage)
	var holder := Node3D.new()
	stage.add_child(holder)
	var model := ModelLibrary.build(def, faction)
	holder.add_child(model)
	if def.category == EntityDef.Category.INFANTRY:
		_isolate_lead_soldier(model, faction)
	_force_lod0(model)
	var player_id := 1 if faction == "russia" else 0
	if def.id == "oil_derrick":
		player_id = -1
	if ResourceLoader.exists("res://scripts/gameplay/team_visuals.gd"):
		var tv := load("res://scripts/gameplay/team_visuals.gd") as GDScript
		if tv != null:
			tv.call("apply_team", model, def, player_id)
	if def.is_air():
		holder.rotation_degrees = Vector3(6.0, 0.0, -12.0)
	await _frames(4)
	var dir := _camera_dir_for(def)
	var fill_ratio := 0.94
	if def.category == EntityDef.Category.INFANTRY:
		fill_ratio = 0.92
	elif def.is_building():
		fill_ratio = 0.90
	_frame_camera(cam, holder, dir, fill_ratio, def.category == EntityDef.Category.INFANTRY)
	await _frames(3)
	await RenderingServer.frame_post_draw
	return vp.get_texture().get_image()


func _render_strike(vp: SubViewport, stage: Node3D, cam: Camera3D, power_id: String) -> Image:
	if power_id == "b2_strike":
		return await _render_def(vp, stage, cam, Rules.get_def("b2"), "usa")
	if power_id == "iskander":
		return await _render_def(vp, stage, cam, Rules.get_def("strategic_ru"), "russia")
	_clear_stage(stage)
	var holder := Node3D.new()
	stage.add_child(holder)
	var is_us := power_id == "tomahawk"
	var body_col := Color(0.34, 0.40, 0.48) if is_us else Color(0.28, 0.30, 0.34)
	var accent_col := Color(0.24, 0.62, 1.0) if is_us else Color(0.96, 0.30, 0.22)
	var manifest := ModelLibrary.manifest()
	var entry: Dictionary = manifest.get("missile", {})
	var path := str(entry.get("path", ""))
	if path != "" and ResourceLoader.exists(path):
		var m: Node3D = (load(path) as PackedScene).instantiate()
		m.rotation_degrees = Vector3(-34.0, 38.0, -26.0)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = body_col
		mat.metallic = 0.25
		mat.roughness = 0.58
		for n: Node in m.find_children("*", "MeshInstance3D", true, false):
			(n as MeshInstance3D).material_override = mat
		holder.add_child(m)
	else:
		var cyl := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.08
		cm.bottom_radius = 0.22
		cm.height = 2.6
		cyl.mesh = cm
		cyl.rotation_degrees = Vector3(58.0, 0.0, -35.0)
		cyl.material_override = ModelLibrary.flat(body_col)
		holder.add_child(cyl)
	var ring := MeshInstance3D.new()
	var rm := TorusMesh.new()
	rm.inner_radius = 0.48
	rm.outer_radius = 0.60
	ring.mesh = rm
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = accent_col
	rmat.emission_enabled = true
	rmat.emission = accent_col
	rmat.emission_energy_multiplier = 1.6
	ring.material_override = rmat
	ring.rotation_degrees = Vector3(62.0, 0.0, 0.0)
	holder.add_child(ring)
	_force_lod0(holder)
	await _frames(3)
	_frame_camera(cam, holder, Vector3(0.70, 0.35, 0.72).normalized(), 0.86, false)
	await _frames(3)
	await RenderingServer.frame_post_draw
	return vp.get_texture().get_image()


func _camera_dir_for(def: EntityDef) -> Vector3:
	if def.category == EntityDef.Category.INFANTRY:
		return Vector3(0.36, 0.16, -0.92).normalized()
	if def.is_building():
		return Vector3(0.74, 0.60, -0.74).normalized()
	if def.is_air():
		return Vector3(0.68, 0.48, -0.72).normalized()
	return Vector3(0.78, 0.40, -0.68).normalized()


func _isolate_lead_soldier(model: Node3D, faction: String) -> void:
	var kept := false
	var fac_tag := "ru" if faction == "russia" else "us"
	for child: Node in model.get_children():
		if not kept and child.name.begins_with("Soldier_"):
			kept = true
			var soldier := child as Node3D
			soldier.position = Vector3.ZERO
			InfantryMaterials.apply_to_soldier(soldier, fac_tag, 7)
			_pose_soldier(soldier)
		else:
			child.queue_free()


func _pose_soldier(soldier: Node) -> void:
	for n: Node in soldier.find_children("*", "AnimationPlayer", true, false):
		var ap := n as AnimationPlayer
		if ap == null:
			continue
		var names := ap.get_animation_list()
		var chosen := _pick_anim(names, ["idle_gun_pointing", "idle_gun", "idle_neutral", "idle"])
		if chosen != "":
			ap.play(chosen)
			ap.seek(0.15, true)
			ap.speed_scale = 0.0
			return


func _pick_anim(names: PackedStringArray, candidates: Array[String]) -> String:
	for want: String in candidates:
		for n: String in names:
			var tail := n.get_slice("|", n.get_slice_count("|") - 1).to_lower()
			if tail == want:
				return n
	for want: String in candidates:
		for n: String in names:
			if n.to_lower().contains(want):
				return n
	return ""


func _force_lod0(root_node: Node3D) -> void:
	for child: Node in root_node.find_children("*", "Node3D", true, false):
		if child.name == "LOD1" or child.name == "MuzzleFlash":
			(child as Node3D).visible = false
	for child: Node in root_node.find_children("*", "GeometryInstance3D", true, false):
		var gi := child as GeometryInstance3D
		if gi != null:
			gi.visibility_range_begin = 0.0
			gi.visibility_range_end = 0.0


func _frame_camera(
	cam: Camera3D, holder: Node3D, dir: Vector3, fill_ratio: float, focus_upper: bool
) -> void:
	var aabb := _visual_aabb(holder)
	if aabb.size.length() < 0.001:
		aabb = AABB(Vector3(-0.5, 0.0, -0.5), Vector3(1.0, 1.0, 1.0))
	var center := aabb.get_center()
	if focus_upper:
		center.y = aabb.position.y + aabb.size.y * 0.54
	var half_fov := deg_to_rad(cam.fov * 0.5)
	var tan_half := tan(half_fov) * fill_ratio
	var right := Vector3.UP.cross(dir).normalized()
	if right.length() < 0.01:
		right = Vector3.RIGHT
	var cam_up := dir.cross(right).normalized()
	var dist := 0.25
	for i: int in 8:
		var pt := aabb.get_endpoint(i) - center
		var px := absf(pt.dot(right))
		var py := absf(pt.dot(cam_up))
		var depth := pt.dot(dir)
		var needed := maxf(px, py) / tan_half + depth
		dist = maxf(dist, needed)
	cam.position = center + dir * dist
	cam.look_at(center, Vector3.UP)


func _visual_aabb(root_node: Node3D) -> AABB:
	var result := AABB()
	var first := true
	for child: Node in root_node.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or not mi.is_visible_in_tree() or mi.mesh == null:
			continue
		var local_box := mi.mesh.get_aabb()
		if local_box.size.length() < 0.0001:
			continue
		var xf := mi.global_transform
		for i: int in 8:
			var wp := xf * local_box.get_endpoint(i)
			if first:
				result = AABB(wp, Vector3.ZERO)
				first = false
			else:
				result = result.expand(wp)
	return result


func _clear_stage(stage: Node3D) -> void:
	for child: Node in stage.get_children():
		child.queue_free()


func _save_contact_sheet(items: Array[Dictionary], path: String) -> void:
	var cols := 8
	var rows := ceili(float(items.size()) / float(cols))
	var cell := 144
	var pad := 6
	var w := cols * (cell + pad) + pad
	var h := rows * (cell + pad) + pad
	var sheet := Image.create(w, h, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0.08, 0.10, 0.12, 1.0))
	for i: int in items.size():
		var col := i % cols
		var row := Fx.div(i, cols)
		var ox := pad + col * (cell + pad)
		var oy := pad + row * (cell + pad)
		sheet.fill_rect(Rect2i(ox, oy, cell, cell), Color(0.14, 0.17, 0.21, 1.0))
		var src: Image = (items[i]["img"] as Image).duplicate()
		src.resize(cell, cell, Image.INTERPOLATE_LANCZOS)
		sheet.blend_rect(src, Rect2i(0, 0, cell, cell), Vector2i(ox, oy))
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	sheet.save_png(path)
	print("saved contact sheet " + path)


func _frames(n: int) -> void:
	for i: int in n:
		await process_frame
