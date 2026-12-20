## Smoke-piercing tactical unit/squad nameplates (drawn in 2D above all 3D smoke/dust/VFX)
## plus faint grey/white move order lines and thin bright red targeting/LOS lines.
## Uses batched primitive passes (solid fills -> lines/icons -> text) so 200-unit battles stay
## well within 60 fps draw-call budgets. Driven by Presentation.zoom_t().
class_name TacticalNameplates
extends RefCounted

const PLATE_W := 82.0
const PLATE_H := 24.0
const PLATE_ICON_W := 18.0
const MAX_FULL_PLATES := 48
const TEAM_US := Color(0.22, 0.58, 1.0)
const TEAM_RU := Color(0.92, 0.24, 0.20)
const TEAM_NEUTRAL := Color(0.86, 0.78, 0.36)
const MOVE_LINE_COL := Color(0.88, 0.91, 0.95, 0.44)
const TARGET_LINE_COL := Color(1.0, 0.24, 0.20, 0.68)

const SHORT_NAMES := {
	"abrams": "M1A2",
	"t90m": "T-90M",
	"pantsir": "PANTSIR",
	"mshorad": "M-SHORAD",
	"sniper": "SNIPER",
	"delta": "DELTA",
	"spetsnaz": "SPETSNAZ",
	"rocket_artillery": "HIMARS",
	"howitzer": "MSTA-S",
	"tos1": "TOS-1A",
	"ew_truck": "KRASUKHA",
	"f35": "F-35A",
	"su34": "SU-34",
	"reaper": "REAPER",
	"geran": "GERAN-2",
	"b2": "B-2",
	"tanker": "TANKER",
	"mcv": "MCV",
}
const FACTION_SHORT_NAMES := {
	"transport_heli": ["UH-60", "MI-8"],
	"attack_heli": ["APACHE", "KA-52"],
	"ifv": ["BRADLEY", "BMP-3"],
	"scout_car": ["JLTV", "TIGR-M"],
	"rifleman": ["RIFLE SQD", "MTR RIFLE"],
	"rocket_soldier": ["JAVELIN", "KORNET"],
	"aa_soldier": ["STINGER", "IGLA AA"],
	"engineer": ["ENGINEER", "SAPPER"],
}


static func pip_alpha(zt: float = -1.0) -> float:
	var z := Presentation.zoom_t() if zt < 0.0 else clampf(zt, 0.0, 1.0)
	if z <= Presentation.NAMEPLATE_PIP_ZT or z >= Presentation.UI_FADE_END:
		return 0.0
	var f_in := smoothstep(Presentation.NAMEPLATE_PIP_ZT, Presentation.UI_FADE_START, z)
	var f_out := 1.0 - smoothstep(Presentation.UI_FADE_START, Presentation.UI_FADE_END, z)
	return f_in * f_out * 0.72


static func short_name_for(sim: Sim, entity: Entity) -> String:
	var faction := ""
	if sim != null and entity.owner >= 0 and entity.owner < sim.players.size():
		faction = sim.players[entity.owner].faction
	var id := entity.def.id
	var base := Rules.base_faction_of(faction)
	if FACTION_SHORT_NAMES.has(id) and (base == "usa" or base == "russia"):
		return str((FACTION_SHORT_NAMES[id] as Array)[1 if base == "russia" else 0])
	if SHORT_NAMES.has(id):
		return str(SHORT_NAMES[id])
	return entity.def.name_for(faction).to_upper().substr(0, 9)


static func status_badge_for(sim: Sim, entity: Entity) -> String:
	var drop_p := SimTransport.drop_phase(sim, entity.id)
	var badge := ""
	if drop_p == SimTransport.Phase.APPROACH or drop_p == SimTransport.Phase.HOVER_DROP:
		badge = "DROP"
	elif drop_p == SimTransport.Phase.LIFTOFF_RETURN:
		badge = "RTB"
	elif not entity.passengers.is_empty():
		badge = "CARGO"
	elif entity.is_suppressed():
		badge = "PIN"
	elif entity.jammed_ticks > 0:
		badge = "JAM"
	elif entity.def.max_ammo > 0 and entity.ammo <= 0:
		badge = "REARM"
	elif entity.def.is_harvester and StatusOverlay.is_tanker_idle(entity):
		badge = "IDLE"
	return badge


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
	if line_alpha > 0.02:
		_draw_tactical_lines(canvas, game, sim, viewer, camera, vp_rect, line_alpha)
	if ui_alpha <= 0.04 and pip_a <= 0.04:
		return
	var entries := _collect_visible(sim, game.alpha, viewer, camera, vp_rect, sel_lookup)
	if entries.is_empty():
		return
	if ui_alpha > 0.04:
		_draw_batched_plates(canvas, sim, entries, font, ui_alpha)
	elif pip_a > 0.04:
		_draw_batched_pips(canvas, entries, pip_a)


static func _collect_visible(
	sim: Sim, alpha: float, viewer: int, camera: Camera3D, vp_rect: Rect2, sel_lookup: Dictionary
) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for e: Entity in sim.entities.values():
		if e.dead or e.is_building():
			continue
		if viewer >= 0 and not sim.fog.is_entity_visible(viewer, e, sim):
			continue
		var world_p := WorldSpace.lerp_world(e.prev_pos, e.pos, alpha)
		world_p.y = ModelLibrary.height_of(e) + 1.25
		if camera.is_position_behind(world_p):
			continue
		var screen := camera.unproject_position(world_p)
		if not vp_rect.has_point(screen):
			continue
		var is_sel := sel_lookup.has(e.id)
		var badge := status_badge_for(sim, e)
		var prio := (
			4
			if is_sel
			else (3 if e.def.is_air() or badge != "" else (2 if e.hp < e.def.max_hp else 1))
		)
		var w := PLATE_W + (32.0 if badge != "" else 0.0)
		var lift := 32.0 if e.def.is_air() else 26.0
		var top := Vector2(roundf(screen.x - w * 0.5), roundf(screen.y - lift - PLATE_H))
		var item := {
			"e": e,
			"screen": screen,
			"top": top,
			"w": w,
			"sel": is_sel,
			"badge": badge,
			"prio": prio,
			"team": _team_color(e.owner),
			"frac": clampf(float(e.hp) / float(maxi(e.def.max_hp, 1)), 0.0, 1.0),
		}
		entries.append(item)
	if entries.size() > MAX_FULL_PLATES:
		entries.sort_custom(
			func(a: Dictionary, b: Dictionary) -> bool: return a["prio"] > b["prio"]
		)
	var fn := mini(entries.size(), MAX_FULL_PLATES)
	for i: int in range(1, fn):
		var ta: Vector2 = entries[i]["top"]
		for j: int in i:
			var tb: Vector2 = entries[j]["top"]
			var overlap_x := (
				absf(ta.x - tb.x) < maxf(float(entries[i]["w"]), float(entries[j]["w"])) * 0.85
			)
			if overlap_x and absf(ta.y - tb.y) < PLATE_H + 3.0:
				ta.y = tb.y - (PLATE_H + 3.0)
		entries[i]["top"] = ta
	return entries


static func _draw_batched_plates(
	canvas: Control, sim: Sim, entries: Array[Dictionary], font: Font, alpha: float
) -> void:
	var full_n := mini(entries.size(), MAX_FULL_PLATES)
	var bg_col := Color(0.05, 0.07, 0.09, 0.86 * alpha)
	var bar_bg := Color(0.14, 0.16, 0.19, 0.90 * alpha)
	var badge_bg := Color(0.08, 0.10, 0.13, 0.90 * alpha)
	var sep_col := Color(0.04, 0.05, 0.07, 0.72 * alpha)
	var text_col := Color(0.96, 0.98, 1.0, 0.98 * alpha)
	var bar_w := PLATE_W - PLATE_ICON_W - 6.0
	# WHY: Pass 1 groups all solid filled rects so Godot batches untextured quads in 1-2 draw calls.
	for i: int in entries.size():
		var item: Dictionary = entries[i]
		var team: Color = item["team"]
		var frac := float(item["frac"])
		if i >= full_n:
			var s: Vector2 = item["screen"]
			var ct := Vector2(roundf(s.x - 16.0), roundf(s.y - 22.0))
			canvas.draw_rect(Rect2(ct, Vector2(32.0, 6.0)), bg_col)
			canvas.draw_rect(
				Rect2(ct + Vector2(1, 1), Vector2(4, 4)),
				Color(team.r, team.g, team.b, 0.95 * alpha)
			)
			canvas.draw_rect(
				Rect2(ct + Vector2(6, 1), Vector2(25.0 * frac, 4)), _hp_color(frac, alpha)
			)
			continue
		var top: Vector2 = item["top"]
		var bar_top := Vector2(top.x + PLATE_ICON_W + 4.0, top.y + 15.5)
		item["bar_top"] = bar_top
		canvas.draw_rect(Rect2(top, Vector2(float(item["w"]), PLATE_H)), bg_col)
		canvas.draw_rect(
			Rect2(top, Vector2(PLATE_ICON_W, PLATE_H)),
			Color(team.r * 0.78, team.g * 0.78, team.b * 0.78, 0.95 * alpha)
		)
		canvas.draw_rect(Rect2(bar_top, Vector2(bar_w, 5.0)), bar_bg)
		if bar_w * frac > 0.5:
			canvas.draw_rect(Rect2(bar_top, Vector2(bar_w * frac, 5.0)), _hp_color(frac, alpha))
		if str(item["badge"]) != "":
			var b_rect := Rect2(Vector2(top.x + PLATE_W - 1.0, top.y + 3.5), Vector2(29.0, 16.0))
			item["b_rect"] = b_rect
			canvas.draw_rect(b_rect, badge_bg)
	# WHY: Pass 2 draws borders, HP tick marks, and unit-class silhouette icons without text switches.
	for i: int in full_n:
		var item: Dictionary = entries[i]
		var e: Entity = item["e"]
		var top: Vector2 = item["top"]
		var team: Color = item["team"]
		var sel := bool(item["sel"])
		var border := (
			Color(0.36, 0.98, 0.54, 0.96 * alpha)
			if sel
			else Color(team.r, team.g, team.b, 0.86 * alpha)
		)
		canvas.draw_rect(
			Rect2(top, Vector2(float(item["w"]), PLATE_H)), border, false, 1.5 if sel else 1.1
		)
		var bar_top: Vector2 = item["bar_top"]
		var segs := 4 if e.def.max_hp >= 400 else 3
		for s: int in range(1, segs):
			var sx := bar_top.x + bar_w * float(s) / float(segs)
			canvas.draw_line(Vector2(sx, bar_top.y), Vector2(sx, bar_top.y + 5.0), sep_col, 1.0)
		_draw_unit_icon(canvas, e, top + Vector2(PLATE_ICON_W * 0.5, PLATE_H * 0.5), alpha)
		if str(item["badge"]) != "":
			var b_col := _badge_color(str(item["badge"]), alpha)
			item["b_col"] = b_col
			canvas.draw_rect(item["b_rect"] as Rect2, b_col, false, 1.0)
	# WHY: Pass 3 draws all callsigns and badges together so the font atlas stays bound in one batch.
	for i: int in full_n:
		var item: Dictionary = entries[i]
		var top: Vector2 = item["top"]
		canvas.draw_string(
			font,
			Vector2(top.x + PLATE_ICON_W + 4.0, top.y + 11.5),
			short_name_for(sim, item["e"] as Entity),
			HORIZONTAL_ALIGNMENT_LEFT,
			int(PLATE_W - PLATE_ICON_W - 4.0),
			10,
			text_col
		)
		var badge := str(item["badge"])
		if badge != "":
			var b_rect: Rect2 = item["b_rect"]
			canvas.draw_string(
				font,
				b_rect.position + Vector2(2.5, 11.5),
				badge,
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				8,
				item["b_col"] as Color
			)


static func _draw_batched_pips(canvas: Control, entries: Array[Dictionary], alpha: float) -> void:
	for item: Dictionary in entries:
		var team: Color = item["team"]
		var c: Vector2 = (item["screen"] as Vector2) - Vector2(0.0, 22.0)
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
	alpha: float
) -> void:
	var mcol := Color(MOVE_LINE_COL.r, MOVE_LINE_COL.g, MOVE_LINE_COL.b, MOVE_LINE_COL.a * alpha)
	var tcol := Color(
		TARGET_LINE_COL.r, TARGET_LINE_COL.g, TARGET_LINE_COL.b, TARGET_LINE_COL.a * alpha
	)
	for e: Entity in sim.entities.values():
		if e.dead or e.is_building():
			continue
		if viewer >= 0 and not sim.fog.is_entity_visible(viewer, e, sim):
			continue
		var from_w := WorldSpace.lerp_world(e.prev_pos, e.pos, game.alpha)
		from_w.y = ModelLibrary.height_of(e) + 0.35
		if camera.is_position_behind(from_w):
			continue
		var from_s := camera.unproject_position(from_w)
		if not vp_rect.has_point(from_s):
			continue
		if (
			e.owner == game.local_player
			and (e.order == Entity.Order.MOVE or e.order == Entity.Order.ATTACK_MOVE)
			and e.goal != Vector2i.ZERO
		):
			var to_w := WorldSpace.cell_center(e.goal) + Vector3(0.0, 0.25, 0.0)
			if not camera.is_position_behind(to_w):
				var to_s := camera.unproject_position(to_w)
				if from_s.distance_to(to_s) > 10.0:
					canvas.draw_line(from_s, to_s, mcol, 1.25, true)
					canvas.draw_arc(to_s, 3.8, 0.0, TAU, 10, mcol, 1.2, true)
		var tid := _active_target_id(e)
		if tid >= 0:
			var tgt := sim.get_entity(tid)
			if tgt != null and not tgt.dead:
				if viewer >= 0 and not sim.fog.is_entity_visible(viewer, tgt, sim):
					continue
				var tgt_w := WorldSpace.lerp_world(tgt.prev_pos, tgt.pos, game.alpha)
				tgt_w.y = ModelLibrary.height_of(tgt) + 0.55
				if not camera.is_position_behind(tgt_w):
					var tgt_s := camera.unproject_position(tgt_w)
					if from_s.distance_to(tgt_s) > 8.0:
						canvas.draw_line(from_s, tgt_s, tcol, 1.15, true)
						canvas.draw_circle(tgt_s, 2.5, tcol)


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


static func _team_color(owner_id: int) -> Color:
	return TEAM_US if owner_id == 0 else (TEAM_RU if owner_id == 1 else TEAM_NEUTRAL)


static func _badge_color(badge: String, alpha: float) -> Color:
	var warn := badge == "DROP" or badge == "PIN" or badge == "IDLE"
	return Color(0.96, 0.68, 0.16, 0.92 * alpha) if warn else Color(0.28, 0.84, 0.96, 0.90 * alpha)


static func _hp_color(frac: float, alpha: float) -> Color:
	var c := Color(0.20, 0.88, 0.35) if frac > 0.55 else Color(0.95, 0.77, 0.16)
	if frac <= 0.25:
		c = Color(0.93, 0.21, 0.17)
	return Color(c.r, c.g, c.b, 0.95 * alpha)
