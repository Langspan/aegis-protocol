## Progressive-disclosure briefing card for hovered or selected build items and
## support strikes: Rules description, power/unlocks, cost, build time,
## prerequisites, and strong/weak tactical matchups.
class_name BuildDetailCard
extends PanelContainer

signal closed

var _accent := Color(0.32, 0.58, 0.94)
var _portrait := TextureRect.new()
var _title_lbl := Label.new()
var _tag_lbl := Label.new()
var _close_btn := Button.new()
var _stats_lbl := Label.new()
var _desc_lbl := Label.new()
var _gives_lbl := Label.new()
var _prereq_lbl := Label.new()
var _matchup_lbl := Label.new()
var _current_id := ""
var _current_is_strike := false
var _hovered_id := ""
var _hovered_strike := false
var _pinned_id := ""
var _pinned_strike := false


func setup(team_color: Color) -> void:
	_accent = UiTheme.team_accent(team_color)
	visible = false
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_stylebox_override("panel", UiTheme.make_accent_card(UiTheme.COL_BG_CARD, _accent))

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 3)
	add_child(root)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	root.add_child(head)

	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2(38.0, 38.0)
	frame.add_theme_stylebox_override(
		"panel", UiTheme.make_box(UiTheme.COL_BG_RECESSED, UiTheme.COL_BORDER, 1, 2, 1, 2, 2)
	)
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	frame.add_child(_portrait)
	head.add_child(frame)

	var head_txt := VBoxContainer.new()
	head_txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_txt.add_theme_constant_override("separation", 1)
	head.add_child(head_txt)
	_title_lbl.clip_text = true
	_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head_txt.add_child(UiTheme.style_label(_title_lbl, 13, UiTheme.COL_TEXT_PRIMARY, true))
	head_txt.add_child(UiTheme.style_label(_tag_lbl, 10, UiTheme.COL_TEXT_MUTED))

	_close_btn.text = "x"
	_close_btn.custom_minimum_size = Vector2(18.0, 18.0)
	_close_btn.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_close_btn.focus_mode = Control.FOCUS_NONE
	_close_btn.add_theme_font_size_override("font_size", 10)
	_close_btn.pressed.connect(_on_close_pressed)
	head.add_child(_close_btn)

	for lbl: Label in [_stats_lbl, _desc_lbl, _gives_lbl, _prereq_lbl, _matchup_lbl]:
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		root.add_child(lbl)
	UiTheme.style_label(_stats_lbl, 11, UiTheme.COL_CREDITS)
	UiTheme.style_label(_desc_lbl, 11, UiTheme.COL_TEXT_PRIMARY)
	UiTheme.style_label(_gives_lbl, 10, UiTheme.COL_READY)
	UiTheme.style_label(_prereq_lbl, 10, UiTheme.COL_TEXT_MUTED)
	UiTheme.style_label(_matchup_lbl, 10, Color(0.76, 0.85, 0.96))


func set_team_color(team_color: Color) -> void:
	_accent = UiTheme.team_accent(team_color)
	add_theme_stylebox_override("panel", UiTheme.make_accent_card(UiTheme.COL_BG_CARD, _accent))


func clear_card() -> void:
	_current_id = ""
	_current_is_strike = false
	_hovered_id = ""
	_pinned_id = ""
	visible = false


func on_item_hovered(item_id: String, is_strike: bool, p: PlayerState) -> void:
	_hovered_id = item_id
	_hovered_strike = is_strike
	refresh(p)


func on_item_unhovered(item_id: String, p: PlayerState) -> void:
	if _hovered_id == item_id:
		_hovered_id = ""
	refresh(p)


func on_item_inspected(item_id: String, is_strike: bool, p: PlayerState) -> void:
	_pinned_id = item_id
	_pinned_strike = is_strike
	refresh(p)


func refresh(p: PlayerState) -> void:
	if p == null:
		visible = false
		return
	var active_id := _hovered_id if _hovered_id != "" else _pinned_id
	var active_strike := _hovered_strike if _hovered_id != "" else _pinned_strike
	if active_id == "":
		_current_id = ""
		visible = false
		return
	if active_strike:
		show_strike(active_id, p)
	else:
		show_def(Rules.get_def(active_id), p)


func current_item_id() -> String:
	return _current_id


func summary_text() -> String:
	var parts: Array[String] = []
	for lbl: Label in [_title_lbl, _stats_lbl, _desc_lbl, _gives_lbl, _prereq_lbl, _matchup_lbl]:
		if lbl.visible and lbl.text != "":
			parts.append(lbl.text)
	return "\n".join(parts)


## Populates the detail card for a unit or building definition from Rules.
func show_def(def: EntityDef, p: PlayerState) -> void:
	if def == null or p == null:
		clear_card()
		return
	_current_id = def.id
	_current_is_strike = false
	visible = true

	var faction := p.faction
	_portrait.texture = UiTheme.icon_for_def(def.id, faction)
	_title_lbl.text = def.name_for(faction)
	_tag_lbl.text = _category_tag(def)

	var secs := Fx.div(def.build_ticks + Rules.TICKS_PER_SECOND - 1, Rules.TICKS_PER_SECOND)
	var stats: Array[String] = ["$%d" % def.cost, "Build %ds" % secs]
	if def.power > 0:
		stats.append("Power +%d" % def.power)
	elif def.power < 0:
		stats.append("Power %d" % def.power)
	else:
		stats.append("Power 0")
	stats.append("HP %d" % def.max_hp)
	_stats_lbl.text = "  |  ".join(stats)

	_desc_lbl.text = def.description
	_desc_lbl.visible = def.description != ""

	var gives := _gives_and_unlocks(def, faction)
	_gives_lbl.text = gives
	_gives_lbl.visible = gives != ""

	var prereq := _prereq_line(def, p)
	_prereq_lbl.text = prereq["text"]
	_prereq_lbl.add_theme_color_override(
		"font_color", UiTheme.COL_TEXT_MUTED if bool(prereq["met"]) else UiTheme.COL_ALERT
	)
	_prereq_lbl.visible = str(prereq["text"]) != ""

	var matchup := _matchup_line(def)
	_matchup_lbl.text = matchup
	_matchup_lbl.visible = matchup != ""


## Populates the detail card for a support strike or superweapon from RulesStrikes.
func show_strike(power_id: String, p: PlayerState) -> void:
	var spec := RulesStrikes.power_def(power_id)
	if spec.is_empty() or p == null:
		clear_card()
		return
	_current_id = power_id
	_current_is_strike = true
	visible = true

	_portrait.texture = UiTheme.icon_for_strike(power_id)
	_title_lbl.text = str(spec["name"])
	_tag_lbl.text = "SUPERWEAPON" if bool(spec["superweapon"]) else "SUPPORT STRIKE"

	var cd_ticks := int(spec["cooldown"])
	var secs := Fx.div(cd_ticks + Rules.TICKS_PER_SECOND - 1, Rules.TICKS_PER_SECOND)
	_stats_lbl.text = "Free  |  Cooldown %d:%02d" % [Fx.div(secs, 60), secs % 60]

	var desc := str(spec.get("description", ""))
	_desc_lbl.text = desc
	_desc_lbl.visible = desc != ""

	var bld_id := str(spec["building"])
	var bld := Rules.get_def(bld_id)
	var bld_name := bld.name_for(p.faction) if bld != null else bld_id
	var met := int(p.owned.get(bld_id, 0)) > 0
	_gives_lbl.visible = false
	_prereq_lbl.text = "Requires: %s (%s)" % [bld_name, "OK" if met else "MISSING"]
	_prereq_lbl.add_theme_color_override(
		"font_color", UiTheme.COL_TEXT_MUTED if met else UiTheme.COL_ALERT
	)
	_prereq_lbl.visible = true
	_matchup_lbl.text = "Strong vs: Massed armor, structures  |  Weak vs: Spread forces"
	_matchup_lbl.visible = true


func _on_close_pressed() -> void:
	clear_card()
	closed.emit()


static func _category_tag(def: EntityDef) -> String:
	if def.is_building():
		return "DEFENSE STRUCTURE" if Rules.is_defense(def) else "BASE STRUCTURE"
	match def.category:
		EntityDef.Category.INFANTRY:
			return "INFANTRY"
		EntityDef.Category.VEHICLE:
			return "VEHICLE"
		EntityDef.Category.AIRCRAFT:
			return "AIRCRAFT"
		_:
			return "UNIT"


static func _gives_and_unlocks(def: EntityDef, faction: String) -> String:
	var grants: Array[String] = []
	if def.power > 0:
		grants.append("+%d power" % def.power)
	if def.gives_radar:
		grants.append("Tactical Radar")
	if def.free_unit != "":
		var udef := Rules.get_def(def.free_unit)
		grants.append("Free %s" % (udef.name_for(faction) if udef != null else def.free_unit))
	if def.docks > 0:
		grants.append("Parks %d aircraft" % def.docks)
	if def.carry_capacity > 0:
		grants.append("Carries %d squad(s)" % def.carry_capacity)
	if def.is_repair_depot:
		grants.append("Repairs friendly vehicles")
	if def.ew_radius > 0:
		grants.append("Jams drones & radar")
	if def.stealth:
		grants.append("Stealth (halves AA lock range)")
	if def.batch_size > 1:
		grants.append("Launches x%d per build" % def.batch_size)
	if def.deploys_to != "":
		var target := Rules.get_def(def.deploys_to)
		grants.append("Deploys to %s" % (target.name_for(faction) if target != null else "Base"))

	var unlocks: Array[String] = []
	for oid: String in Rules.all_ids():
		var other := Rules.get_def(oid)
		if other == null or other.id == def.id:
			continue
		if other.faction != "" and other.faction != faction:
			continue
		if other.requires.has(def.id) or other.produced_by == def.id:
			var uname := other.name_for(faction)
			if not unlocks.has(uname):
				unlocks.append(uname)
	for pid: String in RulesStrikes.powers_for(faction):
		var spec := RulesStrikes.power_def(pid)
		if str(spec.get("building", "")) == def.id:
			unlocks.append(str(spec["name"]))

	var lines: Array[String] = []
	if not grants.is_empty():
		lines.append("Gives: " + ", ".join(grants))
	if not unlocks.is_empty():
		var shown := unlocks.slice(0, 4)
		var suffix := " (+%d)" % (unlocks.size() - 4) if unlocks.size() > 4 else ""
		lines.append("Unlocks: " + ", ".join(shown) + suffix)
	return "\n".join(lines)


static func _prereq_line(def: EntityDef, p: PlayerState) -> Dictionary:
	var req_ids: Array[String] = []
	for req: String in def.requires:
		if not req_ids.has(req):
			req_ids.append(req)
	if def.produced_by != "" and not req_ids.has(def.produced_by):
		req_ids.append(def.produced_by)
	if req_ids.is_empty():
		return {"text": "Requires: None", "met": true}
	var parts: Array[String] = []
	var all_met := true
	for rid: String in req_ids:
		var rdef := Rules.get_def(rid)
		var rname := rdef.name_for(p.faction) if rdef != null else rid
		var has_it := int(p.owned.get(rid, 0)) > 0
		if not has_it:
			all_met = false
		parts.append("%s (%s)" % [rname, "OK" if has_it else "MISSING"])
	return {"text": "Requires: " + ", ".join(parts), "met": all_met}


static func _matchup_line(def: EntityDef) -> String:
	if not def.has_weapon() and not def.is_kamikaze:
		if def.is_engineer:
			return "Strong vs: Enemy buildings  |  Weak vs: Any combat unit"
		if def.is_demolition or def.is_infiltrator:
			return "Strong vs: Base structures  |  Weak vs: Anti-infantry"
		return ""
	var strong: Array[String] = []
	var weak: Array[String] = []
	var max_pen := 0
	var has_splash := false
	var has_bullet := false
	for w: WeaponDef in def.weapons:
		max_pen = maxi(max_pen, w.penetration)
		has_splash = has_splash or w.splash > 0
		has_bullet = has_bullet or w.warhead == EntityDef.Warhead.BULLET
	if def.hits_air and not def.hits_ground:
		strong = ["Aircraft", "Helicopters"]
		weak = ["Ground armor", "Infantry"]
	elif def.min_range > 0 or has_splash and def.max_weapon_range() >= 9000:
		strong = ["Infantry", "Structures", "Massed units"]
		weak = ["Fast armor", "Aircraft"]
	elif def.is_jet():
		strong = ["Structures", "Heavy armor"]
		weak = ["SAM batteries", "AA teams"]
	elif def.hovers:
		strong = ["Tanks", "Vehicles"]
		weak = ["AA infantry", "SAMs", "CIWS"]
	elif max_pen >= 85 or def.warhead == EntityDef.Warhead.ARMOR_PIERCING:
		strong = ["Armor", "Structures"]
		if def.hits_air:
			strong.append("Air")
		weak = ["Air strikes", "AT missiles"] if not def.hits_air else ["Infantry"]
	elif def.warhead == EntityDef.Warhead.MISSILE:
		strong = ["Armor", "Vehicles"]
		if def.hits_air:
			strong.append("Helicopters")
		weak = ["Infantry", "Artillery"]
	elif has_bullet or def.warhead == EntityDef.Warhead.BULLET:
		strong = ["Infantry", "Drones", "Light vehicles"]
		weak = ["Heavy armor", "Artillery"]
	else:
		strong = ["Ground targets"]
		weak = ["Heavy armor", "Air"]
	return "Strong vs: %s  |  Weak vs: %s" % [", ".join(strong), ", ".join(weak)]
