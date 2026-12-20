## Renders 6 m LOD0 close-up inspection shots and strategic-vs-close battle pairs.
## Usage: godot --path . -s res://tools/dualscale_shots.gd -- <out_dir> [closeup|pairs|all]
extends SceneTree

const MAIN_SCENE := "res://scenes/main.tscn"
const VIEWPORT_SIZE := Vector2i(1600, 960)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0] if args.size() > 0 else OS.get_user_data_dir().path_join("dualscale")
	var mode := args[1] if args.size() > 1 else "closeup"
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = VIEWPORT_SIZE

	if mode == "closeup" or mode == "all":
		await _render_closeups(out_dir)
	if mode == "pairs" or mode == "all":
		await _render_battle_pairs(out_dir)

	ModelLibrary.clear_cache()
	print("dualscale_shots: done (%s) -> %s" % [mode, out_dir])
	quit()


func _render_closeups(out_dir: String) -> void:
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await _frames(4)
	main.call("start", "usa", 0, 7, true)
	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	var cam: RtsCamera = main.get_node("RtsCamera")
	var sidebar: Control = main.get_node("UI/Sidebar")
	var hud: Control = main.get_node("UI/Hud")
	game.fog_enabled = false
	game.paused = true
	cam.cancel_fly_in()
	sidebar.visible = false
	hud.visible = false
	await _frames(4)

	var sim: Sim = game.sim
	var patch := _find_open_patch(sim.map, 16, 16)
	var abrams := sim.spawn_unit("abrams", 0, patch + Vector2i(3, 4))
	abrams.facing = Vector2i(Fx.ONE, 0)
	var t90 := sim.spawn_unit("t90m", 1, patch + Vector2i(9, 4))
	t90.facing = Vector2i(-Fx.ONE, 0)
	var ifv := sim.spawn_unit("ifv", 0, patch + Vector2i(3, 10))
	ifv.facing = Vector2i(Fx.ONE, 0)
	var wf := sim.spawn_building("war_factory", 0, patch + Vector2i(8, 9))
	var cy := sim.spawn_building("construction_yard", 0, patch + Vector2i(12, 9))
	sim.step()
	await _frames(8)

	cam.set_spectator(true)
	var targets: Array[Dictionary] = [
		{
			"file": "lod0_abrams_6m.png",
			"pos": WorldSpace.to_world(abrams.pos),
			"offset": Vector3(3.8, 2.2, 4.1),
			"look_y": 0.9,
			"id": abrams.id,
		},
		{
			"file": "lod0_t90m_6m.png",
			"pos": WorldSpace.to_world(t90.pos),
			"offset": Vector3(-3.8, 2.2, 4.1),
			"look_y": 0.9,
			"id": t90.id,
		},
		{
			"file": "lod0_ifv_6m.png",
			"pos": WorldSpace.to_world(ifv.pos),
			"offset": Vector3(3.6, 2.2, 4.2),
			"look_y": 0.85,
			"id": ifv.id,
		},
		{
			"file": "lod0_war_factory_8m.png",
			"pos": WorldSpace.to_world(wf.pos),
			"offset": Vector3(5.2, 3.8, 5.8),
			"look_y": 1.3,
			"id": wf.id,
		},
		{
			"file": "lod0_construction_yard_8m.png",
			"pos": WorldSpace.to_world(cy.pos),
			"offset": Vector3(5.2, 3.8, 5.8),
			"look_y": 1.3,
			"id": cy.id,
		},
	]
	var well_pos := _first_well_world(sim.map)
	(
		targets
		. append(
			{
				"file": "lod0_pumpjack_6m.png",
				"pos": well_pos,
				"offset": Vector3(3.8, 2.2, 4.2),
				"look_y": 1.1,
				"id": -1,
			}
		)
	)

	for item: Dictionary in targets:
		var focus: Vector3 = (item["pos"] as Vector3) + Vector3(0.0, float(item["look_y"]), 0.0)
		var cpos: Vector3 = (item["pos"] as Vector3) + (item["offset"] as Vector3)
		cam.spectator.set_pose(cam, cpos, focus)
		TeamVisuals.sync_presentation()
		await _frames(10)
		await RenderingServer.frame_post_draw
		var out_path := out_dir.path_join(str(item["file"]))
		root.get_texture().get_image().save_png(out_path)
		var eid := int(item["id"])
		var lod_info := _lod_summary(world.view_of(eid)) if eid >= 0 else "pumpjack"
		print(
			(
				"  shot %s  dist=%.1fm  t=%.2f  %s"
				% [str(item["file"]), cpos.distance_to(focus), Presentation.blend_t(), lod_info]
			)
		)

	main.queue_free()
	await _frames(4)


func _render_battle_pairs(out_dir: String) -> void:
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await _frames(4)
	main.call("start", "usa", 0, 7, true)
	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	var cam: RtsCamera = main.get_node("RtsCamera")
	var sidebar: Control = main.get_node("UI/Sidebar")
	var hud: Control = main.get_node("UI/Hud")
	game.fog_enabled = false
	cam.cancel_fly_in()
	sidebar.visible = false
	hud.visible = false

	var sim: Sim = game.sim
	var patch := _find_open_patch(sim.map, 20, 16)
	var mid := patch + Vector2i(10, 8)
	var p0_ids: Array[int] = []
	var p1_ids: Array[int] = []
	for i: int in 4:
		var u0 := sim.spawn_unit("abrams" if i < 2 else "ifv", 0, patch + Vector2i(3, 4 + i * 2))
		u0.facing = Vector2i(Fx.ONE, 0)
		p0_ids.append(u0.id)
		var u1 := sim.spawn_unit("t90m" if i < 2 else "ifv", 1, patch + Vector2i(16, 4 + i * 2))
		u1.facing = Vector2i(-Fx.ONE, 0)
		p1_ids.append(u1.id)
	sim.spawn_building("war_factory", 0, patch + Vector2i(1, 1))
	var pp := sim.spawn_building("power_plant", 1, patch + Vector2i(13, 6))
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 0, p0_ids, mid))
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 1, p1_ids, mid))

	var focus_world := WorldSpace.cell_center(mid)
	cam.focus(focus_world)
	cam.set_zoom(40.0, true)
	await _frames(6)

	for step_i: int in 36:
		game.step_once()
		await _frames(1)
	var blast_pt := focus_world + Vector3(1.5, 0.0, -0.8)
	world.effects.blast(blast_pt, true, 0.0)
	world.effects.fire_shot(
		focus_world + Vector3(-5.0, 0.0, 1.0),
		focus_world + Vector3(4.0, 0.0, -0.5),
		0.8,
		EntityDef.Warhead.ARMOR_PIERCING
	)
	await _frames(4)
	game.paused = true

	await _capture_pair(cam, world, focus_world, out_dir, "pair_01", Vector3(5.0, 2.2, 5.5))

	# WHY: Second pair captures prolonged persistence (tracks, craters, debris, burning building).
	game.paused = false
	cam.set_spectator(false)
	pp.hp = Fx.div(pp.hp, 4)
	for extra_i: int in 4:
		var pt := (
			focus_world + Vector3(float(extra_i - 1) * 2.4, 0.0, float(extra_i % 2) * 2.2 - 1.0)
		)
		world.effects.blast(pt, extra_i % 2 == 0, 0.0)
	for step_j: int in 45:
		game.step_once()
		await _frames(1)
	game.paused = true

	var focus_late := focus_world + Vector3(2.2, 0.0, -0.6)
	await _capture_pair(cam, world, focus_late, out_dir, "pair_02", Vector3(-5.2, 2.1, 5.4))

	main.queue_free()
	await _frames(4)


func _capture_pair(
	cam: RtsCamera,
	world: WorldView,
	focus_world: Vector3,
	out_dir: String,
	tag: String,
	spec_offset: Vector3
) -> void:
	cam.set_spectator(false)
	cam.focus(focus_world)
	cam.set_zoom(40.0, true)
	TeamVisuals.sync_presentation()
	await _frames(10)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out_dir.path_join("%s_strategic_40m.png" % tag))
	var p_strat := world.effects.active_particle_count()
	var m := world.effects.marks()
	var w := world.effects.wreckage()
	var marks := m.total_mark_count(w)
	print(
		(
			"  %s strategic 40m: t=%.2f particles=%d marks=%d (tracks=%d debris=%d craters=%d)"
			% [
				tag,
				Presentation.blend_t(),
				p_strat,
				marks,
				m.active_track_count(),
				m.active_debris_count(),
				w.active_crater_count(),
			]
		)
	)

	cam.set_zoom(8.0, true)
	TeamVisuals.sync_presentation()
	await _frames(10)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out_dir.path_join("%s_close_8m.png" % tag))
	var p_close := world.effects.active_particle_count()
	print(
		(
			"  %s close 8m: t=%.2f particles=%d shimmer=%d dof=%s"
			% [
				tag,
				Presentation.blend_t(),
				p_close,
				world.effects.active_shimmer_count(),
				str(cam.camera.attributes != null),
			]
		)
	)

	cam.set_spectator(true)
	cam.spectator.set_pose(cam, focus_world + spec_offset, focus_world + Vector3(0.0, 0.9, 0.0))
	TeamVisuals.sync_presentation()
	await _frames(10)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out_dir.path_join("%s_spectator_6m.png" % tag))


func _lod_summary(view: EntityView) -> String:
	if view == null or view.model == null:
		return "no-view"
	var lod0_meshes := 0
	var lod1_meshes := 0
	var fade_modes := 0
	for n: Node in view.model.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.visibility_range_begin <= 0.1 and mi.visibility_range_end > 0.0:
			lod0_meshes += 1
		elif mi.visibility_range_begin > 0.1:
			lod1_meshes += 1
		if mi.visibility_range_fade_mode != GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED:
			fade_modes += 1
	return "lod0=%d lod1=%d fade=%d" % [lod0_meshes, lod1_meshes, fade_modes]


func _first_well_world(map: MapData) -> Vector3:
	for i: int in map.oil_max.size():
		if map.oil_max[i] > 0:
			return WorldSpace.cell_center(Vector2i(i % map.width, Fx.div(i, map.width)))
	return WorldSpace.cell_center(Vector2i(20, 20))


func _find_open_patch(map: MapData, w: int, h: int) -> Vector2i:
	var mid_x := Fx.div(map.width - w, 2)
	var mid_y := Fx.div(map.height - h, 2)
	for radius: int in range(0, 24, 2):
		for dy: int in range(-radius, radius + 1, 2):
			for dx: int in range(-radius, radius + 1, 2):
				var o := Vector2i(mid_x + dx, mid_y + dy)
				if _is_flat_open(map, o, w, h):
					return o
	return Vector2i(mid_x, mid_y)


func _is_flat_open(map: MapData, o: Vector2i, w: int, h: int) -> bool:
	if o.x < 4 or o.y < 4 or o.x + w >= map.width - 4 or o.y + h >= map.height - 4:
		return false
	for y: int in range(o.y, o.y + h):
		for x: int in range(o.x, o.x + w):
			var c := Vector2i(x, y)
			if map.terrain_at(c) != MapData.Terrain.GROUND or map.is_well(c):
				return false
	return true


func _frames(n: int) -> void:
	for i: int in n:
		await process_frame
