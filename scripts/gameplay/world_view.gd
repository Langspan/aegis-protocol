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
var _last_overlay_rev := -1
var _last_graphics_rev := -1


func _ready() -> void:
	var child_pairs: Array = [
		[terrain, "Terrain"],
		[_units, "Entities"],
		[effects, "Effects"],
		[audio, "Audio"],
		[strike_fx, "Strikes"],
		[order_markers, "OrderMarkers"],
		[tactical_overlay, "TacticalOverlay"],
		[_atmosphere, "Atmosphere"],
		[fog_view, "Fog"],
	]
	for pair: Array in child_pairs:
		var child: Node = pair[0]
		child.name = str(pair[1])
		add_child(child)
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


## Returns existing EntityView for `e` or creates it immediately so unload/spawn cues start frame 0.
func ensure_view(e: Entity) -> EntityView:
	var view: EntityView = _views.get(e.id)
	return view if view != null else _create_view(e)


## Detaches and hides a destroyed entity's EntityView on its exact destruction frame.
func release_view(id: int) -> EntityView:
	var old_view: EntityView = _views.get(id)
	if old_view != null:
		old_view.visible = false
		old_view.queue_free()
		_views.erase(id)
	return old_view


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
	_last_graphics_rev = GraphicsSettings.revision()
	GraphicsSettings.sync_world(terrain, _units, effects, _atmosphere)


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
		view.set_fog_visible(shown)
		if not shown:
			continue
		view.update_from(e, game.alpha, delta, sim)
		if e.def.is_heli() and view.heli_animator() != null:
			var wash_i := view.heli_animator().rotor_wash_intensity()
			if wash_i > 0.0:
				var wash_surf := CombatSurface.classify_ground(sim.map, game.biome, view.position)
				effects.rotor_wash.pulse(e.id, view.position, wash_i, int(wash_surf))
		if (
			e.def.category == EntityDef.Category.VEHICLE
			and not e.def.is_air()
			and e.prev_pos != e.pos
			and (_frame + e.id) % 3 == 0
		):
			var veh_surf := CombatSurface.classify_ground(sim.map, game.biome, view.position)
			var fac := sim.players[e.owner].faction if e.owner >= 0 else ""
			var wheeled := CombatSurface.is_wheeled(e.def, fac)
			var spd := CombatSurface.vehicle_speed_ratio(e)
			effects.record_vehicle_track(
				e.id, view.position, view.rotation.y, 1.05 if wheeled else 1.35, veh_surf
			)
			effects.combat_vfx.pulse_vehicle_dust(
				view.position, view.rotation.y, veh_surf, spd, wheeled, e.id
			)
	if absf(Presentation.zoom() - _last_pres_zoom) > Presentation.EPSILON:
		_last_pres_zoom = Presentation.zoom()
		TeamVisuals.sync_presentation()
		effects.sync_presentation()
		tactical_overlay.sync_presentation()
		_atmosphere.sync_presentation()
	if OverlayPolicy.revision() != _last_overlay_rev:
		_last_overlay_rev = OverlayPolicy.revision()
		TeamVisuals.sync_presentation()
		tactical_overlay.sync_presentation()
		strike_fx.sync_overlay_policy()
		order_markers.visible = OverlayPolicy.order_lines_alpha() > 0.01
		_sync_entity_ring_visibility()
	if GraphicsSettings.revision() != _last_graphics_rev:
		_last_graphics_rev = GraphicsSettings.revision()
		GraphicsSettings.sync_world(terrain, _units, effects, _atmosphere)
	strike_fx.update_from(sim, game.alpha, delta, viewer)
	order_markers.update_from(sim, game.alpha, delta)
	tactical_overlay.update_from(sim, game.alpha, _selected, viewer)
	effects.wreckage().sync_fog(sim, viewer)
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
		var remove := not known.has(id)
		if not remove:
			var entry: Dictionary = known[id]
			var def := Rules.get_def(str(entry["def"]))
			var fp := def.footprint if def != null else Vector2i.ONE
			remove = sim.fog.is_building_pos_visible(viewer, entry["cell"], fp)
		if remove:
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
		var fac := ""
		if ghost_ent.owner >= 0 and ghost_ent.owner < sim.players.size():
			fac = sim.players[ghost_ent.owner].faction
		var gv := EntityView.new()
		gv.setup(ghost_ent, null, fac)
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
	GraphicsSettings.apply_lod_bias(view)
	view.set_selected(_selected.has(e.id))
	view.sync_overlay_policy()
	return view


func _sync_entity_ring_visibility() -> void:
	for view: EntityView in _views.values():
		view.sync_overlay_policy()


func _on_sim_events(events: Array[Dictionary]) -> void:
	var local := game.local_player
	var viewer := game.fog_viewer()
	for ev in events:
		match ev["type"]:
			"shot":
				ImpactFx.dispatch_shot_event(self, ev, viewer, local)
			"flares":
				if viewer >= 0 and not game.sim.fog.is_visible(viewer, Fx.to_cell(ev["pos"])):
					continue
				var fid := int(ev.get("id", -1))
				var f_ent := game.sim.get_entity(fid)
				var f_view: EntityView = _views.get(fid)
				var f_h := (
					ModelLibrary.height_of(f_ent) if f_ent != null else ModelLibrary.HELI_HEIGHT
				)
				if f_view != null and f_view.model != null:
					f_h = f_view.model.position.y
				var fd: Vector2i = ev.get("facing", Vector2i(1, 0))
				effects.combat_vfx.spawn_flares(
					WorldSpace.to_world(ev["pos"], f_h), Vector3(float(fd.x), 0.0, float(fd.y))
				)
			"smoke_screen":
				if viewer < 0 or game.sim.fog.is_visible(viewer, Fx.to_cell(ev["pos"])):
					effects.combat_vfx.spawn_smoke_screen(WorldSpace.to_world(ev["pos"]), 1.0)
			"bomb":
				if viewer < 0 or game.sim.fog.is_visible(viewer, Fx.to_cell(ev["pos"])):
					var bpos := WorldSpace.to_world(ev["pos"])
					effects.bomb(
						bpos, CombatSurface.classify_ground(game.sim.map, game.biome, bpos)
					)
			"strike_impact":
				strike_fx.remove_strike(int(ev.get("id", -1)))
				var is_super := bool(ev.get("superweapon", false))
				var s_owner := int(ev.get("player", -1))
				if (
					is_super
					or viewer < 0
					or s_owner == viewer
					or game.sim.fog.is_visible(viewer, Fx.to_cell(ev["pos"]))
				):
					var spos := WorldSpace.to_world(ev["pos"])
					var ssurf := CombatSurface.classify_ground(game.sim.map, game.biome, spos)
					effects.strike_impact(spos, is_super, ssurf)
			"geran_impact":
				if viewer < 0 or game.sim.fog.is_visible(viewer, Fx.to_cell(ev["pos"])):
					var gpos := WorldSpace.to_world(ev["pos"])
					var gsurf := CombatSurface.classify_ground(game.sim.map, game.biome, gpos)
					effects.blast(gpos, true, 0.36, gsurf, Vector3.ZERO, 3.6)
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
				BuildingRuinFx.on_destroyed(self, ev, viewer, local)
			"unloaded":
				SquadDeployFx.on_unloaded(self, ev, viewer)
			"built":
				var built_ent := game.sim.get_entity(int(ev.get("id", -1)))
				if built_ent != null and built_ent.is_building():
					effects.wreckage().clear_ruins_in_footprint(
						built_ent.cell, built_ent.def.footprint
					)
				if int(ev["player"]) == local:
					audio.play_sfx_2d("place")
			"ready", "promoted":
				if int(ev["player"]) == local:
					audio.play_radio_alert("construction_complete")
