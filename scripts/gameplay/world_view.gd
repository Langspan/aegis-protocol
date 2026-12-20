## Shows the Sim in 3D: keeps one EntityView per entity and turns sim
## events into effects. Read-only: it never changes the Sim.
class_name WorldView
extends Node3D

const WELL_REFRESH_FRAMES := 20
const PICK_PADDING := 0.4

var game: Game
var terrain := TerrainView.new()
var effects := Effects.new()
var strike_fx := StrikeFx.new()
var _vfx := VfxAssets.new()
var _atmosphere := BattleAtmosphere.new()
var _units := Node3D.new()
var _views: Dictionary[int, EntityView] = {}
var _selected: Dictionary[int, bool] = {}
var _ghost: MeshInstance3D
var _ghost_ok := ModelLibrary.flat(Color(0.3, 1.0, 0.4, 0.45))
var _ghost_bad := ModelLibrary.flat(Color(1.0, 0.25, 0.2, 0.45))
var _frame := 0


func _ready() -> void:
	terrain.name = "Terrain"
	effects.name = "Effects"
	strike_fx.name = "Strikes"
	_units.name = "Entities"
	_atmosphere.name = "Atmosphere"
	add_child(terrain)
	add_child(_units)
	add_child(effects)
	add_child(strike_fx)
	add_child(_atmosphere)
	effects.setup(_vfx)
	strike_fx.setup(_vfx)
	_atmosphere.setup(_vfx)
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
	for e: Entity in game.sim.entities.values():
		if e.dead:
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
	_selected.clear()
	effects.clear_all()
	strike_fx.clear_all()
	terrain.build(game.sim.map)


func _process(delta: float) -> void:
	if game == null or not game.is_running():
		return
	var sim := game.sim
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
		view.update_from(e, game.alpha, delta, sim)
	strike_fx.update_from(sim, game.alpha, delta)
	_frame += 1
	if _frame % WELL_REFRESH_FRAMES == 0:
		terrain.refresh_wells()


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
	for ev in events:
		match ev["type"]:
			"shot":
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
					effects.fire_shot(
						from_w, to_w, to_h, warhead, muzzle, from_h + 0.65, muzzle_world
					)
			"bomb":
				effects.bomb(WorldSpace.to_world(ev["pos"]))
			"strike_impact":
				var spos := WorldSpace.to_world(ev["pos"])
				effects.strike_impact(spos, bool(ev.get("superweapon", false)))
			"geran_impact":
				var gpos := WorldSpace.to_world(ev["pos"])
				effects.blast(gpos, true, 0.36)
				effects.scorch(gpos, 3.6)
			"geran_launch", "strike_launched":
				effects.play_sound("missile")
			"superweapon_detected", "superweapon_ready", "superweapon_launched":
				effects.play_sound("alarm")
				if str(ev["type"]) == "superweapon_launched":
					var sfx := "jet" if str(ev.get("power", "")) == "b2_strike" else "missile"
					effects.play_sound(sfx)
			"launch":
				effects.play_sound("jet")
			"destroyed":
				var def := Rules.get_def(str(ev["def"]))
				var at := WorldSpace.to_world(ev["pos"], ModelLibrary.flight_height(def))
				var old_view: EntityView = _views.get(int(ev.get("id", -1)))
				var yaw := old_view.rotation.y if old_view != null else randf() * TAU
				if def.is_building():
					effects.blast(at, true, 0.72)
					var crater := (
						maxi(def.footprint.x, def.footprint.y) * WorldSpace.CELL_SIZE * 1.15
					)
					effects.scorch(at, crater)
				elif def.category == EntityDef.Category.VEHICLE:
					effects.blast(at, true, 0.38)
					effects.wreck(def, at, yaw)
				elif def.is_air():
					effects.blast(at, true, 0.3)
				else:
					effects.blast(at, false, 0.0)
			"built":
				if int(ev["player"]) == local:
					effects.play_sound("place")
			"ready":
				if int(ev["player"]) == local:
					effects.play_sound("complete")
