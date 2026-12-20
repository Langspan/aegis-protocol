## Tabbed production command deck: 6 category tabs (Structures, Defense,
## Infantry, Vehicles, Aircraft, Strikes), auto-hiding active queue strip
## with cancel buttons, 2-column 3D portrait build tiles, and strike cards.
class_name ProductionDeck
extends VBoxContainer

signal build_requested(def_id: String)
signal cancel_requested(def_id: String)
signal strike_requested(power_id: String)
signal item_event(kind: String, item_id: String, is_strike: bool)
signal tab_changed(index: int)

const TABS := [
	{"name": "Structures", "producers": ["construction_yard"], "defense": false, "strikes": false},
	{"name": "Defense", "producers": ["construction_yard"], "defense": true, "strikes": false},
	{"name": "Infantry", "producers": ["barracks"], "defense": false, "strikes": false},
	{"name": "Vehicles", "producers": ["war_factory"], "defense": false, "strikes": false},
	{"name": "Aircraft", "producers": ["airfield", "helipad"], "defense": false, "strikes": false},
	{"name": "Strikes", "producers": [], "defense": false, "strikes": true},
]
const BUILD_HOTKEYS: Array[String] = ["Q", "W", "E", "T", "Y", "U", "I", "O", "F", "G"]
const BUILD_KEYCODES: Array[int] = [
	KEY_Q, KEY_W, KEY_E, KEY_T, KEY_Y, KEY_U, KEY_I, KEY_O, KEY_F, KEY_G
]
const TAB_KEYCODES: Array[int] = [KEY_F2, KEY_F3, KEY_F4, KEY_F5, KEY_F6, KEY_F7]

var _accent := Color(0.32, 0.58, 0.94)
var _active_tab := 0
var _tab_bar := GridContainer.new()
var _tab_buttons: Array[Button] = []
var _queue_panel := PanelContainer.new()
var _queue_row := HBoxContainer.new()
var _last_queue_sig := ""
var _build_scroll := ScrollContainer.new()
var _tab_pages: Array[Control] = []
var _tab_def_order: Array[Array] = []
var _buttons: Dictionary[String, ProductionButton] = {}
var _strike_cards: Dictionary[String, Dictionary] = {}


func setup() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 5)

	_tab_bar.columns = 3
	_tab_bar.add_theme_constant_override("h_separation", 3)
	_tab_bar.add_theme_constant_override("v_separation", 3)
	add_child(_tab_bar)

	for i: int in TABS.size():
		var tab := TABS[i] as Dictionary
		var btn := Button.new()
		btn.text = str(tab["name"])
		btn.custom_minimum_size = Vector2(0.0, 26.0)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 11)
		btn.tooltip_text = "%s (F%d)" % [btn.text, i + 2]
		btn.pressed.connect(select_tab.bind(i))
		_tab_bar.add_child(btn)
		_tab_buttons.append(btn)

	var qsb := UiTheme.make_box(UiTheme.COL_BG_RECESSED, UiTheme.COL_BORDER, 1, 2, 1, 4, 4)
	_queue_panel.add_theme_stylebox_override("panel", qsb)
	_queue_panel.visible = false
	_queue_row.add_theme_constant_override("separation", 4)
	_queue_panel.add_child(_queue_row)
	add_child(_queue_panel)

	_build_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_build_scroll)
	# WHY: queue strip below grid so queuing never shifts tiles under the cursor.
	move_child(_queue_panel, -1)

	var pages_host := VBoxContainer.new()
	pages_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_build_scroll.add_child(pages_host)

	for i: int in TABS.size():
		var page: Control = VBoxContainer.new() if bool(TABS[i]["strikes"]) else GridContainer.new()
		page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if page is GridContainer:
			(page as GridContainer).columns = 2
			page.add_theme_constant_override("h_separation", 4)
			page.add_theme_constant_override("v_separation", 4)
		else:
			page.add_theme_constant_override("separation", 6)
		page.visible = i == _active_tab
		pages_host.add_child(page)
		_tab_pages.append(page)
		_tab_def_order.append([])


func rebuild(faction: String, team_col: Color) -> void:
	_accent = UiTheme.team_accent(team_col)
	for page: Control in _tab_pages:
		for child: Node in page.get_children():
			child.queue_free()
	_buttons.clear()
	_strike_cards.clear()
	for arr: Array in _tab_def_order:
		arr.clear()
	_last_queue_sig = ""
	for child: Node in _queue_row.get_children():
		child.queue_free()
	_queue_panel.visible = false

	for i: int in TABS.size():
		var tab: Dictionary = TABS[i]
		if bool(tab["strikes"]):
			_populate_strikes(_tab_pages[i] as VBoxContainer, faction)
			continue
		var grid := _tab_pages[i] as GridContainer
		var producers: Array = tab["producers"]
		var wants_defense: bool = bool(tab["defense"])
		var slot_idx := 0
		for producer_val: Variant in producers:
			var producer := str(producer_val)
			for def: EntityDef in Rules.buildable_for(faction, producer):
				if producer == "construction_yard" and Rules.is_defense(def) != wants_defense:
					continue
				var hk := BUILD_HOTKEYS[slot_idx] if slot_idx < BUILD_HOTKEYS.size() else ""
				var tile := ProductionButton.new()
				tile.setup(def, faction, hk, team_col)
				tile.build_clicked.connect(build_requested.emit)
				tile.cancel_clicked.connect(cancel_requested.emit)
				tile.hovered.connect(_on_tile_ev.bind("hover"))
				tile.unhovered.connect(_on_tile_ev.bind("unhover"))
				tile.inspected.connect(_on_tile_ev.bind("inspect"))
				grid.add_child(tile)
				_buttons[def.id] = tile
				_tab_def_order[i].append(def.id)
				slot_idx += 1
	select_tab(0)


func select_tab(index: int) -> void:
	_active_tab = clampi(index, 0, TABS.size() - 1)
	for i: int in _tab_pages.size():
		_tab_pages[i].visible = i == _active_tab
	_build_scroll.scroll_vertical = 0
	_refresh_tab_styles()
	tab_changed.emit(_active_tab)


func active_tab_index() -> int:
	return _active_tab


func tab_count() -> int:
	return _tab_buttons.size()


func tab_button(index: int) -> Button:
	return _tab_buttons[index] if index >= 0 and index < _tab_buttons.size() else null


func buttons_map() -> Dictionary[String, ProductionButton]:
	return _buttons


func is_button_disabled(def_id: String) -> bool:
	var tile: ProductionButton = _buttons.get(def_id)
	return tile != null and tile.is_disabled


func is_queue_strip_visible() -> bool:
	return _queue_panel.visible


## Handles F2-F7 tab hotkeys and Q/W/E/T/Y/U/I/O/F/G build hotkeys (Shift cancels).
func handle_key(key: InputEventKey) -> bool:
	for i: int in TAB_KEYCODES.size():
		if key.keycode == TAB_KEYCODES[i]:
			select_tab(i)
			return true
	var defs: Array = _tab_def_order[_active_tab]
	for slot: int in BUILD_KEYCODES.size():
		if key.keycode == BUILD_KEYCODES[slot] and slot < defs.size():
			var did := str(defs[slot])
			if key.shift_pressed:
				cancel_requested.emit(did)
			else:
				build_requested.emit(did)
			return true
	return false


func refresh(sim: Sim, p: PlayerState) -> void:
	for id: String in _buttons:
		_buttons[id].update_state(p, Rules.get_def(id))
	for pid: String in _strike_cards:
		_update_strike_card(sim, p, pid, _strike_cards[pid])
	_refresh_queue_strip(p)
	_refresh_tab_badges(sim, p)


func _make_bar(height: float) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0.0, height)
	bar.max_value = 100.0
	return bar


func _populate_strikes(box: VBoxContainer, faction: String) -> void:
	for pid: String in RulesStrikes.powers_for(faction):
		var spec := RulesStrikes.power_def(pid)
		var card := PanelContainer.new()
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		card.mouse_entered.connect(item_event.emit.bind("hover", pid, true))
		card.mouse_exited.connect(item_event.emit.bind("unhover", pid, true))
		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 8)
		card.add_child(hbox)
		var icon_frame := PanelContainer.new()
		icon_frame.custom_minimum_size = Vector2(56.0, 56.0)
		var recess := UiTheme.make_box(UiTheme.COL_BG_RECESSED, UiTheme.COL_BORDER_SUBTLE, 1, 2, 1)
		icon_frame.add_theme_stylebox_override("panel", recess)
		icon_frame.add_child(UiTheme.make_icon(UiTheme.icon_for_strike(pid)))
		hbox.add_child(icon_frame)
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 3)
		hbox.add_child(col)
		var name_lbl := Label.new()
		name_lbl.text = str(spec.get("name", pid))
		col.add_child(UiTheme.style_label(name_lbl, 13))
		var status_lbl := UiTheme.style_label(Label.new(), 11, UiTheme.COL_TEXT_MUTED)
		col.add_child(status_lbl)
		var bar := _make_bar(8.0)
		col.add_child(bar)
		var btn := Button.new()
		btn.text = "Launch"
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 11)
		btn.tooltip_text = "%s\n%s" % [str(spec["name"]), str(spec["description"])]
		btn.mouse_entered.connect(item_event.emit.bind("hover", pid, true))
		btn.pressed.connect(_on_strike_btn.bind(pid))
		col.add_child(btn)
		box.add_child(card)
		_strike_cards[pid] = {"card": card, "status": status_lbl, "bar": bar, "btn": btn}


func _on_tile_ev(did: String, kind: String) -> void:
	item_event.emit(kind, did, false)


func _on_strike_btn(pid: String) -> void:
	item_event.emit("inspect", pid, true)
	strike_requested.emit(pid)


func _update_strike_card(sim: Sim, p: PlayerState, pid: String, entry: Dictionary) -> void:
	var spec := RulesStrikes.power_def(pid)
	var req := str(spec.get("building", ""))
	var ready := SimStrikes.is_ready(sim, p.id, pid)
	var card := entry["card"] as PanelContainer
	var status_lbl := entry["status"] as Label
	var bar := entry["bar"] as ProgressBar
	var btn := entry["btn"] as Button
	if int(p.owned.get(req, 0)) <= 0:
		var rdef := Rules.get_def(req)
		var rname := rdef.name_for(p.faction) if rdef != null else req
		status_lbl.text = "LOCKED - Requires %s" % rname
		status_lbl.add_theme_color_override("font_color", UiTheme.COL_TEXT_DIM)
		bar.value = 0.0
		btn.text = "Locked"
		btn.disabled = true
		var lsb := UiTheme.make_box(UiTheme.COL_BG_TILE_LOCKED, UiTheme.COL_BORDER_LOCKED, 1, 2, 1)
		card.add_theme_stylebox_override("panel", lsb)
		return
	if ready:
		var col := UiTheme.COL_CREDITS if bool(spec["superweapon"]) else UiTheme.COL_READY
		status_lbl.text = "READY - Click Launch, then target map"
		status_lbl.add_theme_color_override("font_color", col)
		bar.value = 100.0
		bar.add_theme_stylebox_override("fill", UiTheme.make_bar_fill(col))
		btn.text = "ARM STRIKE"
		btn.disabled = false
		card.add_theme_stylebox_override("panel", UiTheme.make_box(Color(0.11, 0.21, 0.16), col, 2))
		return
	var total := maxi(int(spec["cooldown"]), 1)
	var rem := int(p.power_cooldowns.get(pid, total))
	var secs := Fx.div(rem + Rules.TICKS_PER_SECOND - 1, Rules.TICKS_PER_SECOND)
	var cd := "%d:%02d" % [Fx.div(secs, 60), secs % 60]
	status_lbl.text = "Recharging  %s" % cd
	status_lbl.add_theme_color_override("font_color", UiTheme.COL_TEXT_MUTED)
	bar.value = clampf(100.0 * float(total - rem) / float(total), 0.0, 100.0)
	bar.add_theme_stylebox_override("fill", UiTheme.make_bar_fill(_accent))
	btn.text = cd
	btn.disabled = true
	var sb := UiTheme.make_box(UiTheme.COL_BG_TILE, UiTheme.COL_BORDER)
	card.add_theme_stylebox_override("panel", sb)


func _refresh_queue_strip(p: PlayerState) -> void:
	var entries: Array[Dictionary] = []
	if p.ready_structure != "":
		entries.append({"id": p.ready_structure, "pct": 100, "count": 1, "ready": true})
	for cat: int in SimEconomy.QUEUES:
		var q := p.queue(cat)
		if not q.is_empty():
			var item := {"id": str(q[0]), "pct": p.progress_percent(cat), "count": q.size()}
			item["ready"] = false
			entries.append(item)
	_queue_panel.visible = not entries.is_empty()
	if entries.is_empty():
		_last_queue_sig = ""
		return
	var sig := ""
	for e: Dictionary in entries:
		sig += "%s:%d:%d:%s|" % [str(e["id"]), int(e["pct"]), int(e["count"]), str(e["ready"])]
	if sig == _last_queue_sig:
		return
	_last_queue_sig = sig
	for child: Node in _queue_row.get_children():
		child.queue_free()
	for e: Dictionary in entries:
		var did := str(e["id"])
		var ready := bool(e["ready"])
		var chip := UiTheme.make_queue_chip(
			p,
			e,
			_accent,
			func() -> void: cancel_requested.emit(did),
			func(ev: InputEvent) -> void: _on_chip_input(ev, did, ready)
		)
		_queue_row.add_child(chip)


func _on_chip_input(ev: InputEvent, did: String, ready: bool) -> void:
	var mb := ev as InputEventMouseButton
	if mb == null or not mb.pressed:
		return
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		cancel_requested.emit(did)
	elif mb.button_index == MOUSE_BUTTON_LEFT:
		if ready:
			build_requested.emit(did)
		else:
			for i: int in _tab_def_order.size():
				if _tab_def_order[i].has(did):
					select_tab(i)
					return


func _refresh_tab_badges(sim: Sim, p: PlayerState) -> void:
	for i: int in TABS.size():
		var suffix := ""
		if bool(TABS[i]["strikes"]):
			for pid: String in RulesStrikes.powers_for(p.faction):
				if SimStrikes.is_ready(sim, p.id, pid):
					suffix = " *"
					break
		else:
			for did_v: Variant in _tab_def_order[i]:
				var did := str(did_v)
				if p.ready_structure == did:
					suffix = " !"
					break
				var def := Rules.get_def(did)
				if def != null and p.queue(Rules.queue_of(def)).has(did):
					suffix = " *"
		_tab_buttons[i].text = str(TABS[i]["name"]) + suffix
	_refresh_tab_styles()


func _refresh_tab_styles() -> void:
	for i: int in _tab_buttons.size():
		var btn := _tab_buttons[i]
		var sel := i == _active_tab
		var bg := Color(0.16, 0.24, 0.34) if sel else UiTheme.COL_BG_TILE
		var sb := UiTheme.make_box(bg, _accent if sel else UiTheme.COL_BORDER_SUBTLE, 1, 2, 1, 4, 3)
		if sel:
			sb.border_width_top = 2
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_color_override(
			"font_color", UiTheme.COL_TEXT_PRIMARY if sel else UiTheme.COL_TEXT_MUTED
		)
