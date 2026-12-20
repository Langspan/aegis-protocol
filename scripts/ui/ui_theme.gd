## Dark industrial military UI theme, StyleBox builders, semantic colors, and
## cached 3D portrait icon lookup for Sidebar, Hud, and SpectatePanel.
class_name UiTheme
extends RefCounted

const THEME_PATH := "res://assets/ui/aegis_theme.tres"
const SHELL_STYLE_PATH := "res://assets/ui/styles/panel_shell.tres"
const CARD_STYLE_PATH := "res://assets/ui/styles/panel_card.tres"
const RECESSED_STYLE_PATH := "res://assets/ui/styles/panel_recessed.tres"
const ICON_DIR := "res://assets/ui/icons"

const COL_BG_SHELL := Color(0.067, 0.086, 0.114, 0.96)
const COL_BG_CARD := Color(0.098, 0.125, 0.165, 1.0)
const COL_BG_RECESSED := Color(0.043, 0.059, 0.082, 1.0)
const COL_BG_TILE := Color(0.118, 0.153, 0.200, 1.0)
const COL_BG_TILE_HOVER := Color(0.157, 0.212, 0.282, 1.0)
const COL_BG_TILE_LOCKED := Color(0.075, 0.094, 0.118, 0.92)

const COL_BORDER := Color(0.20, 0.27, 0.35, 1.0)
const COL_BORDER_SUBTLE := Color(0.15, 0.20, 0.27, 1.0)
const COL_BORDER_LOCKED := Color(0.14, 0.18, 0.22, 0.85)

const COL_TEXT_PRIMARY := Color(0.93, 0.96, 0.99, 1.0)
const COL_TEXT_MUTED := Color(0.62, 0.70, 0.78, 1.0)
const COL_TEXT_DIM := Color(0.45, 0.51, 0.58, 1.0)
const COL_CREDITS := Color(0.98, 0.80, 0.28, 1.0)
const COL_POWER_OK := Color(0.26, 0.86, 0.48, 1.0)
const COL_POWER_WARN := Color(0.96, 0.72, 0.18, 1.0)
const COL_ALERT := Color(0.95, 0.28, 0.24, 1.0)
const COL_READY := Color(0.22, 0.88, 0.46, 1.0)
const COL_PROGRESS := Color(0.28, 0.72, 0.98, 1.0)
const ICON_FALLBACK_DEF := {
	"basij_militia": "rifleman",
	"irgc_infantry": "rifleman",
	"toophan_team": "rocket_soldier",
	"quds_commando": "spetsnaz",
	"zu23_technical": "scout_car",
	"boragh_ifv": "ifv",
	"zulfiqar": "t90m",
	"karrar": "t90m",
	"fajr5": "rocket_artillery",
	"fateh110": "strategic_ru",
	"shahed136": "geran",
	"mohajer6": "reaper",
	"ababil3": "reaper",
	"kowsar": "su34",
	"bavar373": "sam_site",
	"strategic_ir": "strategic_ru",
}
const ICON_FALLBACK_STRIKE := {"qiam_strike": "kinzhal", "shahab3": "iskander"}

static var _base_theme: Theme
static var _icon_cache: Dictionary[String, Texture2D] = {}


## Clears cached textures and theme instances (for clean headless test exit).
static func clear_cache() -> void:
	_base_theme = null
	_icon_cache.clear()


## Loads the shared Aegis dark industrial Theme resource.
static func load_theme() -> Theme:
	if _base_theme == null and ResourceLoader.exists(THEME_PATH):
		_base_theme = load(THEME_PATH) as Theme
	if _base_theme == null:
		_base_theme = Theme.new()
	return _base_theme


## Returns a duplicated Theme tinted with the given team accent color for hovers/focus.
static func for_team(team_color: Color) -> Theme:
	var t := load_theme().duplicate() as Theme
	var accent := team_accent(team_color)
	var hover := make_box(COL_BG_TILE_HOVER, accent, 1, 2, 2)
	hover.set_content_margin_all(5.0)
	var press := make_box(Color(0.086, 0.118, 0.161, 1.0), accent.darkened(0.15), 1, 2, 1)
	press.border_width_top = 2
	press.border_width_bottom = 1
	press.set_content_margin_all(5.0)
	t.set_stylebox("hover", "Button", hover)
	t.set_stylebox("focus", "Button", hover)
	t.set_stylebox("pressed", "Button", press)
	return t


## High-contrast UI accent derived from a player's team color.
static func team_accent(team_color: Color) -> Color:
	return team_color.lightened(0.22)


## Builds a machined StyleBoxFlat with crisp borders, subtle bevel, and padding.
static func make_box(
	bg: Color,
	border: Color,
	border_w: int = 1,
	radius: int = 2,
	bottom_bevel: int = 1,
	pad_x: float = 6.0,
	pad_y: float = 5.0
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = border_w
	sb.border_width_top = border_w
	sb.border_width_right = border_w
	sb.border_width_bottom = maxi(border_w, bottom_bevel)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


## Builds a dark card with a colored left accent stripe (used for headers, toasts, cards).
static func make_accent_card(
	bg: Color, accent: Color, stripe_w: int = 3, pad_x: float = 8.0, pad_y: float = 6.0
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = accent
	sb.border_width_left = stripe_w
	sb.border_width_top = 0
	sb.border_width_right = 0
	sb.border_width_bottom = 0
	sb.set_corner_radius_all(2)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.35)
	sb.shadow_size = 2
	sb.shadow_offset = Vector2(0.0, 1.0)
	return sb


## Builds a progress bar fill StyleBoxFlat with a crisp top highlight edge.
static func make_bar_fill(fill_color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill_color
	sb.border_width_top = 1
	sb.border_color = fill_color.lightened(0.30)
	sb.set_corner_radius_all(1)
	return sb


## Builds the sidebar outer shell StyleBoxFlat with a team-colored top accent rule.
static func make_shell(accent: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_BG_SHELL
	sb.border_color = accent.darkened(0.25)
	sb.border_width_left = 2
	sb.border_width_top = 3
	sb.border_width_right = 0
	sb.border_width_bottom = 0
	sb.content_margin_left = 8.0
	sb.content_margin_right = 8.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 8.0
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.5)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(-2.0, 0.0)
	return sb


## Cached 3D portrait icon texture for a unit or building def id + faction.
static func icon_for_def(def_id: String, faction: String = "usa") -> Texture2D:
	var key := "%s:%s" % [def_id, faction]
	if _icon_cache.has(key):
		return _icon_cache[key]
	var tex := _resolve_icon(def_id, faction)
	if tex == null:
		var def := Rules.get_def(def_id)
		var fallback_id := ""
		if def != null and def.base_def_id != "":
			fallback_id = def.base_def_id
		elif ICON_FALLBACK_DEF.has(def_id):
			fallback_id = str(ICON_FALLBACK_DEF[def_id])
		if fallback_id != "":
			tex = _resolve_icon(fallback_id, faction)
	_icon_cache[key] = tex
	return tex


static func _resolve_icon(def_id: String, faction: String) -> Texture2D:
	var base := Rules.base_faction_of(faction)
	var tex: Texture2D = null
	if base == "russia" or base == "iran":
		tex = _load_texture("%s/%s_russia.png" % [ICON_DIR, def_id])
	if tex == null:
		tex = _load_texture("%s/%s.png" % [ICON_DIR, def_id])
	return tex


## Cached 3D portrait icon texture for a support power or superweapon.
static func icon_for_strike(power_id: String) -> Texture2D:
	var key := "strike:%s" % power_id
	if _icon_cache.has(key):
		return _icon_cache[key]
	var tex := _load_texture("%s/strike_%s.png" % [ICON_DIR, power_id])
	if tex == null and ICON_FALLBACK_STRIKE.has(power_id):
		tex = _load_texture("%s/strike_%s.png" % [ICON_DIR, str(ICON_FALLBACK_STRIKE[power_id])])
	_icon_cache[key] = tex
	return tex


static func _load_texture(path: String) -> Texture2D:
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


## Formats an integer credit figure with thousands separator ("$ 4,250").
static func format_credits(amount: int) -> String:
	var neg := amount < 0
	var s := str(absi(amount))
	var out := ""
	var n := s.length()
	for i: int in n:
		if i > 0 and (n - i) % 3 == 0:
			out += ","
		out += s[i]
	return ("-$ " if neg else "$ ") + out


## Health bar color ramp (green > 55%, amber 26-55%, red <= 25%).
static func health_color(ratio: float) -> Color:
	if ratio > 0.55:
		return Color(0.22, 0.86, 0.42, 1.0)
	if ratio > 0.25:
		return Color(0.95, 0.74, 0.18, 1.0)
	return Color(0.94, 0.25, 0.20, 1.0)


## Applies font size and color overrides to an existing Label.
static func style_label(
	lbl: Label, size: int, color: Color = COL_TEXT_PRIMARY, expand_x: bool = false
) -> Label:
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_color_override("font_color", color)
	if expand_x:
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return lbl


## Creates a configured aspect-fit TextureRect for a portrait icon.
static func make_icon(tex: Texture2D, min_size: Vector2 = Vector2.ZERO) -> TextureRect:
	var tr := TextureRect.new()
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if min_size != Vector2.ZERO:
		tr.custom_minimum_size = min_size
	tr.texture = tex
	return tr


## Formats full stats and weapon table for one selected unit or building.
static func format_unit_stats(e: Entity, owner_faction: String, armor_names: Dictionary) -> String:
	var def := e.def
	var lines: Array[String] = [
		"%s (%s)" % [def.name_for(owner_faction), Rules.faction_name(owner_faction)]
	]
	var rank_line := SimVeterancy.format_rank_line(e)
	if rank_line != "":
		lines.append(rank_line)
	var hp_line := "HP %d / %d" % [e.hp, def.max_hp]
	if e.is_suppressed():
		hp_line += " | PINNED (%d%%)" % e.suppression_percent()
	elif e.suppression > 0:
		hp_line += " | Supp %d%%" % e.suppression_percent()
	lines.append(hp_line)
	lines.append(SimVeterancy.format_armor_line(e, str(armor_names.get(def.armor, "None"))))
	var spd := Fx.div(def.speed, 2) if e.is_suppressed() else def.speed
	lines.append("Sight %d | Speed %d" % [def.sight, spd])
	if def.max_ammo > 0:
		lines.append("Ammo %d / %d" % [e.ammo, def.max_ammo])
	if def.batch_size > 1:
		lines.append("Salvo: %d drones" % def.batch_size)
	if def.ew_radius > 0:
		var state := "DEPLOYED" if e.deployed else "packed"
		lines.append("EW Jam: %d cells (%s)" % [Fx.div(def.ew_radius, Fx.ONE), state])
	if e.jammed_ticks > 0:
		lines.append("JAMMED - returning to base")
	if def.carry_capacity > 0:
		var ctxt := (
			"empty (0/%d)" % def.carry_capacity
			if e.passengers.is_empty()
			else e.passengers[0].def.name_for(owner_faction)
		)
		lines.append("Cargo: " + ctxt)
	if e.repairing:
		lines.append("Repairing...")
	if not def.weapons.is_empty():
		lines.append("Weapons:")
		for w: WeaponDef in def.weapons:
			var dmg := SimVeterancy.weapon_damage_for(e, w)
			var dtxt := "%dx%d" % [dmg, w.burst] if w.burst > 1 else "%d" % dmg
			var rng := float(w.weapon_range) / float(Fx.ONE)
			var rate := (
				float(w.burst * Rules.TICKS_PER_SECOND) / float(SimVeterancy.weapon_cycle_for(e, w))
			)
			lines.append("- %s" % w.name_for(owner_faction))
			lines.append("  Dmg %s | Pen %d | Rng %.1f | %.1f/s" % [dtxt, w.penetration, rng, rate])
	if def.description != "":
		lines.append(def.description)
	return "\n".join(lines)


## True when a building consumes power and its owner is currently in low power.
static func is_building_unpowered(sim: Sim, entity: Entity) -> bool:
	if sim == null or not entity.is_building() or entity.owner < 0 or entity.def.power >= 0:
		return false
	return sim.players[entity.owner].low_power()


## Production progress in [0.0, 1.0] if this building's producer type is active, or -1.0.
static func building_production_ratio(sim: Sim, entity: Entity) -> float:
	if sim == null or not entity.is_building() or entity.owner < 0:
		return -1.0
	var p: PlayerState = sim.players[entity.owner]
	for cat: int in SimEconomy.QUEUES:
		var fid := p.front(cat)
		if fid == "":
			continue
		var fdef := Rules.get_def(fid)
		if fdef != null and fdef.produced_by == entity.def.id:
			return float(p.progress_percent(cat)) / 100.0
	return -1.0


## True when a fuel tanker is idle or waiting empty with no reachable well.
static func is_tanker_idle(entity: Entity) -> bool:
	return (
		entity.order == Entity.Order.IDLE
		or (
			entity.order == Entity.Order.HARVEST
			and entity.harvest_state == Entity.HarvestState.SEEK
			and entity.cargo <= 0
			and entity.work_ticks > 0
		)
	)


## Builds one compact active-queue chip with portrait, progress, count, and cancel x button.
static func make_queue_chip(
	p: PlayerState, entry: Dictionary, accent: Color, on_cancel: Callable, on_input: Callable
) -> Control:
	var did := str(entry["id"])
	var ready := bool(entry["ready"])
	var pct := int(entry["pct"])
	var count := int(entry["count"])
	var border := COL_POWER_WARN if p.low_power() else accent
	if ready:
		border = COL_READY
	var chip := PanelContainer.new()
	chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chip.custom_minimum_size = Vector2(54.0, 42.0)
	chip.add_theme_stylebox_override("panel", make_box(COL_BG_TILE, border, 1, 2, 1, 3, 2))
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 2)
	chip.add_child(vbox)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 2)
	vbox.add_child(top)
	top.add_child(make_icon(icon_for_def(did, p.faction), Vector2(26.0, 24.0)))
	var info_lbl := Label.new()
	info_lbl.text = "RDY" if ready else ("%d%%" % pct if count <= 1 else "%d%%\nx%d" % [pct, count])
	top.add_child(style_label(info_lbl, 10, COL_READY if ready else COL_TEXT_PRIMARY, true))
	var xbtn := Button.new()
	xbtn.text = "x"
	xbtn.custom_minimum_size = Vector2(16.0, 16.0)
	xbtn.focus_mode = Control.FOCUS_NONE
	xbtn.add_theme_font_size_override("font_size", 10)
	var xsb := make_box(Color(0.32, 0.10, 0.10), Color(0.70, 0.24, 0.22), 1, 2, 1, 2, 0)
	xbtn.add_theme_stylebox_override("normal", xsb)
	xbtn.pressed.connect(on_cancel)
	top.add_child(xbtn)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0.0, 4.0)
	bar.max_value = 100.0
	bar.value = float(pct)
	bar.add_theme_stylebox_override("fill", make_bar_fill(border))
	vbox.add_child(bar)
	chip.gui_input.connect(on_input)
	return chip
