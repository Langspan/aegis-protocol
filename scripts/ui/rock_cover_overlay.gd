## Screen-space shield/cover pip and selection-panel tooltip line for ground units
## taking rock cover against an active direct-fire attacker. Pure view helper.
class_name RockCoverOverlay
extends RefCounted

const SHIELD_FILL := Color(0.06, 0.16, 0.14)
const SHIELD_BORDER := Color(0.32, 0.96, 0.74)
const SHIELD_INNER := Color(0.68, 1.0, 0.88)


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


## Collects visible entity ids currently receiving rock cover against an active attacker.
static func collect_covered_units(sim: Sim, viewer: int = -1) -> Array[int]:
	var out: Array[int] = []
	if sim == null:
		return out
	for e: Entity in sim.entities.values():
		if e.dead or not SimCover.can_take_cover(e):
			continue
		if viewer >= 0 and not sim.fog.is_entity_visible(viewer, e, sim):
			continue
		if SimCover.is_in_cover_vs_attackers(sim, e):
			out.append(e.id)
	return out


## Draws a small smoke-piercing shield pip beside every visible unit actively in rock cover.
static func draw(
	canvas: Control, game: Game, camera: Camera3D, vp_rect: Rect2, alpha: float
) -> void:
	if alpha <= 0.04 or game == null or not game.is_running() or camera == null:
		return
	var sim := game.sim
	var viewer := game.fog_viewer()
	for e: Entity in sim.entities.values():
		if e.dead or not SimCover.can_take_cover(e):
			continue
		if viewer >= 0 and not sim.fog.is_entity_visible(viewer, e, sim):
			continue
		if not SimCover.is_in_cover_vs_attackers(sim, e):
			continue
		var world_p := WorldSpace.lerp_world(e.prev_pos, e.pos, game.alpha)
		world_p.y = ModelLibrary.height_of(e) + 0.55
		if camera.is_position_behind(world_p):
			continue
		var screen := camera.unproject_position(world_p)
		if not vp_rect.has_point(screen):
			continue
		_draw_shield_pip(canvas, screen + Vector2(18.0, -8.0), alpha)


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
