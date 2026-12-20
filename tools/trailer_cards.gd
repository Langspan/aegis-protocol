## Animated military-industrial typography cards for the Aegis Protocol launch trailer.
## Loads OFL fonts from a provided directory (fallback to ThemeDB.fallback_font) and renders
## crisp tracked-out headlines, tactical grids, corner brackets, and smooth alpha/scale reveals.
extends Control

const BG_SLATE := Color(0.028, 0.036, 0.048, 1.0)
const GRID_LINE := Color(0.18, 0.28, 0.38, 0.14)
const GRID_ACCENT := Color(0.24, 0.42, 0.58, 0.22)
const AMBER := Color(0.96, 0.66, 0.18, 1.0)
const ALERT_RED := Color(0.95, 0.24, 0.20, 1.0)
const STEEL_WHITE := Color(0.95, 0.97, 0.99, 1.0)
const SUB_COLOR := Color(0.68, 0.78, 0.88, 1.0)

var _mode := ""
var _t := 0.0
var _dur := 1.5
var _font_head: Font
var _font_sub: Font
var _font_mono: Font
var _embers: Array[Dictionary] = []


## Configures the card mode, duration, and font directory, then resets playback to t=0.
func configure(mode: String, duration_s: float, font_dir: String) -> void:
	_mode = mode
	_dur = maxf(duration_s, 0.25)
	_t = 0.0
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_font_head = _load_font(font_dir, "ChakraPetch-Bold.ttf", "BarlowCondensed-Bold.ttf")
	_font_sub = _load_font(font_dir, "BarlowCondensed-SemiBold.ttf", "BarlowCondensed-Bold.ttf")
	_font_mono = _load_font(font_dir, "ShareTechMono-Regular.ttf", "BarlowCondensed-Medium.ttf")
	_init_embers()
	queue_redraw()


## Advances the card clock to exact time `sec` and schedules a redraw.
func set_time(sec: float) -> void:
	_t = clampf(sec, 0.0, _dur)
	queue_redraw()


func _load_font(font_dir: String, primary: String, fallback: String) -> Font:
	for name: String in [primary, fallback]:
		if font_dir == "":
			continue
		var path := font_dir.path_join(name)
		if FileAccess.file_exists(path):
			var ff := FontFile.new()
			if ff.load_dynamic_font(path) == OK:
				return ff
	return ThemeDB.fallback_font


func _init_embers() -> void:
	_embers.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 42019
	for i: int in 42:
		(
			_embers
			. append(
				{
					"x": rng.randf(),
					"y": rng.randf(),
					"vx": rng.randf_range(-0.018, 0.024),
					"vy": rng.randf_range(-0.055, -0.016),
					"r": rng.randf_range(1.2, 3.4),
					"a": rng.randf_range(0.18, 0.65),
				}
			)
		)


func _draw() -> void:
	var w := size.x
	var h := size.y
	draw_rect(Rect2(Vector2.ZERO, size), BG_SLATE, true)
	var is_alert := _mode == "c04_strategic_strike"
	var accent := ALERT_RED if is_alert else AMBER
	_draw_tactical_bg(w, h, accent, is_alert)
	if _mode == "s16_title_card" or _mode == "s16_social_title":
		_draw_end_title(w, h, _mode == "s16_social_title")
	else:
		_draw_intertitle(w, h, accent, is_alert)


func _draw_tactical_bg(w: float, h: float, accent: Color, is_alert: bool) -> void:
	var step := 64.0
	var drift := _t * 14.0
	for gx: int in int(w / step) + 2:
		var x := fmod(float(gx) * step + drift * 0.25, w + step) - step * 0.5
		draw_line(Vector2(x, 0.0), Vector2(x, h), GRID_LINE, 1.0)
	for gy: int in int(h / step) + 2:
		var y := float(gy) * step
		draw_line(Vector2(0.0, y), Vector2(w, y), GRID_LINE, 1.0)
	# WHY: subtle horizontal radar sweep band gives the dark slate authentic ops-room depth.
	var sweep_y := fmod(_t * 210.0, h + 180.0) - 90.0
	draw_rect(Rect2(0.0, sweep_y, w, 90.0), Color(accent.r, accent.g, accent.b, 0.045), true)
	draw_line(
		Vector2(0.0, sweep_y + 90.0),
		Vector2(w, sweep_y + 90.0),
		Color(accent.r, accent.g, accent.b, 0.16),
		1.5
	)
	for em: Dictionary in _embers:
		var ex := fposmod(float(em["x"]) + float(em["vx"]) * _t, 1.0) * w
		var ey := fposmod(float(em["y"]) + float(em["vy"]) * _t, 1.0) * h
		var ea := float(em["a"]) * (0.65 + 0.35 * sin(_t * 5.0 + ex * 0.02))
		var ecol := Color(accent.r, accent.g * 0.85, accent.b * 0.6, ea)
		draw_circle(Vector2(ex, ey), float(em["r"]), ecol)
	if is_alert:
		var pulse := 0.08 + 0.07 * sin(_t * 18.0)
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.75, 0.08, 0.06, pulse), true)
	_draw_vignette_bars(w, h)
	_draw_corner_brackets(w, h, accent)


func _draw_vignette_bars(w: float, h: float) -> void:
	var steps := 14
	for i: int in steps:
		var frac := 1.0 - float(i) / float(steps)
		var a := frac * frac * 0.58
		var band := h * 0.16 / float(steps)
		draw_rect(Rect2(0.0, float(i) * band, w, band + 1.0), Color(0.0, 0.0, 0.0, a), true)
		draw_rect(Rect2(0.0, h - float(i + 1) * band, w, band + 1.0), Color(0.0, 0.0, 0.0, a), true)


func _draw_corner_brackets(w: float, h: float, accent: Color) -> void:
	var mx := 96.0
	var my := 152.0 if _mode != "s16_social_title" else 76.0
	var arm := 34.0
	var col := Color(accent.r, accent.g, accent.b, 0.55)
	var corners: Array[Array] = [
		[Vector2(mx, my), Vector2(1.0, 0.0), Vector2(0.0, 1.0)],
		[Vector2(w - mx, my), Vector2(-1.0, 0.0), Vector2(0.0, 1.0)],
		[Vector2(mx, h - my), Vector2(1.0, 0.0), Vector2(0.0, -1.0)],
		[Vector2(w - mx, h - my), Vector2(-1.0, 0.0), Vector2(0.0, -1.0)],
	]
	for c: Array in corners:
		var p: Vector2 = c[0]
		var dx: Vector2 = c[1]
		var dy: Vector2 = c[2]
		draw_line(p, p + dx * arm, col, 2.0, true)
		draw_line(p, p + dy * arm, col, 2.0, true)


func _draw_intertitle(w: float, h: float, accent: Color, is_alert: bool) -> void:
	var copy := _intertitle_copy(_mode)
	var head := str(copy["head"])
	var sub := str(copy["sub"])
	var tag := str(copy["tag"])
	var fade_in := smoothstep(0.0, 0.22, _t)
	var fade_out := 1.0 - smoothstep(_dur - 0.20, _dur, _t)
	var alpha := fade_in * fade_out
	var cy := h * 0.50
	var rule_w := lerpf(40.0, 560.0, smoothstep(0.04, 0.34, _t))
	var head_col := Color(STEEL_WHITE.r, STEEL_WHITE.g, STEEL_WHITE.b, alpha)
	var acc_col := Color(accent.r, accent.g, accent.b, alpha)
	var sub_col := Color(SUB_COLOR.r, SUB_COLOR.g, SUB_COLOR.b, alpha * 0.92)

	_draw_tracked_center(_font_mono, tag, Vector2(w * 0.5, cy - 86.0), 20, 6.0, acc_col)
	var head_size := 104 if not is_alert else 110
	var track := lerpf(26.0, 14.0, smoothstep(0.0, 0.38, _t))
	_draw_tracked_center(_font_head, head, Vector2(w * 0.5, cy + 16.0), head_size, track, head_col)
	draw_line(
		Vector2(w * 0.5 - rule_w * 0.5, cy + 44.0),
		Vector2(w * 0.5 + rule_w * 0.5, cy + 44.0),
		acc_col,
		3.0,
		true
	)
	_draw_tracked_center(_font_mono, sub, Vector2(w * 0.5, cy + 84.0), 22, 4.0, sub_col)


func _draw_end_title(w: float, h: float, compact: bool) -> void:
	var fade_out := 1.0 - smoothstep(_dur - 0.65, _dur, _t)
	var a_title := smoothstep(0.18, 0.65, _t) * fade_out
	var a_tag := smoothstep(1.35, 1.95, _t) * fade_out
	var a_url := smoothstep(2.25, 2.85, _t) * fade_out
	var cy := h * 0.46
	var rule_w := lerpf(40.0, 740.0 if not compact else 560.0, smoothstep(0.28, 1.10, _t))
	var title_sz := 124 if not compact else 90
	var sub_sz := 42 if not compact else 34
	var url_sz := 26 if not compact else 22
	var track := lerpf(32.0, 18.0 if not compact else 12.0, smoothstep(0.18, 0.95, _t))

	var top_col := Color(AMBER.r, AMBER.g, AMBER.b, a_title * 0.9)
	_draw_tracked_center(
		_font_mono,
		"OPERATIONAL COMMAND // REAL-TIME STRATEGY",
		Vector2(w * 0.5, cy - 116.0),
		19,
		5.0,
		top_col
	)
	var glow_col := Color(0.45, 0.72, 1.0, a_title * 0.18)
	_draw_tracked_center(
		_font_head, "AEGIS PROTOCOL", Vector2(w * 0.5, cy + 10.0), title_sz + 2, track, glow_col
	)
	var main_col := Color(STEEL_WHITE.r, STEEL_WHITE.g, STEEL_WHITE.b, a_title)
	_draw_tracked_center(
		_font_head, "AEGIS PROTOCOL", Vector2(w * 0.5, cy + 10.0), title_sz, track, main_col
	)
	draw_line(
		Vector2(w * 0.5 - rule_w * 0.5, cy + 44.0),
		Vector2(w * 0.5 + rule_w * 0.5, cy + 44.0),
		Color(AMBER.r, AMBER.g, AMBER.b, a_title),
		3.0,
		true
	)
	var sub_col := Color(0.88, 0.92, 0.96, a_tag)
	_draw_tracked_center(
		_font_sub, "COMMAND THE MODERN WAR", Vector2(w * 0.5, cy + 108.0), sub_sz, 11.0, sub_col
	)
	var pill_w := 640.0 if not compact else 520.0
	var pill_rect := Rect2(w * 0.5 - pill_w * 0.5, cy + 150.0, pill_w, 52.0)
	draw_rect(pill_rect, Color(0.08, 0.13, 0.19, a_url * 0.85), true)
	draw_rect(pill_rect, Color(AMBER.r, AMBER.g, AMBER.b, a_url * 0.75), false, 1.5)
	_draw_tracked_center(
		_font_mono,
		"github.com/Langspan/aegis-protocol",
		Vector2(w * 0.5, cy + 185.0),
		url_sz,
		2.5,
		Color(STEEL_WHITE.r, STEEL_WHITE.g, STEEL_WHITE.b, a_url)
	)
	_draw_tracked_center(
		_font_mono,
		"OPEN-SOURCE  ·  FREE TO PLAY  ·  GODOT 4",
		Vector2(w * 0.5, cy + 236.0),
		18,
		4.0,
		Color(SUB_COLOR.r, SUB_COLOR.g, SUB_COLOR.b, a_url * 0.85)
	)


func _draw_tracked_center(
	font: Font, text: String, center: Vector2, fsize: int, tracking: float, col: Color
) -> void:
	if col.a <= 0.005 or text.is_empty():
		return
	var total := 0.0
	var widths: Array[float] = []
	for i: int in text.length():
		var ch := text.substr(i, 1)
		var cw := font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
		widths.append(cw)
		total += cw
	total += tracking * float(maxi(text.length() - 1, 0))
	var x := center.x - total * 0.5
	var shadow := Color(0.0, 0.0, 0.0, col.a * 0.65)
	for i: int in text.length():
		var ch := text.substr(i, 1)
		draw_string(font, Vector2(x + 2.0, center.y + 3.0), ch, 0, -1, fsize, shadow)
		draw_string(font, Vector2(x, center.y), ch, 0, -1, fsize, col)
		x += widths[i] + tracking


func _intertitle_copy(mode: String) -> Dictionary:
	match mode:
		"c01_world_at_war":
			return {
				"tag": "FLASHPOINT // GLOBAL ESCALATION",
				"head": "THE WORLD IS AT WAR",
				"sub": "THREE THEATERS  ·  REAL-TIME FRONTS  ·  TOTAL LOGISTICS",
			}
		"c02_build_harvest":
			return {
				"tag": "CLASSIC BASE-BUILDING RTS",
				"head": "BUILD. HARVEST. DOMINATE.",
				"sub": "DEPLOY MCV  ·  PUMP OIL  ·  COMMAND PRESENT-DAY FORCES",
			}
		"c03_combined_arms":
			return {
				"tag": "COMBINED ARMS DOCTRINE",
				"head": "COMBINED ARMS",
				"sub": "ARMOR  ·  HOT DROPS  ·  STEALTH AIR  ·  DRONES  ·  ELECTRONIC WARFARE",
			}
		"c04_strategic_strike":
			return {
				"tag": "PRIORITY ALERT // TIER 4 AUTHORIZED",
				"head": "STRATEGIC STRIKE",
				"sub": "B-2 SPIRIT STEALTH BOMBER  ·  ISKANDER-M BALLISTIC MISSILE",
			}
		_:
			return {"tag": "AEGIS PROTOCOL", "head": "AEGIS PROTOCOL", "sub": ""}
