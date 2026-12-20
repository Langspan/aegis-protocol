## Shows the Sim in 3D: keeps one EntityView per entity and turns sim
## events into effects. Read-only: it never changes the Sim.
class_name WorldView
extends Node3D

const WELL_REFRESH_FRAMES := 20
const PICK_PADDING := 0.4

var game: Game
var terrain := TerrainView.new()
var fog_view := FogView.new()
var effects := Effects.new()
var audio := AudioManager.new()
var strike_fx := StrikeFx.new()
var order_markers := OrderMarkers.new()
var tactical_overlay := TacticalOverlay3D.new()
var _vfx := VfxAssets.new()
var _atmosphere := BattleAtmosphere.new()
var _units := Node3D.new()
var _views: Dictionary[int, EntityView] = {}
var _ghost_views: Dictionary[int, EntityView] = {}
var _selected: Dictionary[int, bool] = {}
var _ghost: MeshInstance3D
var _ghost_ok := ModelLibrary.flat(Color(0.3, 1.0, 0.4, 0.45))
var _ghost_bad := ModelLibrary.flat(Color(1.0, 0.25, 0.2, 0.45))
var _frame := 0
var _last_pres_zoom := -1.0


func _ready() -> void:
	terrain.name = "Terrain"
	fog_view.name = "Fog"
	effects.name = "Effects"
	audio.name = "Audio"
	strike_fx.name = "Strikes"
	order_markers.name = "OrderMarkers"
	tactical_overlay.name = "TacticalOverlay"
	_units.name = "Entities"
	_atmosphere.name = "Atmosphere"
	add_child(terrain)
	add_child(_units)
	add_child(effects)
	add_child(audio)
	add_child(strike_fx)
	add_child(order_markers)
	add_child(tactical_overlay)
	add_child(_atmosphere)
	add_child(fog_view)
	effects.setup(_vfx)
	effects.audio = audio
	strike_fx.setup(_vfx)
	_atmosphere.setup(_vfx)
	effects.set_atmosphere(_atmosphere)
	_ghost = MeshInstance3D.new()
	_ghost.mesh = BoxMesh.new()
	_ghost.visible = false
	add_child(_ghost)


func bind(game_node: Game) -> void:
	game = game_node
	game.match_started.connect(_on_match_started)
	game.sim_events.connect(_on_sim_events)


func view_of(id: int) -> EntityView:
	return _views.get(id)


func ghost_view_of(id: int) -> EntityView:
	return _ghost_views.get(id)


func set_selection(ids: Array[int]) -> void:
	for id in _selected:
		if _views.has(id):
			_views[id].set_selected(false)
	_selected.clear()
	for id in ids:
		_selected[id] = true
		if _views.has(id):
			_views[id].set_selected(true)


func show_ghost(def: EntityDef, cell: Vector2i, valid: bool) -> void:
	var span := Vector2(def.footprint) * WorldSpace.CELL_SIZE
	(_ghost.mesh as BoxMesh).size = Vector3(span.x, 0.6, span.y)
	_ghost.position = Vector3(cell.x, 0, cell.y) * WorldSpace.CELL_SIZE
	_ghost.position += Vector3(span.x / 2.0, 0.3, span.y / 2.0)
	_ghost.material_override = _ghost_ok if valid else _ghost_bad
	_ghost.visible = true


func hide_ghost() -> void:
	_ghost.visible = false


func show_strike_preview(power_id: String, cell: Vector2i) -> void:
	if game != null and game.is_running():
		strike_fx.show_preview(power_id, cell, game.sim, game.local_player)


func hide_strike_preview() -> void:
	strike_fx.hide_preview()


## The entity under a ground point, or -1. Units win over buildings.
func entity_at(point: Vector3) -> int:
	var best := -1
	var best_d := INF
	var cell := WorldSpace.to_cell(point)
	var viewer := game.fog_viewer()
	for e: Entity in game.sim.entities.values():
		if e.dead:
			continue
		if viewer >= 0 and not game.sim.fog.is_entity_visible(viewer, e, game.sim):
			continue
		if e.is_building():
			if best == -1 and Rect2i(e.cell, e.def.footprint).has_point(cell):
				best = e.id
			continue
		var at := WorldSpace.lerp_world(e.prev_pos, e.pos, game.alpha)
		var d := Vector2(at.x - point.x, at.z - point.z).length()
		if d < EntityView.entity_radius(e.def) + PICK_PADDING and d < best_d:
			best = e.id
			best_d = d
	return best


func _on_match_started() -> void:
	for view: EntityView in _views.values():
		view.queue_free()
	_views.clear()
	_clear_ghosts()
	_selected.clear()
	effects.clear_all()
	audio.reset_match(game.biome)
	InfantryMaterials.set_biome(game.biome)
	effects.rotor_wash.set_biome(game.biome)
	effects.combat_vfx.set_biome(game.biome)
	_atmosphere.clear_haze()
	_atmosphere.set_biome(game.biome)
	strike_fx.clear_all()
	order_markers.clear_all()
	terrain.build(game.sim.map, game.biome)
	tactical_overlay.build(game.sim.map)
	fog_view.setup(game.sim.map)


func _process(delta: float) -> void:
	if game == null or not game.is_running():
		return
	var sim := game.sim
	var viewer := game.fog_viewer()
	for id: int in _views.keys():
		if sim.get_entity(id) == null:
			_views[id].queue_free()
			_views.erase(id)
	for e: Entity in sim.entities.values():
		if e.dead:
			continue
		var view: EntityView = _views.get(e.id)
		if view == null:
			view = _create_view(e)
		var shown := viewer < 0 or sim.fog.is_entity_visible(viewer, e, sim)
		view.visible = shown
		if not shown:
			continue
		view.update_from(e, game.alpha, delta, sim)
		if e.def.is_heli() and view.heli_animator() != null:
			var wash_i := view.heli_animator().rotor_wash_intensity()
			if wash_i > 0.0:
				effects.rotor_wash.pulse(e.id, view.position, wash_i)
		if e.def.category == EntityDef.Category.VEHICLE and not e.def.is_air():
			if e.prev_pos != e.pos:
				effects.record_vehicle_track(e.id, view.position, view.rotation.y)
				effects.combat_vfx.pulse_vehicle_dust(view.position, view.rotation.y)
	if absf(Presentation.zoom() - _last_pres_zoom) > Presentation.EPSILON:
		_last_pres_zoom = Presentation.zoom()
		TeamVisuals.sync_presentation()
		effects.sync_presentation()
		tactical_overlay.sync_presentation()
		_atmosphere.sync_presentation()
	strike_fx.update_from(sim, game.alpha, delta)
	order_markers.update_from(sim, game.alpha, delta)
	tactical_overlay.update_from(sim, game.alpha, _selected)
	_frame += 1
	if _frame % WELL_REFRESH_FRAMES == 0:
		terrain.refresh_wells()
	_sync_ghosts(sim, viewer)
	fog_view.update_from(sim, viewer, delta)


func _clear_ghosts() -> void:
	for ghost: EntityView in _ghost_views.values():
		ghost.queue_free()
	_ghost_views.clear()


func _sync_ghosts(sim: Sim, viewer: int) -> void:
	if viewer < 0:
		if not _ghost_views.is_empty():
			_clear_ghosts()
		return
	var known := sim.fog.known_for(viewer)
	for id: int in _ghost_views.keys():
		if not known.has(id):
			_ghost_views[id].queue_free()
			_ghost_views.erase(id)
			continue
		var entry: Dictionary = known[id]
		var def := Rules.get_def(str(entry["def"]))
		var fp := def.footprint if def != null else Vector2i.ONE
		if sim.fog.is_building_pos_visible(viewer, entry["cell"], fp):
			_ghost_views[id].queue_free()
			_ghost_views.erase(id)
	for id_val: Variant in known.keys():
		var bid := int(id_val)
		if _ghost_views.has(bid):
			continue
		var entry: Dictionary = known[bid]
		var def := Rules.get_def(str(entry["def"]))
		if def == null or sim.fog.is_building_pos_visible(viewer, entry["cell"], def.footprint):
			continue
		var ghost_ent := Entity.new()
		ghost_ent.id = bid
		ghost_ent.def = def
		ghost_ent.owner = int(entry["owner"])
		ghost_ent.cell = entry["cell"]
		ghost_ent.pos = entry["pos"]
		ghost_ent.prev_pos = ghost_ent.pos
		ghost_ent.hp = def.max_hp
		var faction := ""
		if ghost_ent.owner >= 0 and ghost_ent.owner < sim.players.size():
			faction = sim.players[ghost_ent.owner].faction
		var gv := EntityView.new()
		gv.setup(ghost_ent, null, faction)
		gv.position = WorldSpace.to_world(ghost_ent.pos)
		_units.add_child(gv)
		_ghost_views[bid] = gv


func _create_view(e: Entity) -> EntityView:
	var view := EntityView.new()
	var faction := ""
	if game != null and game.sim != null and e.owner >= 0 and e.owner < game.sim.players.size():
		faction = game.sim.players[e.owner].faction
	view.setup(e, _vfx, faction)
	view.position = WorldSpace.to_world(e.pos)
	_units.add_child(view)
	_views[e.id] = view
	view.set_selected(_selected.has(e.id))
	return view


func _on_sim_events(events: Array[Dictionary]) -> void:
	var local := game.local_player
	var viewer := game.fog_viewer()
	for ev in events:
		match ev["type"]:
			"shot":
				if viewer >= 0:
					var f_vis := game.sim.fog.is_visible(viewer, Fx.to_cell(ev["from_pos"]))
					var t_vis := game.sim.fog.is_visible(viewer, Fx.to_cell(ev["to_pos"]))
					if not f_vis and not t_vis:
						continue
				var from_w := WorldSpace.to_world(ev["from_pos"])
				var to_w := WorldSpace.to_world(ev["to_pos"])
				var shooter_id := int(ev.get("from", -1))
				var weapon_idx := int(ev.get("weapon_idx", 0))
				var shooter_view: EntityView = _views.get(shooter_id)
				var muzzle_world := Vector3.INF
				if shooter_view != null:
					shooter_view.on_shot(from_w, to_w, weapon_idx)
					muzzle_world = shooter_view.muzzle_world_pos(weapon_idx)
				if bool(ev.get("arc", false)):
					var arc_origin := muzzle_world if muzzle_world != Vector3.INF else from_w
					effects.artillery_shot(
						arc_origin,
						to_w,
						int(ev.get("splash", 0)) >= 2500,
						muzzle_world != Vector3.INF
					)
				else:
					var shooter := game.sim.get_entity(shooter_id)
					var target := game.sim.get_entity(int(ev["to"]))
					var from_h := ModelLibrary.height_of(shooter) if shooter != null else 0.0
					var to_h := ModelLibrary.height_of(target) if target != null else 0.0
					var muzzle := (
						EntityView.entity_radius(shooter.def) * 0.85 if shooter != null else 0.5
					)
					var warhead: EntityDef.Warhead = (
						int(ev.get("warhead", EntityDef.Warhead.BULLET)) as EntityDef.Warhead
					)
					var s_owner := shooter.owner if shooter != null else 0
					var heavy_b := (
						shooter != null and shooter.def.category != EntityDef.Category.INFANTRY
					)
					effects.fire_shot(
						from_w,
						to_w,
						to_h,
						warhead,
						muzzle,
						from_h + 0.65,
						muzzle_world,
						s_owner,
						heavy_b
					)
					if target != null and target.owner == local and target.is_building():
						if not game.spectating:
							audio.report_combat_event(to_w, 2.0, true)
			"flares":
				if viewer >= 0 and not game.sim.fog.is_visible(viewer, Fx.to_cell(ev["pos"])):
					continue
				var f_ent := game.sim.get_entity(int(ev.get("id", -1)))
				var f_h := (
					ModelLibrary.height_of(f_ent) if f_ent != null else ModelLibrary.HELI_HEIGHT
				)
				var f_view: EntityView = _views.get(int(ev.get("id", -1)))
				if f_view != null and f_view.model != null:
					f_h = f_view.model.position.y
				var f_pos := WorldSpace.to_world(ev["pos"], f_h)
				var f_dir := Vector3(
					float((ev.get("facing", Vector2i(1, 0)) as Vector2i).x),
					0.0,
					float((ev.get("facing", Vector2i(1, 0)) as Vector2i).y)
				)
				effects.combat_vfx.spawn_flares(f_pos, f_dir)
			"smoke_screen":
				if viewer >= 0 and not game.sim.fog.is_visible(viewer, Fx.to_cell(ev["pos"])):
					continue
				effects.combat_vfx.spawn_smoke_screen(WorldSpace.to_world(ev["pos"]), 1.0)
			"bomb":
				if viewer >= 0 and not game.sim.fog.is_visible(viewer, Fx.to_cell(ev["pos"])):
					continue
				effects.bomb(WorldSpace.to_world(ev["pos"]))
			"strike_impact":
				var spos := WorldSpace.to_world(ev["pos"])
				effects.strike_impact(spos, bool(ev.get("superweapon", false)))
			"geran_impact":
				if viewer >= 0 and not game.sim.fog.is_visible(viewer, Fx.to_cell(ev["pos"])):
					continue
				var gpos := WorldSpace.to_world(ev["pos"])
				effects.blast(gpos, true, 0.36)
				effects.scorch(gpos, 3.6)
			"geran_launch", "strike_launched":
				if ev.has("pos"):
					audio.play_sfx_3d("missile", WorldSpace.to_world(ev["pos"]))
				else:
					audio.play_sfx_2d("missile")
			"superweapon_detected", "superweapon_ready", "superweapon_launched":
				audio.play_radio_alert("superweapon")
				if str(ev["type"]) == "superweapon_launched":
					var pwr := str(ev.get("power", ""))
					audio.play_sfx_2d("jet" if pwr == "b2_strike" else "missile")
			"launch":
				audio.play_sfx_2d("jet")
			"destroyed":
				if viewer >= 0 and not game.sim.fog.is_visible(viewer, Fx.to_cell(ev["pos"])):
					continue
				var def := Rules.get_def(str(ev["def"]))
				var at := WorldSpace.to_world(ev["pos"], ModelLibrary.flight_height(def))
				var old_view: EntityView = _views.get(int(ev.get("id", -1)))
				var yaw := old_view.rotation.y if old_view != null else randf() * TAU
				if def.is_building():
					effects.blast(at, true, 0.78)
					effects.marks().spawn_debris_burst(at, 10, 1.35)
					effects.wreckage().add_building_rubble(def, at)
					if not game.spectating and int(ev.get("owner", -1)) == local:
						audio.report_combat_event(at, 3.0, true)
				elif def.category == EntityDef.Category.VEHICLE:
					effects.blast(at, true, 0.38)
					effects.wreck(def, at, yaw)
				elif def.is_heli():
					var crash_y := (
						old_view.model.position.y
						if old_view != null and old_view.model != null
						else ModelLibrary.flight_height(def)
					)
					var crash_pos := Vector3(at.x, maxf(crash_y, 1.2), at.z)
					var vel := Vector3(-sin(yaw), 0.0, -cos(yaw)) * 5.2
					effects.blast(crash_pos, false, 0.25)
					effects.rotor_wash.spawn_crash(
						def, crash_pos, yaw, vel, Callable(effects, "_on_heli_crash_impact")
					)
				elif def.is_air():
					effects.blast(at, true, 0.3)
				else:
					effects.blast(at, false, 0.0)
			"built":
				if int(ev["player"]) == local:
					audio.play_sfx_2d("place")
			"ready":
				if int(ev["player"]) == local:
					audio.play_radio_alert("construction_complete")
			"promoted":
				if int(ev["player"]) == local:
					audio.play_radio_alert("construction_complete")
