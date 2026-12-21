## Screen-space shield/cover pip and selection-panel tooltip line for ground units
## taking rock cover against an active direct-fire attacker. Pure view helper.
class_name RockCoverOverlay
extends RefCounted

const SHIELD_FILL := Color(0.06, 0.16, 0.14)
const SHIELD_BORDER := Color(0.32, 0.96, 0.74)
const SHIELD_INNER := Color(0.68, 1.0, 0.88)

static var _cache_sim_id := 0
static var _cache_tick := -1
static var _cache_viewer := -99
static var _cache_ids: Array[int] = []


## Returns a concise COVER tooltip line for the selection panel, or "" if not in/near rock cover.
static func cover_tooltip_line(sim: Sim, entity: Entity) -> String:
	if sim == null or sim.map == null or not SimCover.can_take_cover(entity):
		return ""
	var reduction := 100 - SimCover.cover_damage_percent(entity)
	if SimCover.is_in_cover_vs_attackers(sim, entity):
		return "COVER: Active rock cover (-%d%% direct-fire dmg)" % reduction
	if SimCover.has_adjacent_rock_cover(sim.map, entity):
		return "COVER: Rock cover ready (-%d%% vs direct fire across rock)" % reduction
	return ""


## Returns `[label, bg_color, border_color]` for the selection panel status pill, or empty.
static func cover_badge_spec(sim: Sim, entity: Entity) -> Array:
	if sim == null or sim.map == null or not SimCover.can_take_cover(entity):
		return []
	if SimCover.is_in_cover_vs_attackers(sim, entity):
		return ["COVER", Color(0.06, 0.22, 0.18), SHIELD_BORDER]
	if SimCover.has_adjacent_rock_cover(sim.map, entity):
		return ["COVER READY", Color(0.08, 0.18, 0.16), Color(0.52, 0.84, 0.74)]
	return []


## Collects visible entity ids currently receiving rock cover against an active attacker (O(N)).
static func collect_covered_units(sim: Sim, viewer: int = -1) -> Array[int]:
	var out: Array[int] = []
	if sim == null or sim.map == null:
		return out
	var covered: Dictionary[int, bool] = {}
	var map := sim.map
	# WHY: scan active shooters once (O(N)) instead of checking every unit against every shooter.
	for shooter: Entity in sim.entities.values():
		if shooter.dead or shooter.def.is_air():
			continue
		var s_cell := shooter.center_cell()
		var w_limit := mini(shooter.def.weapons.size(), shooter.weapon_states.size())
		for i: int in w_limit:
			var tid := shooter.weapon_states[i].target_id
			if tid < 0 or covered.has(tid):
				continue
			if not SimCover.is_direct_fire(shooter, shooter.def.weapons[i]):
				continue
			_check_cover_pair(sim, map, viewer, shooter, s_cell, tid, covered, out)
		if shooter.order == Entity.Order.ATTACK and shooter.target_id >= 0:
			var ord_tid := shooter.target_id
			if not covered.has(ord_tid) and _has_any_direct_weapon(shooter):
				_check_cover_pair(sim, map, viewer, shooter, s_cell, ord_tid, covered, out)
	return out


## Draws a small smoke-piercing shield pip beside every visible unit actively in rock cover.
static func draw(
	canvas: Control, game: Game, camera: Camera3D, vp_rect: Rect2, alpha: float
) -> void:
	if alpha <= 0.04 or game == null or not game.is_running() or camera == null:
		return
	var sim := game.sim
	var viewer := game.fog_viewer()
	var sim_id := sim.get_instance_id()
	if sim_id != _cache_sim_id or sim.tick != _cache_tick or viewer != _cache_viewer:
		_cache_sim_id = sim_id
		_cache_tick = sim.tick
		_cache_viewer = viewer
		_cache_ids = collect_covered_units(sim, viewer)
	for id: int in _cache_ids:
		var e := sim.get_entity(id)
		if e == null or e.dead:
			continue
		var world_p := WorldSpace.lerp_world(e.prev_pos, e.pos, game.alpha)
		world_p.y = ModelLibrary.height_of(e) + 0.55
		if camera.is_position_behind(world_p):
			continue
		var screen := camera.unproject_position(world_p)
		if not vp_rect.has_point(screen):
			continue
		_draw_shield_pip(canvas, screen + Vector2(18.0, -8.0), alpha)


static func _check_cover_pair(
	sim: Sim,
	map: MapData,
	viewer: int,
	shooter: Entity,
	s_cell: Vector2i,
	target_id: int,
	covered: Dictionary[int, bool],
	out: Array[int]
) -> void:
	var target := sim.get_entity(target_id)
	if not SimCover.can_take_cover(target) or not sim.are_enemies(shooter.owner, target.owner):
		return
	if viewer >= 0 and not sim.fog.is_entity_visible(viewer, target, sim):
		return
	if SimCover.has_rock_cover_from(map, s_cell, target.center_cell()):
		covered[target_id] = true
		out.append(target_id)


static func _has_any_direct_weapon(shooter: Entity) -> bool:
	for w: WeaponDef in shooter.def.weapons:
		if SimCover.is_direct_fire(shooter, w):
			return true
	return false


static func _draw_shield_pip(canvas: Control, center: Vector2, alpha: float) -> void:
	var pts := PackedVector2Array(
		[
			center + Vector2(0.0, -7.5),
			center + Vector2(6.0, -4.5),
			center + Vector2(5.2, 2.0),
			center + Vector2(0.0, 7.5),
			center + Vector2(-5.2, 2.0),
			center + Vector2(-6.0, -4.5),
		]
	)
	var outline := PackedVector2Array(
		[
			pts[0],
			pts[1],
			pts[2],
			pts[3],
			pts[4],
			pts[5],
			pts[0],
		]
	)
	var fill := Color(SHIELD_FILL.r, SHIELD_FILL.g, SHIELD_FILL.b, 0.92 * alpha)
	var border := Color(SHIELD_BORDER.r, SHIELD_BORDER.g, SHIELD_BORDER.b, 0.98 * alpha)
	var inner := Color(SHIELD_INNER.r, SHIELD_INNER.g, SHIELD_INNER.b, 0.90 * alpha)
	canvas.draw_colored_polygon(pts, fill)
	canvas.draw_polyline(outline, border, 1.6, true)
	canvas.draw_line(center + Vector2(0.0, -4.0), center + Vector2(0.0, 4.0), inner, 1.2, true)
	canvas.draw_line(center + Vector2(-3.0, -1.5), center + Vector2(3.0, -1.5), inner, 1.2, true)
