## Strategic screen-space overlays drawn above all 3D smoke/dust/VFX (zero depth occlusion):
## delegates mobile unit nameplates and order/LOS lines to TacticalNameplates, and renders
## economy status (unpowered lightning, production progress, tanker state, oil well gauges).
## Driven by Presentation.zoom_t() so close spectator (4 m) stays uncluttered. Read-only vs Sim.
class_name StatusOverlay
extends RefCounted

const PROD_BAR_W := 52.0
const PROD_BAR_H := 7.0
const CARGO_BAR_W := 34.0
const CARGO_BAR_H := 6.0
const WELL_BAR_W := 36.0
const WELL_BAR_H := 6.0
const HP_UNIT_W := 44.0
const HP_UNIT_H := 7.0
const HP_INF_W := 36.0
const HP_INF_H := 6.0
const HP_BLDG_W := 60.0
const HP_BLDG_H := 8.0

static var _cached_map_id := 0
static var _cached_well_indices: Array[int] = []
static var _cached_well_cells: Array[Vector2i] = []


## True when a building consumes power and its owner is currently in low power / blackout.
static func is_building_unpowered(sim: Sim, entity: Entity) -> bool:
	if sim == null or entity == null or entity.dead or not entity.is_building():
		return false
	if entity.owner < 0 or entity.owner >= sim.players.size() or entity.def.power >= 0:
		return false
	return sim.players[entity.owner].low_power()


## Returns production progress in [0.0, 1.0] if this building is the primary active producer
## for a non-empty queue, or -1.0 when idle.
static func building_production_ratio(sim: Sim, entity: Entity) -> float:
	if sim == null or entity == null or entity.dead or not entity.is_building():
		return -1.0
	if entity.owner < 0 or entity.owner >= sim.players.size():
		return -1.0
	var p := sim.players[entity.owner]
	for cat: int in SimEconomy.QUEUES:
		var front_id := p.front(cat)
		if front_id == "":
			continue
		var front_def := Rules.get_def(front_id)
		if front_def == null or front_def.produced_by != entity.def.id:
			continue
		if _primary_producer(sim, entity.owner, entity.def.id) == entity.id:
			return float(p.progress_percent(cat)) / 100.0
	return -1.0


## True when a fuel tanker is idle (not on a harvest order, or waiting empty with no work).
static func is_tanker_idle(entity: Entity) -> bool:
	if entity == null or entity.dead or not entity.def.is_harvester:
		return false
	if entity.order == Entity.Order.IDLE:
		return true
	return (
		entity.order == Entity.Order.HARVEST
		and entity.harvest_state == Entity.HarvestState.SEEK
		and entity.cargo <= 0
		and entity.work_ticks > 0
	)


## Oil well fill ratio in [0.0, 1.0] for map cell index `idx`, or -1.0 if not a well.
static func well_fill_ratio(map: MapData, idx: int) -> float:
	if map == null or idx < 0 or idx >= map.oil_max.size():
		return -1.0
	var mx := map.oil_max[idx]
	return -1.0 if mx <= 0 else clampf(float(map.oil[idx]) / float(mx), 0.0, 1.0)


## Short tactical callsign label for a unit nameplate (forwarded to TacticalNameplates).
static func short_name_for(sim: Sim, entity: Entity) -> String:
	return TacticalNameplates.short_name_for(sim, entity)


## Compact tactical status badge string for a unit nameplate (forwarded to TacticalNameplates).
static func status_badge_for(sim: Sim, entity: Entity) -> String:
	return TacticalNameplates.status_badge_for(sim, entity)


## Collects active status descriptors for tests and headless verification.
static func collect_indicators(sim: Sim, viewer: int = -1) -> Dictionary:
	var unpowered: Array[int] = []
	var producing: Dictionary[int, float] = {}
	var idle_tankers: Array[int] = []
	var working_tankers: Array[int] = []
	var wells: Array[Dictionary] = []
	if sim == null:
		return {
			"unpowered": unpowered,
			"producing": producing,
			"idle_tankers": idle_tankers,
			"working_tankers": working_tankers,
			"wells": wells,
		}
	for e: Entity in sim.entities.values():
		if e.dead:
			continue
		if viewer >= 0 and not sim.fog.is_entity_visible(viewer, e, sim):
			continue
		if is_building_unpowered(sim, e):
			unpowered.append(e.id)
		var prod := building_production_ratio(sim, e)
		if prod >= 0.0:
			producing[e.id] = prod
		if e.def.is_harvester:
			if is_tanker_idle(e):
				idle_tankers.append(e.id)
			else:
				working_tankers.append(e.id)
	for idx: int in sim.map.oil_max.size():
		var ratio := well_fill_ratio(sim.map, idx)
		if ratio < 0.0:
			continue
		var cell := Vector2i(idx % sim.map.width, Fx.div(idx, sim.map.width))
		if viewer >= 0 and sim.fog.state_at(viewer, cell) == SimFog.UNSEEN:
			continue
		wells.append({"cell": cell, "ratio": ratio})
	return {
		"unpowered": unpowered,
		"producing": producing,
		"idle_tankers": idle_tankers,
		"working_tankers": working_tankers,
		"wells": wells,
	}


## Draws tactical lines, smoke-piercing unit nameplates, and economy status overlays.
static func draw(canvas: Control, game: Game, camera: Camera3D, time_sec: float) -> void:
	if game == null or not game.is_running() or camera == null:
		return
	var lbl_pol := OverlayPolicy.world_labels_alpha()
	var line_pol := OverlayPolicy.order_lines_alpha()
	var ui_alpha := Presentation.tactical_ui_alpha() * lbl_pol
	var pip_alpha := TacticalNameplates.pip_alpha() * lbl_pol
	var line_alpha := (
		Presentation.fade(Presentation.ORDER_LINE_FADE_START, Presentation.ORDER_LINE_FADE_END)
		* line_pol
	)
	if ui_alpha <= 0.01 and pip_alpha <= 0.01 and line_alpha <= 0.01:
		return
	var sim := game.sim
	var viewer := game.fog_viewer()
	var font := canvas.get_theme_default_font()
	var pulse := 0.55 + 0.45 * sin(time_sec * 5.2)
	var vp_rect := canvas.get_viewport_rect().grow(64.0)
	TacticalNameplates.draw(canvas, game, camera, vp_rect, font, ui_alpha, pip_alpha, line_alpha)
	RockCoverOverlay.draw(canvas, game, camera, vp_rect, ui_alpha)
	if ui_alpha <= 0.02:
		return
	_draw_wells(canvas, sim, viewer, camera, vp_rect, font, ui_alpha)
	for e: Entity in sim.entities.values():
		if e.dead or (not e.is_building() and not e.def.is_harvester):
			continue
		if viewer >= 0 and not sim.fog.is_entity_visible(viewer, e, sim):
			continue
		var world_p := WorldSpace.lerp_world(e.prev_pos, e.pos, game.alpha)
		world_p.y = ModelLibrary.height_of(e) + (1.8 if e.is_building() else 1.25)
		if camera.is_position_behind(world_p):
			continue
		var screen := camera.unproject_position(world_p)
		if not vp_rect.has_point(screen):
			continue
		if e.is_building():
			if is_building_unpowered(sim, e):
				_draw_unpowered_icon(canvas, screen + Vector2(0.0, -38.0), pulse * ui_alpha)
			var prod := building_production_ratio(sim, e)
			if prod >= 0.0:
				var low := sim.players[e.owner].low_power()
				_draw_production_bar(canvas, screen + Vector2(0.0, 26.0), prod, low, ui_alpha)
		elif ui_alpha > 0.25:
			if is_tanker_idle(e):
				_draw_idle_tanker(canvas, screen + Vector2(0.0, -44.0), font, pulse * ui_alpha)
			else:
				var fill := clampf(float(e.cargo) / float(Rules.HARVESTER_CAPACITY), 0.0, 1.0)
				var pumping := e.harvest_state == Entity.HarvestState.PUMPING
				_draw_working_tanker(canvas, screen + Vector2(0.0, 16.0), fill, pumping, ui_alpha)


## Draws a bordered health bar (used for buildings, or mobile units when nameplates are faded).
static func draw_health_bar(canvas: Control, screen: Vector2, entity: Entity) -> void:
	var ui_alpha := Presentation.tactical_ui_alpha() * OverlayPolicy.world_labels_alpha()
	# WHY: mobile unit nameplates already include a segmented HP bar at strategic zoom.
	if ui_alpha <= 0.02 or (not entity.is_building() and ui_alpha > 0.25):
		return
	var w := HP_BLDG_W if entity.is_building() else HP_UNIT_W
	var h := HP_BLDG_H if entity.is_building() else HP_UNIT_H
	if entity.def.category == EntityDef.Category.INFANTRY:
		w = HP_INF_W
		h = HP_INF_H
	var lift := lerpf(54.0, 28.0, Presentation.blend_t()) + (14.0 if entity.is_building() else 0.0)
	var top := screen - Vector2(w * 0.5, lift)
	var frac := clampf(float(entity.hp) / float(maxi(entity.def.max_hp, 1)), 0.0, 1.0)
	canvas.draw_rect(
		Rect2(top - Vector2(1.5, 1.5), Vector2(w + 3.0, h + 3.0)),
		Color(0.04, 0.05, 0.06, 0.92 * ui_alpha)
	)
	canvas.draw_rect(Rect2(top, Vector2(w, h)), Color(0.14, 0.15, 0.16, 0.88 * ui_alpha))
	var fill_col := TacticalNameplates._hp_color(frac, ui_alpha)
	var fill_w := w * frac
	if fill_w > 0.5:
		canvas.draw_rect(Rect2(top, Vector2(fill_w, h)), fill_col)
		canvas.draw_rect(Rect2(top, Vector2(fill_w, 1.5)), fill_col.lightened(0.28))
	if entity.def.max_hp >= 300:
		var segs := 4 if entity.is_building() else 3
		for s: int in range(1, segs):
			var sx := top.x + w * float(s) / float(segs)
			canvas.draw_line(
				Vector2(sx, top.y),
				Vector2(sx, top.y + h),
				Color(0.05, 0.06, 0.07, 0.55 * ui_alpha),
				1.0
			)


static func _well_cache(map: MapData) -> void:
	var mid := map.get_instance_id()
	if mid == _cached_map_id:
		return
	_cached_map_id = mid
	_cached_well_indices.clear()
	_cached_well_cells.clear()
	for idx: int in map.oil_max.size():
		if map.oil_max[idx] > 0:
			_cached_well_indices.append(idx)
			_cached_well_cells.append(Vector2i(idx % map.width, Fx.div(idx, map.width)))


static func _draw_wells(
	canvas: Control,
	sim: Sim,
	viewer: int,
	camera: Camera3D,
	vp_rect: Rect2,
	font: Font,
	alpha: float
) -> void:
	var map := sim.map
	_well_cache(map)
	var dry_labels: Array[Vector2] = []
	for i: int in _cached_well_indices.size():
		var idx := _cached_well_indices[i]
		var ratio := well_fill_ratio(map, idx)
		if ratio < 0.0:
			continue
		var cell := _cached_well_cells[i]
		if viewer >= 0 and sim.fog.state_at(viewer, cell) == SimFog.UNSEEN:
			continue
		var wp := WorldSpace.cell_center(cell) + Vector3(0.0, 0.2, 0.0)
		if camera.is_position_behind(wp):
			continue
		var sp := camera.unproject_position(wp)
		if not vp_rect.has_point(sp):
			continue
		var top := sp + Vector2(-WELL_BAR_W * 0.5, 16.0)
		canvas.draw_rect(
			Rect2(top - Vector2(1.0, 1.0), Vector2(WELL_BAR_W + 2.0, WELL_BAR_H + 2.0)),
			Color(0.05, 0.05, 0.05, 0.78 * alpha)
		)
		if ratio <= 0.0:
			canvas.draw_rect(
				Rect2(top, Vector2(WELL_BAR_W, WELL_BAR_H)), Color(0.24, 0.20, 0.19, alpha)
			)
			canvas.draw_rect(
				Rect2(top, Vector2(WELL_BAR_W, WELL_BAR_H)),
				Color(0.85, 0.30, 0.24, 0.85 * alpha),
				false,
				1.0
			)
			dry_labels.append(top + Vector2(6.0, WELL_BAR_H + 10.0))
		else:
			var fill_col := (
				Color(0.95, 0.72, 0.14, alpha) if ratio > 0.25 else Color(0.96, 0.38, 0.16, alpha)
			)
			canvas.draw_rect(Rect2(top, Vector2(WELL_BAR_W * ratio, WELL_BAR_H)), fill_col)
	for pos: Vector2 in dry_labels:
		canvas.draw_string(
			font,
			pos,
			"DRY",
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			10,
			Color(0.95, 0.42, 0.34, 0.96 * alpha)
		)


static func _draw_unpowered_icon(canvas: Control, center: Vector2, pulse: float) -> void:
	canvas.draw_circle(center, 12.0, Color(0.08, 0.07, 0.05, 0.88 * clampf(pulse, 0.0, 1.0)))
	canvas.draw_arc(center, 12.0, 0.0, TAU, 16, Color(1.0, 0.82, 0.12, pulse), 2.0, true)
	var bolt := PackedVector2Array(
		[
			center + Vector2(2.0, -7.5),
			center + Vector2(-4.5, 1.0),
			center + Vector2(0.0, 1.0),
			center + Vector2(-2.0, 7.5),
			center + Vector2(4.5, -1.0),
			center + Vector2(0.0, -1.0),
		]
	)
	canvas.draw_colored_polygon(bolt, Color(1.0, 0.88, 0.16, pulse))


static func _draw_production_bar(
	canvas: Control, center: Vector2, ratio: float, low_power: bool, alpha: float
) -> void:
	var top := center - Vector2(PROD_BAR_W * 0.5, PROD_BAR_H * 0.5)
	canvas.draw_rect(
		Rect2(top - Vector2(1.5, 1.5), Vector2(PROD_BAR_W + 3.0, PROD_BAR_H + 3.0)),
		Color(0.04, 0.06, 0.08, 0.86 * alpha)
	)
	canvas.draw_rect(
		Rect2(top, Vector2(PROD_BAR_W, PROD_BAR_H)), Color(0.16, 0.20, 0.24, 0.9 * alpha)
	)
	var fill := Color(0.95, 0.70, 0.18, alpha) if low_power else Color(0.24, 0.86, 1.0, alpha)
	canvas.draw_rect(Rect2(top, Vector2(PROD_BAR_W * clampf(ratio, 0.0, 1.0), PROD_BAR_H)), fill)


static func _draw_idle_tanker(canvas: Control, center: Vector2, font: Font, pulse: float) -> void:
	var rect := Rect2(center - Vector2(17.0, 8.0), Vector2(34.0, 15.0))
	canvas.draw_rect(rect, Color(0.08, 0.06, 0.04, 0.86 * clampf(pulse, 0.0, 1.0)))
	canvas.draw_rect(rect, Color(1.0, 0.74, 0.16, pulse), false, 1.5)
	canvas.draw_string(
		font,
		rect.position + Vector2(5.0, 11.5),
		"IDLE",
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		10,
		Color(1.0, 0.84, 0.22, pulse)
	)


static func _draw_working_tanker(
	canvas: Control, center: Vector2, cargo_fill: float, pumping: bool, alpha: float
) -> void:
	var top := center - Vector2(CARGO_BAR_W * 0.5, CARGO_BAR_H * 0.5)
	canvas.draw_rect(
		Rect2(top - Vector2(1.0, 1.0), Vector2(CARGO_BAR_W + 2.0, CARGO_BAR_H + 2.0)),
		Color(0.05, 0.05, 0.05, 0.8 * alpha)
	)
	canvas.draw_rect(Rect2(top, Vector2(CARGO_BAR_W, CARGO_BAR_H)), Color(0.18, 0.17, 0.14, alpha))
	var col := Color(0.98, 0.78, 0.18, alpha) if not pumping else Color(0.36, 0.96, 0.44, alpha)
	canvas.draw_rect(Rect2(top, Vector2(CARGO_BAR_W * cargo_fill, CARGO_BAR_H)), col)
	canvas.draw_circle(top + Vector2(-5.0, CARGO_BAR_H * 0.5), 3.0, col)


static func _primary_producer(sim: Sim, player_id: int, def_id: String) -> int:
	for b: Entity in sim.buildings_of(player_id):
		if b.def.id == def_id:
			return b.id
	return -1
