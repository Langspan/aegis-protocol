## Screen-space tactical order and selection feedback: crisp box selection with
## corner brackets, fading move/attack/rally order lines, live shift-queue path
## preview lines for selected groups, and building rally point indicators.
class_name OrderFeedback
extends RefCounted

const ORDER_LINE_DURATION := 1.45
const MAX_ORDER_LINES := 24
const CORNER_LEN := 10.0

const COL_BOX_FILL := Color(0.24, 0.92, 0.44, 0.14)
const COL_BOX_STROKE := Color(0.32, 0.98, 0.52, 0.95)
const COL_BOX_OUTLINE := Color(0.03, 0.06, 0.05, 0.85)
const COL_MOVE := Color(0.26, 0.96, 0.46, 0.88)
const COL_ATTACK_MOVE := Color(1.0, 0.62, 0.18, 0.90)
const COL_ATTACK := Color(1.0, 0.24, 0.20, 0.92)
const COL_RALLY := Color(0.28, 0.84, 1.0, 0.85)

var _lines: Array[Dictionary] = []


## Records a brief fading order line from ordered units to a world target or entity.
func record_order(
	kind: String, unit_ids: Array, world_target: Vector3, target_id: int = -1
) -> void:
	if unit_ids.is_empty():
		return
	var col := COL_MOVE
	if kind == "attack":
		col = COL_ATTACK
	elif kind == "attack_move":
		col = COL_ATTACK_MOVE
	elif kind == "rally":
		col = COL_RALLY
	while _lines.size() >= MAX_ORDER_LINES:
		_lines.pop_front()
	(
		_lines
		. append(
			{
				"kind": kind,
				"units": unit_ids.duplicate(),
				"target_pos": world_target,
				"target_id": target_id,
				"color": col,
				"age": 0.0,
				"duration": ORDER_LINE_DURATION,
			}
		)
	)


func clear() -> void:
	_lines.clear()


func active_line_count() -> int:
	return _lines.size()


func step(delta: float) -> void:
	if _lines.is_empty():
		return
	var kept: Array[Dictionary] = []
	for entry: Dictionary in _lines:
		var age := float(entry["age"]) + delta
		if age < float(entry["duration"]):
			entry["age"] = age
			kept.append(entry)
	_lines = kept


## Draws active/fading order lines, selected building rally line, and shift path preview.
func draw_orders(
	canvas: Control,
	game: Game,
	cam: RtsCamera,
	selected: Array[int],
	shift_held: bool,
	mouse_world: Vector3,
	zoom_t: float = 1.0
) -> void:
	if game == null or not game.is_running() or cam == null or cam.camera == null:
		return
	var pol_a := OverlayPolicy.order_lines_alpha()
	if pol_a <= 0.01:
		return
	var sim := game.sim
	var camera := cam.camera
	var vis := lerpf(0.22, 1.0, clampf(zoom_t, 0.0, 1.0)) * pol_a
	_draw_fading_lines(canvas, game, camera, vis)
	_draw_selected_active_lines(canvas, game, camera, selected, vis)
	if shift_held and not selected.is_empty():
		_draw_shift_preview(canvas, game, camera, selected, mouse_world)
	if selected.size() == 1:
		var b := sim.get_entity(selected[0])
		if (
			b != null
			and b.is_building()
			and b.owner == game.local_player
			and b.rally != Vector2i(-1, -1)
		):
			_draw_rally_line(canvas, camera, b, vis)


## Draws a high-contrast tactical drag-selection box with dark outline and corner brackets.
static func draw_selection_box(canvas: Control, from: Vector2, to: Vector2, count: int) -> void:
	var box := Rect2(from, to - from).abs()
	canvas.draw_rect(box, COL_BOX_FILL)
	canvas.draw_rect(box.grow(1.0), COL_BOX_OUTLINE, false, 2.0)
	canvas.draw_rect(box, COL_BOX_STROKE, false, 1.5)
	var cl := minf(CORNER_LEN, minf(box.size.x, box.size.y) * 0.4)
	if cl >= 3.0:
		var p0 := box.position
		var p1 := box.position + Vector2(box.size.x, 0.0)
		var p2 := box.position + box.size
		var p3 := box.position + Vector2(0.0, box.size.y)
		var corners: Array[PackedVector2Array] = [
			PackedVector2Array([p0 + Vector2(0, cl), p0, p0 + Vector2(cl, 0)]),
			PackedVector2Array([p1 + Vector2(-cl, 0), p1, p1 + Vector2(0, cl)]),
			PackedVector2Array([p2 + Vector2(0, -cl), p2, p2 + Vector2(-cl, 0)]),
			PackedVector2Array([p3 + Vector2(cl, 0), p3, p3 + Vector2(0, -cl)]),
		]
		for pts: PackedVector2Array in corners:
			canvas.draw_polyline(pts, Color(0.82, 1.0, 0.88, 0.98), 2.5, true)
	if count > 0:
		var font := canvas.get_theme_default_font()
		var tag := "%d" % count
		var pos := Vector2(box.end.x + 6.0, box.end.y - 4.0)
		canvas.draw_string(font, pos + Vector2(1.0, 1.0), tag, 0, -1, 13, Color(0, 0, 0, 0.85))
		canvas.draw_string(font, pos, tag, 0, -1, 13, COL_BOX_STROKE)


## Computes the world-space start and end points of a shift-queue preview for selected units.
static func compute_preview_segments(
	sim: Sim, selected: Array[int], target_world: Vector3
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if sim == null:
		return out
	for id: int in selected:
		var e := sim.get_entity(id)
		if e == null or e.dead or e.is_building():
			continue
		var cur := WorldSpace.to_world(e.pos)
		cur.y = 0.25
		var anchor := cur
		if (
			(e.order == Entity.Order.MOVE or e.order == Entity.Order.ATTACK_MOVE)
			and e.goal != Vector2i.ZERO
		):
			anchor = WorldSpace.cell_center(e.goal) + Vector3(0.0, 0.25, 0.0)
		out.append({"from": anchor, "to": Vector3(target_world.x, 0.25, target_world.z)})
	return out


func _draw_fading_lines(canvas: Control, game: Game, camera: Camera3D, vis: float) -> void:
	for entry: Dictionary in _lines:
		var u := clampf(float(entry["age"]) / float(entry["duration"]), 0.0, 1.0)
		var alpha := (1.0 - u) * (1.0 - u * 0.4) * vis
		var col: Color = entry["color"]
		col.a *= alpha
		var tgt_w: Vector3 = entry["target_pos"]
		var tid := int(entry["target_id"])
		if tid >= 0:
			var te := game.sim.get_entity(tid)
			if te != null and not te.dead:
				tgt_w = WorldSpace.lerp_world(te.prev_pos, te.pos, game.alpha)
		tgt_w.y = 0.25
		if camera.is_position_behind(tgt_w):
			continue
		var tgt_s := camera.unproject_position(tgt_w)
		var units: Array = entry["units"]
		for uid_v: Variant in units:
			var ue := game.sim.get_entity(int(uid_v))
			if ue == null or ue.dead:
				continue
			var from_w := WorldSpace.lerp_world(ue.prev_pos, ue.pos, game.alpha)
			from_w.y = 0.25
			if camera.is_position_behind(from_w):
				continue
			var from_s := camera.unproject_position(from_w)
			_draw_tactical_line(canvas, from_s, tgt_s, col, str(entry["kind"]) == "attack")


func _draw_selected_active_lines(
	canvas: Control, game: Game, camera: Camera3D, selected: Array[int], vis: float
) -> void:
	for id: int in selected:
		var e := game.sim.get_entity(id)
		if e == null or e.dead or e.is_building() or e.owner != game.local_player:
			continue
		if e.order != Entity.Order.ATTACK or e.target_id < 0:
			continue
		var tgt := game.sim.get_entity(e.target_id)
		if tgt == null or tgt.dead:
			continue
		var from_w := WorldSpace.lerp_world(e.prev_pos, e.pos, game.alpha)
		from_w.y = 0.25
		var to_w := WorldSpace.lerp_world(tgt.prev_pos, tgt.pos, game.alpha)
		to_w.y = 0.25
		if camera.is_position_behind(from_w) or camera.is_position_behind(to_w):
			continue
		var col := Color(COL_ATTACK.r, COL_ATTACK.g, COL_ATTACK.b, 0.58 * vis)
		_draw_tactical_line(
			canvas, camera.unproject_position(from_w), camera.unproject_position(to_w), col, true
		)


func _draw_shift_preview(
	canvas: Control, game: Game, camera: Camera3D, selected: Array[int], mouse_world: Vector3
) -> void:
	var segs := compute_preview_segments(game.sim, selected, mouse_world)
	if segs.is_empty():
		return
	var tgt_w := Vector3(mouse_world.x, 0.25, mouse_world.z)
	if camera.is_position_behind(tgt_w):
		return
	var tgt_s := camera.unproject_position(tgt_w)
	for seg: Dictionary in segs:
		var fw: Vector3 = seg["from"]
		if camera.is_position_behind(fw):
			continue
		var fs := camera.unproject_position(fw)
		_draw_dashed_line(canvas, fs, tgt_s, Color(0.32, 0.98, 0.54, 0.78), 8.0, 5.0)
	canvas.draw_arc(tgt_s, 9.0, 0.0, TAU, 20, Color(0.32, 0.98, 0.54, 0.92), 1.8, true)
	canvas.draw_circle(tgt_s, 2.8, Color(0.85, 1.0, 0.90, 0.95))


func _draw_rally_line(canvas: Control, camera: Camera3D, b: Entity, vis: float) -> void:
	var from_w := WorldSpace.to_world(b.pos) + Vector3(0.0, 0.3, 0.0)
	var to_w := WorldSpace.cell_center(b.rally) + Vector3(0.0, 0.25, 0.0)
	if camera.is_position_behind(from_w) or camera.is_position_behind(to_w):
		return
	var fs := camera.unproject_position(from_w)
	var ts := camera.unproject_position(to_w)
	var col := Color(COL_RALLY.r, COL_RALLY.g, COL_RALLY.b, COL_RALLY.a * vis)
	_draw_dashed_line(canvas, fs, ts, col, 7.0, 5.0)
	canvas.draw_arc(ts, 7.0, 0.0, TAU, 16, col, 1.8, true)
	canvas.draw_circle(ts, 2.5, col)


static func _draw_tactical_line(
	canvas: Control, from_s: Vector2, to_s: Vector2, col: Color, is_attack: bool
) -> void:
	if from_s.distance_to(to_s) < 6.0:
		return
	var shadow := Color(0.02, 0.03, 0.04, col.a * 0.65)
	canvas.draw_line(from_s, to_s, shadow, 3.2, true)
	canvas.draw_line(from_s, to_s, col, 1.6, true)
	if is_attack:
		var dir := (to_s - from_s).normalized()
		var perp := Vector2(-dir.y, dir.x)
		var tip := to_s - dir * 6.0
		var head := PackedVector2Array(
			[tip - dir * 8.0 + perp * 4.5, tip, tip - dir * 8.0 - perp * 4.5]
		)
		canvas.draw_polyline(head, col, 2.0, true)
	else:
		canvas.draw_circle(to_s, 3.2, col)


static func _draw_dashed_line(
	canvas: Control, from_s: Vector2, to_s: Vector2, col: Color, dash: float, gap: float
) -> void:
	var diff := to_s - from_s
	var total := diff.length()
	if total < 4.0:
		return
	var dir := diff / total
	var step_len := dash + gap
	var d := 0.0
	while d < total:
		var seg_end := minf(d + dash, total)
		var a := from_s + dir * d
		var b := from_s + dir * seg_end
		canvas.draw_line(a, b, Color(0.02, 0.04, 0.05, col.a * 0.6), 3.0, true)
		canvas.draw_line(a, b, col, 1.6, true)
		d += step_len


## Draws veterancy rank chevrons above a unit's screen position.
static func draw_chevrons(canvas: Control, base: Vector2, rank: int) -> void:
	var lbl_a := OverlayPolicy.world_labels_alpha()
	if lbl_a <= 0.01:
		return
	var count := clampi(rank, 1, SimVeterancy.MAX_RANK)
	var col := Color(0.95, 0.72, 0.25, lbl_a)
	if count == 2:
		col = Color(1.0, 0.86, 0.3, lbl_a)
	elif count >= 3:
		col = Color(1.0, 0.96, 0.35, lbl_a)
	var outline := Color(0.05, 0.05, 0.05, 0.92 * lbl_a)
	for i: int in count:
		var cy := base.y - float(i) * 5.5
		var pts := PackedVector2Array(
			[Vector2(base.x - 6.5, cy), Vector2(base.x, cy - 4.5), Vector2(base.x + 6.5, cy)]
		)
		canvas.draw_polyline(pts, outline, 4.4, true)
		canvas.draw_polyline(pts, col, 2.2, true)


## Counts local own units inside a screen drag rect and draws the tactical box.
static func draw_drag_box(
	canvas: Control, game: Game, cam: RtsCamera, from: Vector2, to: Vector2
) -> void:
	var box := Rect2(from, to - from).abs()
	var count := 0
	for e: Entity in game.sim.entities.values():
		if e.owner == game.local_player and not e.is_building() and not e.dead:
			var at := WorldSpace.lerp_world(e.prev_pos, e.pos, game.alpha)
			at.y = ModelLibrary.height_of(e)
			if box.has_point(cam.camera.unproject_position(at)):
				count += 1
	draw_selection_box(canvas, from, to, count)


## Draws attack-move or support-strike targeting reticle beside the cursor.
static func draw_cursor_hint(
	canvas: Control, mouse: Vector2, attack_move_armed: bool, targeting_power: String
) -> void:
	var font := canvas.get_theme_default_font()
	if attack_move_armed:
		canvas.draw_arc(mouse, 10.0, 0.0, TAU, 20, COL_ATTACK_MOVE, 1.8, true)
		canvas.draw_string(
			font, mouse + Vector2(14.0, 4.0), "ATTACK-MOVE", 0, -1, 13, COL_ATTACK_MOVE
		)
	elif targeting_power != "":
		var spec := RulesStrikes.power_def(targeting_power)
		var label := "TARGET: %s" % str(spec.get("name", targeting_power)).to_upper()
		canvas.draw_circle(mouse, 14.0, Color(1.0, 0.25, 0.2, 0.25))
		canvas.draw_arc(mouse, 14.0, 0.0, TAU, 24, Color(1.0, 0.3, 0.2), 2.0)
		canvas.draw_string(
			font, mouse + Vector2(18.0, 4.0), label, 0, -1, 13, Color(1.0, 0.4, 0.35)
		)
