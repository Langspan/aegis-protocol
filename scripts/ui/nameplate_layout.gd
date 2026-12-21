## Priority-ordered, collision-aware 2D layout for tactical unit nameplates.
## Keeps selected units, active targets, hovered units, and urgent threats as full plates
## while demoting/grouping dense unselected background units and eliminating label overlaps.
class_name NameplateLayout
extends RefCounted

const PLATE_W := 76.0
const PLATE_H := 21.0
const COMPACT_W := 36.0
const COMPACT_H := 9.0
const BADGE_EXTRA_W := 30.0
const GROUP_EXTRA_W := 18.0
const MAX_FULL_PLATES := 32
const PAD_PX := 3.0
const GROUP_RADIUS_PX := 58.0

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


## Computes non-overlapping screen rects for visible mobile units in priority order.
static func compute(
	sim: Sim,
	alpha: float,
	viewer: int,
	camera: Camera3D,
	vp_rect: Rect2,
	sel_lookup: Dictionary,
	hovered_id: int = -1,
	commander_only: bool = false
) -> Array[Dictionary]:
	var target_lookup := _selected_targets(sim, sel_lookup)
	var raw := _gather_candidates(
		sim, alpha, viewer, camera, vp_rect, sel_lookup, target_lookup, hovered_id
	)
	if raw.is_empty():
		return []
	var grouped := _group_background(raw, commander_only)
	grouped.sort_custom(_sort_priority)
	var placed_bands: Dictionary = {}
	var half_pad := PAD_PX * 0.5
	var full_budget := MAX_FULL_PLATES
	var zoom_m := Presentation.zoom()
	var bg_fade := 1.0 - smoothstep(48.0, 78.0, zoom_m) * 0.42
	var clamped_vp := vp_rect.grow(-68.0)
	if clamped_vp.size.x < 120.0 or clamped_vp.size.y < 120.0:
		clamped_vp = vp_rect
	for item: Dictionary in grouped:
		var must_full := bool(item["must_full"])
		var want_full := must_full or (bool(item["want_full"]) and full_budget > 0)
		if commander_only and not must_full:
			want_full = false
		if want_full:
			full_budget -= 1
		item["full"] = want_full
		var sz := _plate_size(item, want_full)
		var lift := (28.0 if bool(item["is_air"]) else 22.0) if want_full else 14.0
		var screen: Vector2 = item["screen"]
		var pref := Vector2(roundf(screen.x - sz.x * 0.5), roundf(screen.y - lift - sz.y))
		var placed := _place_non_overlapping(pref, sz, screen, clamped_vp, placed_bands, want_full)
		item["top"] = placed.position
		item["w"] = sz.x
		item["h"] = sz.y
		item["rect"] = placed
		item["fade"] = 1.0 if must_full else bg_fade
		_record_placed(placed.grow(half_pad), placed_bands)
	return grouped


## Counts intersecting label rectangle pairs (with optional margin `pad` in pixels).
static func count_overlaps(entries: Array[Dictionary], pad: float = 0.0) -> int:
	var n := entries.size()
	var overlaps := 0
	for i: int in n:
		var ra := (entries[i]["rect"] as Rect2).grow(pad)
		for j: int in range(i + 1, n):
			var rb := (entries[j]["rect"] as Rect2).grow(pad)
			if ra.intersects(rb):
				overlaps += 1
	return overlaps


## Collects active enemy target IDs engaged by any currently selected entity.
static func _selected_targets(sim: Sim, sel_lookup: Dictionary) -> Dictionary:
	var out := {}
	if sim == null:
		return out
	for id_v: Variant in sel_lookup.keys():
		var e := sim.get_entity(int(id_v))
		if e == null or e.dead:
			continue
		if e.order == Entity.Order.ATTACK and e.target_id >= 0:
			out[e.target_id] = true
		for ws: WeaponState in e.weapon_states:
			if ws.target_id >= 0:
				out[ws.target_id] = true
	return out


static func _gather_candidates(
	sim: Sim,
	alpha: float,
	viewer: int,
	camera: Camera3D,
	vp_rect: Rect2,
	sel_lookup: Dictionary,
	target_lookup: Dictionary,
	hovered_id: int
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e: Entity in sim.entities.values():
		if e.dead or e.is_building():
			continue
		if viewer >= 0 and not sim.fog.is_entity_visible(viewer, e, sim):
			continue
		var world_p := WorldSpace.lerp_world(e.prev_pos, e.pos, alpha)
		world_p.y = ModelLibrary.height_of(e) + 1.15
		if camera.is_position_behind(world_p):
			continue
		var screen := camera.unproject_position(world_p)
		if not vp_rect.has_point(screen):
			continue
		var is_sel := sel_lookup.has(e.id)
		var is_target := target_lookup.has(e.id)
		var is_hover := e.id == hovered_id
		var badge := status_badge_for(sim, e)
		var frac := clampf(float(e.hp) / float(maxi(e.def.max_hp, 1)), 0.0, 1.0)
		var damaged := frac < 0.88
		var must_full := is_sel or is_target or is_hover or badge != ""
		var want_full := must_full or (damaged and e.owner == 0)
		var prio := 1
		if is_sel:
			prio = 6
		elif is_target:
			prio = 5
		elif is_hover:
			prio = 5
		elif badge != "":
			prio = 4
		elif damaged:
			prio = 3
		elif e.def.is_air():
			prio = 2
		(
			out
			. append(
				{
					"e": e,
					"id": e.id,
					"owner": e.owner,
					"def_id": e.def.id,
					"is_air": e.def.is_air(),
					"screen": screen,
					"sel": is_sel,
					"target": is_target,
					"hover": is_hover,
					"badge": badge,
					"frac": frac,
					"prio": prio,
					"must_full": must_full,
					"want_full": want_full,
					"group_count": 1,
					"team": TacticalNameplates.team_color(e.owner),
				}
			)
		)
	return out


## Groups tightly clustered unselected, untargeted, unhovered identical units into one marker.
static func _group_background(raw: Array[Dictionary], commander_only: bool) -> Array[Dictionary]:
	var kept: Array[Dictionary] = []
	var buckets: Dictionary = {}
	var r_sq := GROUP_RADIUS_PX * GROUP_RADIUS_PX
	for a: Dictionary in raw:
		if bool(a["must_full"]):
			kept.append(a)
			continue
		if commander_only:
			# WHY: commander capture keeps focus on selected units, active targets, and alerts.
			continue
		var key := "%d:%s" % [int(a["owner"]), str(a["def_id"])]
		var bucket: Array = buckets.get(key, [])
		var s: Vector2 = a["screen"]
		var merged := false
		for grp: Dictionary in bucket:
			if (grp["anchor_s"] as Vector2).distance_squared_to(s) <= r_sq:
				var cnt := int(grp["group_count"]) + 1
				grp["group_count"] = cnt
				grp["sum_s"] = (grp["sum_s"] as Vector2) + s
				grp["sum_hp"] = float(grp["sum_hp"]) + float(a["frac"])
				merged = true
				break
		if not merged:
			a["anchor_s"] = s
			a["sum_s"] = s
			a["sum_hp"] = float(a["frac"])
			bucket.append(a)
			buckets[key] = bucket
			kept.append(a)
	for item: Dictionary in kept:
		var cnt := int(item["group_count"])
		if cnt > 1:
			item["screen"] = (item["sum_s"] as Vector2) / float(cnt)
			item["frac"] = float(item["sum_hp"]) / float(cnt)
			item["want_full"] = true
	return kept


static func _plate_size(item: Dictionary, full: bool) -> Vector2:
	if not full:
		return Vector2(COMPACT_W, COMPACT_H)
	var w := PLATE_W
	if str(item["badge"]) != "":
		w += BADGE_EXTRA_W
	if int(item["group_count"]) > 1:
		w += GROUP_EXTRA_W
	return Vector2(w, PLATE_H)


static func _place_non_overlapping(
	pref: Vector2, sz: Vector2, anchor: Vector2, vp: Rect2, placed_bands: Dictionary, is_full: bool
) -> Rect2:
	var step_y := sz.y + PAD_PX + 1.0
	var dx_s := sz.x * 0.52
	var offsets: Array[Vector2] = [
		Vector2(0.0, 0.0),
		Vector2(dx_s, 0.0),
		Vector2(-dx_s, 0.0),
		Vector2(0.0, -step_y),
		Vector2(0.0, anchor.y - pref.y + 12.0),
	]
	if is_full:
		offsets = [
			Vector2(0.0, 0.0),
			Vector2(dx_s, 0.0),
			Vector2(-dx_s, 0.0),
			Vector2(0.0, -step_y),
			Vector2(dx_s, -step_y),
			Vector2(-dx_s, -step_y),
			Vector2(dx_s * 1.9, 0.0),
			Vector2(-dx_s * 1.9, 0.0),
			Vector2(0.0, -step_y * 2.0),
			Vector2(dx_s, -step_y * 2.0),
			Vector2(-dx_s, -step_y * 2.0),
			Vector2(0.0, anchor.y - pref.y + 14.0),
			Vector2(dx_s, anchor.y - pref.y + 14.0),
			Vector2(-dx_s, anchor.y - pref.y + 14.0),
			Vector2(0.0, -step_y * 3.0),
			Vector2(dx_s * 1.5, -step_y * 3.0),
			Vector2(-dx_s * 1.5, -step_y * 3.0),
		]
	for off: Vector2 in offsets:
		var cand := _clamp_rect(Rect2(pref + off, sz), vp)
		if not _collides(cand, placed_bands):
			return cand
	var cur := _clamp_rect(Rect2(pref, sz), vp)
	var steps := 14 if is_full else 4
	for _step: int in steps:
		cur.position.y -= step_y
		if not _collides(cur, placed_bands):
			return cur
	return cur


static func _clamp_rect(r: Rect2, vp: Rect2) -> Rect2:
	var x := clampf(r.position.x, vp.position.x + 6.0, maxf(vp.end.x - r.size.x - 6.0, 6.0))
	var y := clampf(r.position.y, vp.position.y + 6.0, maxf(vp.end.y - r.size.y - 6.0, 6.0))
	return Rect2(Vector2(x, y), r.size)


static func _record_placed(padded: Rect2, bands: Dictionary) -> void:
	# WHY: 32 px vertical bands cut dense 200-unit overlap checks from O(N^2) to ~O(N).
	var b0 := floori(padded.position.y * 0.03125)
	var b1 := floori(padded.end.y * 0.03125)
	for b: int in range(b0, b1 + 1):
		var bucket: Array = bands.get(b, [])
		bucket.append(padded)
		bands[b] = bucket


static func _collides(cand: Rect2, bands: Dictionary) -> bool:
	var half_pad := PAD_PX * 0.5
	var x0 := cand.position.x - half_pad
	var y0 := cand.position.y - half_pad
	var x1 := cand.end.x + half_pad
	var y1 := cand.end.y + half_pad
	var b0 := floori(y0 * 0.03125)
	var b1 := floori(y1 * 0.03125)
	for b: int in range(b0, b1 + 1):
		if not bands.has(b):
			continue
		for other: Rect2 in bands[b] as Array:
			if (
				x0 < other.end.x
				and x1 > other.position.x
				and y0 < other.end.y
				and y1 > other.position.y
			):
				return true
	return false


static func _sort_priority(a: Dictionary, b: Dictionary) -> bool:
	var pa := int(a["prio"])
	var pb := int(b["prio"])
	if pa != pb:
		return pa > pb
	var ya := (a["screen"] as Vector2).y
	var yb := (b["screen"] as Vector2).y
	if absf(ya - yb) > 2.0:
		return ya > yb
	return int(a["id"]) < int(b["id"])
