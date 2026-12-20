## Animated military-industrial end title card for the Aegis Protocol launch trailer.
## Loads free SIL OFL fonts from a provided directory (fallback to ThemeDB.fallback_font) and
## renders a crisp impact-synced title reveal over a dark tactical slate.
extends Control

const BG_SLATE := Color(0.024, 0.032, 0.042, 1.0)
const GRID_LINE := Color(0.18, 0.28, 0.38, 0.12)
const AMBER := Color(0.95, 0.64, 0.16, 1.0)
const STEEL_WHITE := Color(0.95, 0.97, 0.99, 1.0)
const SUB_COLOR := Color(0.68, 0.78, 0.88, 1.0)

var _mode := ""
var _t := 0.0
var _dur := 6.5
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
	for fname: String in [primary, fallback]:
		if font_dir == "":
			continue
		var path := font_dir.path_join(fname)
		if FileAccess.file_exists(path):
			var ff := FontFile.new()
			if ff.load_dynamic_font(path) == OK:
				return ff
	return ThemeDB.fallback_font


func _init_embers() -> void:
	_embers.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 42019
	for i: int in 38:
		(
			_embers
			. append(
				{
					"x": rng.randf(),
					"y": rng.randf(),
					"vx": rng.randf_range(-0.016, 0.022),
					"vy": rng.randf_range(-0.048, -0.014),
					"r": rng.randf_range(1.1, 3.0),
					"a": rng.randf_range(0.16, 0.52),
				}
			)
		)


func _draw() -> void:
	var w := size.x
	var h := size.y
	draw_rect(Rect2(Vector2.ZERO, size), BG_SLATE, true)
	var compact := _mode.ends_with("social_title")
	_draw_tactical_bg(w, h, AMBER, compact)
	_draw_end_title(w, h, compact)


func _draw_tactical_bg(w: float, h: float, accent: Color, compact: bool) -> void:
	var step := 64.0
	var drift := _t * 12.0
	for gx: int in int(w / step) + 2:
		var x := fmod(float(gx) * step + drift * 0.25, w + step) - step * 0.5
		draw_line(Vector2(x, 0.0), Vector2(x, h), GRID_LINE, 1.0)
	for gy: int in int(h / step) + 2:
		var y := float(gy) * step
		draw_line(Vector2(0.0, y), Vector2(w, y), GRID_LINE, 1.0)
	var sweep_y := fmod(_t * 190.0, h + 180.0) - 90.0
	draw_rect(Rect2(0.0, sweep_y, w, 86.0), Color(accent.r, accent.g, accent.b, 0.038), true)
	draw_line(
		Vector2(0.0, sweep_y + 86.0),
		Vector2(w, sweep_y + 86.0),
		Color(accent.r, accent.g, accent.b, 0.14),
		1.5
	)
	for em: Dictionary in _embers:
		var ex := fposmod(float(em["x"]) + float(em["vx"]) * _t, 1.0) * w
		var ey := fposmod(float(em["y"]) + float(em["vy"]) * _t, 1.0) * h
		var ea := float(em["a"]) * (0.65 + 0.35 * sin(_t * 4.5 + ex * 0.02))
		var ecol := Color(accent.r, accent.g * 0.85, accent.b * 0.55, ea)
		draw_circle(Vector2(ex, ey), float(em["r"]), ecol)
	_draw_vignette_bars(w, h)
	_draw_corner_brackets(w, h, accent, compact)


func _draw_vignette_bars(w: float, h: float) -> void:
	var steps := 14
	for i: int in steps:
		var frac := 1.0 - float(i) / float(steps)
		var a := frac * frac * 0.62
		var band := h * 0.16 / float(steps)
		draw_rect(Rect2(0.0, float(i) * band, w, band + 1.0), Color(0.0, 0.0, 0.0, a), true)
		draw_rect(Rect2(0.0, h - float(i + 1) * band, w, band + 1.0), Color(0.0, 0.0, 0.0, a), true)


func _draw_corner_brackets(w: float, h: float, accent: Color, compact: bool) -> void:
	var mx := 96.0
	var my := 76.0 if compact else 148.0
	var arm := 34.0
	var col := Color(accent.r, accent.g, accent.b, 0.52)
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


func _draw_end_title(w: float, h: float, compact: bool) -> void:
	var fade_out := 1.0 - smoothstep(_dur - 0.70, _dur, _t)
	# WHY: snappy 0.04-0.18 s lock-in lands squarely on the clean logo impact hit.
	var a_title := smoothstep(0.02, 0.18, _t) * fade_out
	var a_tag := smoothstep(0.95, 1.55, _t) * fade_out
	var a_url := smoothstep(1.85, 2.45, _t) * fade_out
	var cy := h * 0.46
	var rule_w := lerpf(40.0, 740.0 if not compact else 560.0, smoothstep(0.06, 0.58, _t))
	var title_sz := 124 if not compact else 90
	var sub_sz := 42 if not compact else 34
	var url_sz := 26 if not compact else 22
	var track := lerpf(34.0, 18.0 if not compact else 12.0, smoothstep(0.02, 0.48, _t))

	var top_col := Color(AMBER.r, AMBER.g, AMBER.b, a_title * 0.90)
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
