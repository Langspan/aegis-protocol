## Repeatable 1920x1080 default-camera readability capture tool.
## Usage: godot --path . -s res://tools/readability_shots.gd -- <out_dir> [prefix]
extends SceneTree

const MAIN_SCENE := "res://scenes/main.tscn"
const VIEWPORT_SIZE := Vector2i(1920, 1080)
const GROUND_LINEUP_P0: Array[String] = [
	"abrams",
	"ifv",
	"mshorad",
	"rocket_artillery",
	"scout_car",
	"tanker",
	"mcv",
	"rifleman",
	"rocket_soldier",
	"aa_soldier",
	"sniper",
	"delta",
	"engineer",
]
const GROUND_LINEUP_P1: Array[String] = [
	"t90m",
	"ifv",
	"pantsir",
	"howitzer",
	"tos1",
	"ew_truck",
	"scout_car",
	"tanker",
	"mcv",
	"rifleman",
	"rocket_soldier",
	"aa_soldier",
	"spetsnaz",
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0] if args.size() > 0 else OS.get_user_data_dir()
	var prefix := args[1] if args.size() > 1 else "shot"
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = VIEWPORT_SIZE
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await _frames(4)

	await _shot_quiet_base(main, out_dir.path_join("%s_quiet_base.png" % prefix))
	await _shot_army_lineup(main, out_dir.path_join("%s_army_lineup.png" % prefix))
	await _shot_big_fight(main, out_dir.path_join("%s_big_fight.png" % prefix))
	await _shot_tactical_view(main, out_dir.path_join("%s_tactical_view.png" % prefix))
	await _shot_oil_economy(main, out_dir.path_join("%s_oil_economy.png" % prefix))

	main.queue_free()
	await _frames(2)
	ModelLibrary.clear_cache()
	quit()


func _reset_scene(main: Node, map_seed: int) -> Dictionary:
	main.call("start", "usa", 0, map_seed, false)
	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	var cam: RtsCamera = main.get_node("RtsCamera")
	var sidebar: Control = main.get_node("UI/Sidebar")
	var hud: Control = main.get_node("UI/Hud")
	var input: PlayerInput = main.get_node("UI/PlayerInput")
	game.paused = true
	game.fog_enabled = false
	cam.cancel_fly_in()
	cam.zoom = RtsCamera.DEFAULT_ZOOM
	cam.call("_apply_zoom")
	sidebar.visible = false
	hud.visible = false
	input.select([])
	return {"game": game, "world": world, "cam": cam, "input": input}


func _shot_quiet_base(main: Node, path: String) -> void:
	var ctx := _reset_scene(main, 7)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	_clear_units(sim)
	var base := _find_flat_patch(sim.map, 14, 11)
	sim.spawn_building("construction_yard", 0, base)
	sim.spawn_building("power_plant", 0, base + Vector2i(4, 0))
	sim.spawn_building("power_plant", 0, base + Vector2i(4, 6))
	sim.spawn_building("barracks", 0, base + Vector2i(4, 3))
	sim.spawn_building("refinery", 0, base + Vector2i(0, 4))
	sim.spawn_building("war_factory", 0, base + Vector2i(7, 0))
	sim.spawn_building("radar", 0, base + Vector2i(7, 4))
	sim.spawn_building("guard_turret", 0, base + Vector2i(11, 3))
	sim.spawn_unit("tanker", 0, base + Vector2i(2, 8))
	sim.spawn_unit("abrams", 0, base + Vector2i(8, 8))
	sim.spawn_unit("rifleman", 0, base + Vector2i(5, 8))
	SimEconomy.refresh_owned(sim)
	cam.focus(WorldSpace.cell_center(base + Vector2i(5, 4)))
	await _frames(8)
	await _capture(path)


func _shot_army_lineup(main: Node, path: String) -> void:
	var ctx := _reset_scene(main, 7)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	_clear_units(sim)
	var anchor := _find_flat_patch(sim.map, 26, 12)
	var p0_views: Dictionary[String, Entity] = {}
	var p1_views: Dictionary[String, Entity] = {}
	for i: int in GROUND_LINEUP_P0.size():
		var def_id := GROUND_LINEUP_P0[i]
		var col := i % 7
		var row := Fx.div(i, 7)
		var cell := anchor + Vector2i(col * 3, row * 3)
		var u := sim.spawn_unit(def_id, 0, cell)
		u.facing = Vector2i(Fx.ONE, 0)
		p0_views[def_id] = u
	for i: int in GROUND_LINEUP_P1.size():
		var def_id := GROUND_LINEUP_P1[i]
		var col := i % 7
		var row := Fx.div(i, 7)
		var cell := anchor + Vector2i(col * 3, 6 + row * 3)
		var u := sim.spawn_unit(def_id, 1, cell)
		u.facing = Vector2i(-Fx.ONE, 0)
		p1_views[def_id] = u
	var b2x2 := sim.spawn_building("power_plant", 0, anchor + Vector2i(22, 1))
	var b3x3 := sim.spawn_building("war_factory", 1, anchor + Vector2i(22, 6))
	var jet := sim.spawn_unit("f35", 0, anchor + Vector2i(22, 4))
	jet.air_state = Entity.AirState.OUTBOUND
	jet.facing = Vector2i(Fx.ONE, 0)
	cam.focus(WorldSpace.cell_center(anchor + Vector2i(11, 5)))
	await _frames(10)
	_report_screen_sizes(cam, world, p0_views, p1_views, b2x2, b3x3, jet)
	await _capture(path)


func _shot_big_fight(main: Node, path: String) -> void:
	var ctx := _reset_scene(main, 7)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var input: PlayerInput = ctx["input"]
	var sim: Sim = game.sim
	_clear_units(sim)
	var center := _find_flat_patch(sim.map, 22, 16)
	var selected_ids: Array[int] = []
	var p0_types: Array[String] = [
		"abrams",
		"abrams",
		"abrams",
		"ifv",
		"ifv",
		"mshorad",
		"rocket_artillery",
		"rifleman",
		"rifleman",
		"rocket_soldier",
	]
	for i: int in p0_types.size():
		var u := sim.spawn_unit(
			p0_types[i], 0, center + Vector2i(2 + Fx.div(i, 4) * 2, 2 + (i % 4) * 3)
		)
		u.facing = Vector2i(Fx.ONE, 0)
		if i < 5:
			u.hp = Fx.div(u.def.max_hp * 65, 100)
			selected_ids.append(u.id)
	var p1_types: Array[String] = [
		"t90m",
		"t90m",
		"t90m",
		"ifv",
		"pantsir",
		"howitzer",
		"tos1",
		"rifleman",
		"rifleman",
		"rocket_soldier",
	]
	for i: int in p1_types.size():
		var u := sim.spawn_unit(
			p1_types[i], 1, center + Vector2i(13 + Fx.div(i, 4) * 2, 2 + (i % 4) * 3)
		)
		u.facing = Vector2i(-Fx.ONE, 0)
		if i < 4:
			u.hp = Fx.div(u.def.max_hp * 55, 100)
	var burning_a := sim.spawn_building("war_factory", 1, center + Vector2i(17, 2))
	burning_a.hp = Fx.div(burning_a.def.max_hp * 20, 100)
	var burning_b := sim.spawn_building("barracks", 1, center + Vector2i(17, 7))
	burning_b.hp = Fx.div(burning_b.def.max_hp * 40, 100)
	cam.focus(WorldSpace.cell_center(center + Vector2i(10, 6)))
	input.select(selected_ids)
	await _frames(4)
	var mid_w := WorldSpace.cell_center(center + Vector2i(10, 6))
	world.effects.blast(mid_w + Vector3(-1.5, 0.0, -1.0), true, 0.0)
	world.effects.blast(mid_w + Vector3(2.2, 0.0, 1.4), false, 0.0)
	world.effects.wreck(Rules.get_def("t90m"), mid_w + Vector3(0.5, 0.0, -2.5), 0.7)
	world.effects.wreck(Rules.get_def("abrams"), mid_w + Vector3(-2.5, 0.0, 2.2), -0.4)
	world.effects.fire_shot(
		mid_w + Vector3(-6.0, 0.0, -2.0),
		mid_w + Vector3(4.0, 0.0, -1.5),
		0.5,
		EntityDef.Warhead.ARMOR_PIERCING
	)
	world.effects.fire_shot(
		mid_w + Vector3(5.0, 0.0, 2.0),
		mid_w + Vector3(-5.0, 0.0, 1.0),
		0.5,
		EntityDef.Warhead.MISSILE
	)
	world.order_markers.show_move(mid_w + Vector3(-5.0, 0.0, 4.5))
	world.order_markers.show_attack_target(mid_w + Vector3(5.5, 0.0, -3.5), 1.6)
	await _frames(10)
	await _capture(path)


func _shot_tactical_view(main: Node, path: String) -> void:
	var ctx := _reset_scene(main, 7)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var input: PlayerInput = ctx["input"]
	var sim: Sim = game.sim
	_clear_units(sim)
	var center := _find_flat_patch(sim.map, 16, 12)
	var tank := sim.spawn_unit("abrams", 0, center + Vector2i(4, 5))
	tank.facing = Vector2i(Fx.ONE, 0)
	tank.hp = Fx.div(tank.def.max_hp * 72, 100)
	var ifv := sim.spawn_unit("ifv", 0, center + Vector2i(4, 8))
	ifv.facing = Vector2i(Fx.ONE, 0)
	var aa := sim.spawn_unit("mshorad", 0, center + Vector2i(7, 8))
	aa.facing = Vector2i(Fx.ONE, 0)
	var sq := sim.spawn_unit("rifleman", 0, center + Vector2i(7, 5))
	sq.facing = Vector2i(Fx.ONE, 0)
	var t90 := sim.spawn_unit("t90m", 1, center + Vector2i(11, 5))
	t90.facing = Vector2i(-Fx.ONE, 0)
	t90.hp = Fx.div(t90.def.max_hp * 48, 100)
	var ru_sq := sim.spawn_unit("rocket_soldier", 1, center + Vector2i(11, 8))
	ru_sq.facing = Vector2i(-Fx.ONE, 0)
	var wf := sim.spawn_building("war_factory", 0, center + Vector2i(0, 3))
	wf.hp = Fx.div(wf.def.max_hp * 85, 100)
	cam.zoom = 18.0
	cam.call("_apply_zoom")
	cam.focus(WorldSpace.cell_center(center + Vector2i(7, 6)))
	input.select([tank.id, ifv.id])
	await _frames(10)
	await _capture(path)


func _shot_oil_economy(main: Node, path: String) -> void:
	var ctx := _reset_scene(main, 7)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	_clear_units(sim)
	var wells := _find_wells_near(sim.map, sim.players[0].start_cell)
	var well_anchor := wells[0] if not wells.is_empty() else sim.players[0].start_cell
	for i: int in mini(wells.size(), 5):
		var c := wells[i]
		var idx := c.y * sim.map.width + c.x
		var mx := maxi(sim.map.oil_max[idx], 1)
		var ratios: Array[int] = [100, 72, 40, 15, 0]
		sim.map.oil[idx] = Fx.div(mx * ratios[i], 100)
	world.terrain.refresh_wells()
	var base := _find_flat_patch_near(sim.map, well_anchor, 11, 8)
	sim.spawn_building("construction_yard", 0, base)
	sim.spawn_building("refinery", 0, base + Vector2i(0, 4))
	sim.spawn_building("war_factory", 0, base + Vector2i(4, 0))
	sim.spawn_building("radar", 0, base + Vector2i(8, 4))
	SimEconomy.refresh_owned(sim)
	sim.players[0].credits = 2000
	sim.players[0].queue(EntityDef.Category.VEHICLE).append("abrams")
	var abrams_ticks := Rules.get_def("abrams").build_ticks
	sim.players[0].progress[EntityDef.Category.VEHICLE] = Fx.div(abrams_ticks * 62, 100) * 100
	var working := sim.spawn_unit("tanker", 0, well_anchor + Vector2i(1, 2))
	working.order = Entity.Order.HARVEST
	working.harvest_state = Entity.HarvestState.PUMPING
	working.cargo = 12
	var idle := sim.spawn_unit("tanker", 0, base + Vector2i(-2, 4))
	idle.order = Entity.Order.IDLE
	idle.cargo = 0
	var focus_cell := Vector2i(
		Fx.div(well_anchor.x + base.x + 3, 2), Fx.div(well_anchor.y + base.y + 3, 2)
	)
	cam.focus(WorldSpace.cell_center(focus_cell))
	await _frames(10)
	await _capture(path)


func _report_screen_sizes(
	cam: RtsCamera,
	world: WorldView,
	p0_views: Dictionary[String, Entity],
	p1_views: Dictionary[String, Entity],
	b2x2: Entity,
	b3x3: Entity,
	jet: Entity
) -> void:
	print(
		(
			"=== SCREEN SIZE MEASUREMENTS (1920x1080, zoom=%.1fm, fov=%.1f) ==="
			% [cam.zoom, cam.camera.fov]
		)
	)
	var checks := [
		["abrams (US MBT)", p0_views.get("abrams")],
		["t90m (RU MBT)", p1_views.get("t90m")],
		["ifv (US Bradley)", p0_views.get("ifv")],
		["mshorad (US AA)", p0_views.get("mshorad")],
		["pantsir (RU AA)", p1_views.get("pantsir")],
		["rocket_artillery (HIMARS)", p0_views.get("rocket_artillery")],
		["howitzer (2S19 Msta-S)", p1_views.get("howitzer")],
		["scout_car (JLTV)", p0_views.get("scout_car")],
		["tanker (Fuel Tanker)", p0_views.get("tanker")],
		["mcv", p0_views.get("mcv")],
		["rifleman (squad)", p0_views.get("rifleman")],
		["power_plant (2x2)", b2x2],
		["war_factory (3x3)", b3x3],
		["f35 (jet)", jet],
	]
	for item: Array in checks:
		var label := str(item[0])
		var ent := item[1] as Entity
		if ent == null:
			continue
		var view := world.view_of(ent.id)
		if view == null:
			continue
		var sz := _projected_size(cam.camera, view.model)
		print("  %-26s : %5.1f x %5.1f px (max %.1f px)" % [label, sz.x, sz.y, maxf(sz.x, sz.y)])
	var rifle_ent := p0_views.get("rifleman") as Entity
	if rifle_ent != null:
		var rv := world.view_of(rifle_ent.id)
		if rv != null:
			var first_s := rv.model.get_node_or_null("Soldier_0") as Node3D
			if first_s != null:
				var h := ModelLibrary.INFANTRY_HEIGHT * Presentation.unit_scale()
				var foot := first_s.global_position
				var head := foot + Vector3(0.0, h, 0.0)
				var sp_foot := cam.camera.unproject_position(foot)
				var sp_head := cam.camera.unproject_position(head)
				var px_h := absf(sp_foot.y - sp_head.y)
				print("  %-26s : height %.1f px (drawn %.2f m)" % ["soldier (single)", px_h, h])


func _projected_size(camera: Camera3D, root_node: Node3D) -> Vector2:
	var min_p := Vector2(INF, INF)
	var max_p := Vector2(-INF, -INF)
	var found := false
	for child: Node in root_node.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or not mi.is_visible_in_tree() or mi.mesh == null:
			continue
		if mi.name == "MuzzleFlash" or _in_lod1(mi):
			continue
		var box := mi.mesh.get_aabb()
		var xf := mi.global_transform
		for i: int in 8:
			var wp := xf * box.get_endpoint(i)
			if camera.is_position_behind(wp):
				continue
			var sp := camera.unproject_position(wp)
			min_p.x = minf(min_p.x, sp.x)
			min_p.y = minf(min_p.y, sp.y)
			max_p.x = maxf(max_p.x, sp.x)
			max_p.y = maxf(max_p.y, sp.y)
			found = true
	return (max_p - min_p) if found else Vector2.ZERO


func _in_lod1(node: Node) -> bool:
	var cur: Node = node
	while cur != null:
		if cur.name == "LOD1":
			return true
		cur = cur.get_parent()
	return false


func _clear_units(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		if e.def.id != "oil_derrick":
			e.dead = true
	sim.step()


func _find_flat_patch(map: MapData, w: int, h: int) -> Vector2i:
	var mid_x := Fx.div(map.width - w, 2)
	var mid_y := Fx.div(map.height - h, 2)
	return _find_flat_patch_near(map, Vector2i(mid_x, mid_y), w, h)


func _find_flat_patch_near(map: MapData, target: Vector2i, w: int, h: int) -> Vector2i:
	for radius: int in range(0, 32, 2):
		for dy: int in range(-radius, radius + 1, 2):
			for dx: int in range(-radius, radius + 1, 2):
				var origin := Vector2i(target.x + dx, target.y + dy)
				if _patch_clear(map, origin, w, h):
					return origin
	return Vector2i(16, 16)


func _patch_clear(map: MapData, origin: Vector2i, w: int, h: int) -> bool:
	if (
		origin.x < 4
		or origin.y < 4
		or origin.x + w >= map.width - 4
		or origin.y + h >= map.height - 4
	):
		return false
	for y: int in range(origin.y, origin.y + h):
		for x: int in range(origin.x, origin.x + w):
			var c := Vector2i(x, y)
			if map.terrain_at(c) != MapData.Terrain.GROUND or map.is_well(c):
				return false
	return true


func _find_wells_near(map: MapData, start: Vector2i) -> Array[Vector2i]:
	var wells: Array[Vector2i] = []
	for y: int in map.height:
		for x: int in map.width:
			var c := Vector2i(x, y)
			if map.is_well(c):
				wells.append(c)
	wells.sort_custom(
		func(a: Vector2i, b: Vector2i) -> bool:
			return (a - start).length_squared() < (b - start).length_squared()
	)
	return wells


func _frames(n: int) -> void:
	for i: int in n:
		await process_frame


func _capture(path: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("saved " + path)
