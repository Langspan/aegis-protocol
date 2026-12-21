## Smoke-piercing tactical unit/squad nameplates (drawn in 2D above all 3D smoke/dust/VFX)
## plus prioritized move/target lines. Uses NameplateLayout for non-overlapping placement,
## accessible non-hue ally/enemy/neutral shapes, and batched primitive passes for >= 60 fps.
class_name TacticalNameplates
extends RefCounted

const PLATE_W := NameplateLayout.PLATE_W
const PLATE_H := NameplateLayout.PLATE_H
const PLATE_ICON_W := 17.0
const TEAM_US := Color(0.24, 0.62, 1.0)
const TEAM_RU := Color(0.95, 0.26, 0.20)
const TEAM_NEUTRAL := Color(0.92, 0.80, 0.30)
const MOVE_SEL_COL := Color(0.76, 0.94, 1.0, 0.62)
const MOVE_BG_COL := Color(0.84, 0.88, 0.94, 0.16)
const TARGET_SEL_COL := Color(1.0, 0.28, 0.20, 0.64)


static func pip_alpha(zt: float = -1.0) -> float:
	var z := Presentation.zoom_t() if zt < 0.0 else clampf(zt, 0.0, 1.0)
	if z <= Presentation.NAMEPLATE_PIP_ZT or z >= Presentation.UI_FADE_END:
		return 0.0
	var f_in := smoothstep(Presentation.NAMEPLATE_PIP_ZT, Presentation.UI_FADE_START, z)
	var f_out := 1.0 - smoothstep(Presentation.UI_FADE_START, Presentation.UI_FADE_END, z)
	return f_in * f_out * 0.72


static func short_name_for(sim: Sim, entity: Entity) -> String:
	return NameplateLayout.short_name_for(sim, entity)


static func status_badge_for(sim: Sim, entity: Entity) -> String:
	return NameplateLayout.status_badge_for(sim, entity)


static func team_color(owner_id: int) -> Color:
	return TEAM_US if owner_id == 0 else (TEAM_RU if owner_id == 1 else TEAM_NEUTRAL)


## Computes non-overlapping tactical plate layout (used by live draw, tools, and tests).
static func layout_plates(
	sim: Sim,
	alpha: float,
	viewer: int,
	camera: Camera3D,
	vp_rect: Rect2,
	sel_lookup: Dictionary,
	hovered_id: int = -1
) -> Array[Dictionary]:
	return NameplateLayout.compute(
		sim,
		alpha,
		viewer,
		camera,
		vp_rect,
		sel_lookup,
		hovered_id,
		OverlayPolicy.is_commander_capture()
	)


static func draw(
	canvas: Control,
	game: Game,
	camera: Camera3D,
	vp_rect: Rect2,
	font: Font,
	ui_alpha: float,
	pip_a: float,
	line_alpha: float
) -> void:
	var sim := game.sim
	var viewer := game.fog_viewer()
	var sel_lookup := _selected_lookup(canvas)
	var raw_hov: Variant = canvas.get("hovered_id")
	var hovered_id := int(raw_hov) if raw_hov is int else -1
	if line_alpha > 0.02:
		_draw_tactical_lines(canvas, game, sim, viewer, camera, vp_rect, sel_lookup, line_alpha)
	if ui_alpha <= 0.04 and pip_a <= 0.04:
		return
	var entries := layout_plates(sim, game.alpha, viewer, camera, vp_rect, sel_lookup, hovered_id)
	if entries.is_empty():
		return
	if ui_alpha > 0.04:
		_draw_batched_plates(canvas, sim, game.local_player, entries, font, ui_alpha)
	elif pip_a > 0.04:
		_draw_batched_pips(canvas, entries, pip_a)


static func _draw_batched_plates(
	canvas: Control, sim: Sim, local: int, entries: Array[Dictionary], font: Font, alpha: float
) -> void:
	var bar_w := PLATE_W - PLATE_ICON_W - 6.0
	var sep_col := Color(0.03, 0.04, 0.06, 0.78 * alpha)
	# WHY: Pass 1 batches solid fills and leader ticks for displaced plates.
	for item: Dictionary in entries:
		var a := alpha * float(item["fade"])
		var top: Vector2 = item["top"]
		var w := float(item["w"])
		var h := float(item["h"])
		var team: Color = item["team"]
		var frac := float(item["frac"])
		var full := bool(item["full"])
		var bg_col := Color(0.04, 0.06, 0.08, 0.90 * a)
		if not full:
			canvas.draw_rect(Rect2(top - Vector2.ONE, Vector2(w + 2.0, h + 2.0)), bg_col)
			canvas.draw_rect(Rect2(top, Vector2(w, h)), Color(0.12, 0.14, 0.17, 0.92 * a))
			var fill_x := top.x + 8.0
			var fill_w := w - 9.0
			if fill_w * frac > 0.5:
				canvas.draw_rect(
					Rect2(Vector2(fill_x, top.y + 1.5), Vector2(fill_w * frac, h - 3.0)),
					_hp_color(frac, a)
				)
			continue
		var screen: Vector2 = item["screen"]
		var anchor_top := Vector2(top.x + w * 0.5, top.y + h)
		if anchor_top.distance_to(screen) > 26.0:
			canvas.draw_line(
				anchor_top,
				screen - Vector2(0.0, 8.0),
				Color(team.r, team.g, team.b, 0.42 * a),
				1.0,
				true
			)
		var bar_top := Vector2(top.x + PLATE_ICON_W + 4.0, top.y + 13.5)
		item["bar_top"] = bar_top
		canvas.draw_rect(
			Rect2(top - Vector2.ONE, Vector2(w + 2.0, h + 2.0)), Color(0.02, 0.03, 0.04, 0.72 * a)
		)
		canvas.draw_rect(Rect2(top, Vector2(w, h)), bg_col)
		canvas.draw_rect(
			Rect2(top, Vector2(PLATE_ICON_W, h)),
			Color(team.r * 0.78, team.g * 0.78, team.b * 0.78, 0.95 * a)
		)
		canvas.draw_rect(Rect2(bar_top, Vector2(bar_w, 4.5)), Color(0.14, 0.16, 0.19, 0.92 * a))
		if bar_w * frac > 0.5:
			canvas.draw_rect(Rect2(bar_top, Vector2(bar_w * frac, 4.5)), _hp_color(frac, a))
		if str(item["badge"]) != "":
			var bx := top.x + w - NameplateLayout.BADGE_EXTRA_W + 2.0
			var b_rect := Rect2(Vector2(bx, top.y + 3.0), Vector2(26.0, 14.0))
			item["b_rect"] = b_rect
			canvas.draw_rect(b_rect, Color(0.08, 0.10, 0.13, 0.92 * a))

	# WHY: Pass 2 batches compact ally rects then compact diamonds before full plates for 2D batching.
	var compact_other: Array[Dictionary] = []
	for item: Dictionary in entries:
		if bool(item["full"]):
			continue
		if (item["e"] as Entity).owner == local:
			var c: Vector2 = (item["top"] as Vector2) + Vector2(4.0, float(item["h"]) * 0.5)
			var tcol: Color = item["team"]
			var col := Color(tcol.r, tcol.g, tcol.b, 0.96 * alpha * float(item["fade"]))
			canvas.draw_rect(Rect2(c - Vector2(2.5, 2.5), Vector2(5.0, 5.0)), col)
		else:
			compact_other.append(item)
	for item: Dictionary in compact_other:
		var c: Vector2 = (item["top"] as Vector2) + Vector2(4.0, float(item["h"]) * 0.5)
		var tcol: Color = item["team"]
		var col := Color(tcol.r, tcol.g, tcol.b, 0.96 * alpha * float(item["fade"]))
		if (item["e"] as Entity).owner >= 0:
			var pts := PackedVector2Array(
				[
					c + Vector2(0, -3.2),
					c + Vector2(3.2, 0),
					c + Vector2(0, 3.2),
					c + Vector2(-3.2, 0)
				]
			)
			canvas.draw_colored_polygon(pts, col)
		else:
			canvas.draw_arc(c, 2.6, 0.0, TAU, 10, col, 1.3, true)
	for item: Dictionary in entries:
		if not bool(item["full"]):
			continue
		var a := alpha * float(item["fade"])
		var e: Entity = item["e"]
		var top: Vector2 = item["top"]
		var sz := Vector2(float(item["w"]), float(item["h"]))
		var team: Color = item["team"]
		var sel := bool(item["sel"])
		var tgt := bool(item["target"])
		var border := (
			Color(0.36, 0.98, 0.54, 0.98 * a)
			if sel
			else (
				Color(1.0, 0.42, 0.22, 0.98 * a) if tgt else Color(team.r, team.g, team.b, 0.88 * a)
			)
		)
		canvas.draw_rect(Rect2(top, sz), border, false, 1.6 if sel or tgt else 1.1)
		_draw_faction_edge_cue(
			canvas, Rect2(top, sz), e.owner == local, e.owner >= 0 and e.owner != local, tgt, border
		)
		var bar_top: Vector2 = item["bar_top"]
		var segs := 4 if e.def.max_hp >= 400 else 3
		for s: int in range(1, segs):
			var sx := bar_top.x + bar_w * float(s) / float(segs)
			canvas.draw_line(Vector2(sx, bar_top.y), Vector2(sx, bar_top.y + 4.5), sep_col, 1.0)
		_draw_unit_icon(canvas, e, top + Vector2(PLATE_ICON_W * 0.5, sz.y * 0.5), a)
		if str(item["badge"]) != "":
			var b_col := _badge_color(str(item["badge"]), a)
			item["b_col"] = b_col
			canvas.draw_rect(item["b_rect"] as Rect2, b_col, false, 1.0)

	# WHY: Pass 3 draws all callsigns and badges together so the font atlas stays bound in one batch.
	for item: Dictionary in entries:
		if not bool(item["full"]):
			continue
		var a := alpha * float(item["fade"])
		var top: Vector2 = item["top"]
		var cnt := int(item["group_count"])
		var label := short_name_for(sim, item["e"] as Entity)
		if cnt > 1:
			label = "%s x%d" % [label, cnt]
		canvas.draw_string(
			font,
			Vector2(top.x + PLATE_ICON_W + 4.0, top.y + 10.5),
			label,
			HORIZONTAL_ALIGNMENT_LEFT,
			int(float(item["w"]) - PLATE_ICON_W - 4.0),
			9,
			Color(0.97, 0.98, 1.0, 0.98 * a)
		)
		var badge := str(item["badge"])
		if badge != "":
			canvas.draw_string(
				font,
				(item["b_rect"] as Rect2).position + Vector2(2.0, 10.5),
				badge,
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				8,
				item["b_col"] as Color
			)


## Non-hue shape cues: ally square corner brackets, enemy warning diamond notch, target reticle.
static func _draw_faction_edge_cue(
	canvas: Control, rect: Rect2, is_ally: bool, is_enemy: bool, is_target: bool, col: Color
) -> void:
	if is_enemy:
		var m := Vector2(rect.position.x - 3.5, rect.position.y + rect.size.y * 0.5)
		var tri := PackedVector2Array(
			[m + Vector2(-3.5, 0.0), m + Vector2(2.0, -4.0), m + Vector2(2.0, 4.0)]
		)
		canvas.draw_colored_polygon(tri, col)
	elif is_ally:
		var x0 := rect.position.x - 2.5
		canvas.draw_line(
			Vector2(x0, rect.position.y + 2.0), Vector2(x0, rect.end.y - 2.0), col, 1.6
		)
	if is_target:
		var cy := rect.position.y + rect.size.y * 0.5
		var rx := rect.end.x + 2.5
		canvas.draw_line(Vector2(rx, cy - 4.0), Vector2(rx + 4.0, cy), col, 1.6, true)
		canvas.draw_line(Vector2(rx + 4.0, cy), Vector2(rx, cy + 4.0), col, 1.6, true)


static func _draw_batched_pips(canvas: Control, entries: Array[Dictionary], alpha: float) -> void:
	for item: Dictionary in entries:
		var team: Color = item["team"]
		var c: Vector2 = (item["screen"] as Vector2) - Vector2(0.0, 20.0)
		var r := 4.0 if bool(item["sel"]) else 3.0
		var pts := PackedVector2Array(
			[c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0)]
		)
		canvas.draw_colored_polygon(pts, Color(team.r, team.g, team.b, alpha))


static func _draw_tactical_lines(
	canvas: Control,
	game: Game,
	sim: Sim,
	viewer: int,
	camera: Camera3D,
	vp_rect: Rect2,
	sel_lookup: Dictionary,
	alpha: float
) -> void:
	var cmd_only := OverlayPolicy.is_commander_capture()
	var m_sel := Color(MOVE_SEL_COL.r, MOVE_SEL_COL.g, MOVE_SEL_COL.b, MOVE_SEL_COL.a * alpha)
	var m_bg := Color(MOVE_BG_COL.r, MOVE_BG_COL.g, MOVE_BG_COL.b, MOVE_BG_COL.a * alpha)
	var t_sel := Color(
		TARGET_SEL_COL.r, TARGET_SEL_COL.g, TARGET_SEL_COL.b, TARGET_SEL_COL.a * alpha
	)
	var drawn_targets := {}
	for e: Entity in sim.entities.values():
		if e.dead or e.is_building() or e.owner != game.local_player:
			continue
		if viewer >= 0 and not sim.fog.is_entity_visible(viewer, e, sim):
			continue
		var is_sel := sel_lookup.has(e.id)
		if cmd_only and not is_sel:
			continue
		var from_w := WorldSpace.lerp_world(e.prev_pos, e.pos, game.alpha)
		from_w.y = ModelLibrary.height_of(e) + 0.35
		if camera.is_position_behind(from_w):
			continue
		var from_s := camera.unproject_position(from_w)
		if not vp_rect.has_point(from_s):
			continue
		if (
			(e.order == Entity.Order.MOVE or e.order == Entity.Order.ATTACK_MOVE)
			and e.goal != Vector2i.ZERO
		):
			var to_w := WorldSpace.cell_center(e.goal) + Vector3(0.0, 0.25, 0.0)
			if not camera.is_position_behind(to_w):
				var to_s := camera.unproject_position(to_w)
				if from_s.distance_to(to_s) > 12.0:
					var col := m_sel if is_sel else m_bg
					canvas.draw_line(from_s, to_s, col, 1.35 if is_sel else 0.9, true)
					if is_sel:
						canvas.draw_arc(to_s, 3.6, 0.0, TAU, 10, col, 1.2, true)
		if not is_sel:
			continue
		# WHY: show active target lines only for selected units so spiderwebs never fight tracers.
		var tid := _active_target_id(e)
		if tid >= 0 and not drawn_targets.has(tid):
			var tgt := sim.get_entity(tid)
			if tgt != null and not tgt.dead:
				if viewer >= 0 and not sim.fog.is_entity_visible(viewer, tgt, sim):
					continue
				var tgt_w := WorldSpace.lerp_world(tgt.prev_pos, tgt.pos, game.alpha)
				tgt_w.y = ModelLibrary.height_of(tgt) + 0.55
				if not camera.is_position_behind(tgt_w):
					var tgt_s := camera.unproject_position(tgt_w)
					if from_s.distance_to(tgt_s) > 10.0:
						drawn_targets[tid] = true
						canvas.draw_line(from_s, tgt_s, t_sel, 1.35, true)
						canvas.draw_arc(tgt_s, 4.8, 0.0, TAU, 12, t_sel, 1.3, true)


static func _draw_unit_icon(canvas: Control, entity: Entity, c: Vector2, alpha: float) -> void:
	var fg := Color(0.96, 0.98, 1.0, 0.96 * alpha)
	var id := entity.def.id
	if entity.def.is_heli():
		canvas.draw_line(c + Vector2(-5, -3), c + Vector2(5, -3), fg, 1.5, true)
		canvas.draw_line(c + Vector2(0, -3), c + Vector2(0, 0), fg, 1.2, true)
		if entity.def.carry_capacity > 0:
			canvas.draw_rect(Rect2(c + Vector2(-4, 0), Vector2(8, 4)), fg)
		else:
			canvas.draw_colored_polygon(
				PackedVector2Array([c + Vector2(-5, 3), c + Vector2(0, -1), c + Vector2(5, 3)]), fg
			)
	elif entity.def.is_air():
		var pts := PackedVector2Array(
			[c + Vector2(0, -5), c + Vector2(5, 4), c + Vector2(0, 2), c + Vector2(-5, 4)]
		)
		canvas.draw_colored_polygon(pts, fg)
	elif entity.def.category == EntityDef.Category.INFANTRY:
		if id == "rocket_soldier" or id == "aa_soldier":
			var v := PackedVector2Array([c + Vector2(-4, 3), c + Vector2(0, -4), c + Vector2(4, 3)])
			canvas.draw_polyline(v, fg, 1.6, true)
			canvas.draw_line(c + Vector2(0, -4), c + Vector2(0, 4), fg, 1.3, true)
		else:
			canvas.draw_line(c + Vector2(-4, -3), c + Vector2(4, 3), fg, 1.5, true)
			canvas.draw_line(c + Vector2(4, -3), c + Vector2(-4, 3), fg, 1.5, true)
	elif id == "abrams" or id == "t90m":
		canvas.draw_rect(Rect2(c + Vector2(-5, -2), Vector2(10, 5)), fg, false, 1.5)
		canvas.draw_line(c + Vector2(0, 0), c + Vector2(6, -3), fg, 1.6, true)
	elif id == "pantsir" or id == "mshorad":
		canvas.draw_arc(c + Vector2(0, 3), 5.0, PI * 1.15, PI * 1.85, 8, fg, 1.5, true)
		canvas.draw_circle(c + Vector2(0, 3), 1.6, fg)
	elif id == "rocket_artillery" or id == "howitzer" or id == "tos1":
		canvas.draw_circle(c, 2.6, fg)
		canvas.draw_line(c + Vector2(-4, 4), c + Vector2(4, 4), fg, 1.4, true)
	else:
		canvas.draw_rect(Rect2(c + Vector2(-4, -3), Vector2(8, 6)), fg, false, 1.3)
		canvas.draw_circle(c, 1.4, fg)


static func _active_target_id(e: Entity) -> int:
	if e.order == Entity.Order.ATTACK and e.target_id >= 0:
		return e.target_id
	for ws: WeaponState in e.weapon_states:
		if ws.target_id >= 0:
			return ws.target_id
	return -1


static func _selected_lookup(canvas: Control) -> Dictionary:
	var out := {}
	var raw: Variant = canvas.get("selected")
	if raw is Array:
		for id_val: Variant in raw as Array:
			out[int(id_val)] = true
	return out


static func _badge_color(badge: String, alpha: float) -> Color:
	var warn := badge == "DROP" or badge == "PIN" or badge == "IDLE"
	return Color(0.96, 0.68, 0.16, 0.92 * alpha) if warn else Color(0.28, 0.84, 0.96, 0.90 * alpha)


static func _hp_color(frac: float, alpha: float) -> Color:
	var c := Color(0.20, 0.88, 0.35) if frac > 0.55 else Color(0.95, 0.77, 0.16)
	if frac <= 0.25:
		c = Color(0.93, 0.21, 0.17)
	return Color(c.r, c.g, c.b, 0.95 * alpha)
