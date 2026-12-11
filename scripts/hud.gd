class_name Hud
extends CanvasLayer
## Menus, in-game HUD and touch controls (Android) with keyboard+mouse fallback for desktop testing.

signal play_pressed
signal restart_pressed
signal resume_pressed
signal menu_pressed
signal pause_pressed
signal quality_changed(level: int)
signal sensitivity_changed(value: float)
signal ui_click

const F_TITLE: FontFile = preload("res://assets/fonts/Creepster.woff2")
const F_BOLD: FontFile = preload("res://assets/fonts/Rajdhani-Bold.woff2")
const F_SEMI: FontFile = preload("res://assets/fonts/Rajdhani-SemiBold.woff2")
const F_NUM: FontFile = preload("res://assets/fonts/Oswald-Medium.woff2")

const RED := Color(0.88, 0.10, 0.07)
const RED_HI := Color(1.0, 0.28, 0.2)
const BRASS := Color(0.86, 0.66, 0.26)
const QUALITY_NAMES := ["LOW", "MEDIUM", "HIGH"]
const SENS_MIN := 0.3
const SENS_MAX := 3.0
const ROMAN := ["", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"]

var move_vec := Vector2.ZERO
var fire_held := false
var in_game := false
var blocked := false            # true while a pause / end panel is open
var quality := 1
var sensitivity := 1.0
var light_on := true
var crosshair_gap := 0.0

var _look := Vector2.ZERO
var _jump := false
var _reload := false
var _light := false
var _tap := false
var _joy_id := -1
var _joy_origin := Vector2.ZERO
var _joy_pos := Vector2.ZERO
var _look_id := -1
var _fire_id := -1
var _btn_ids := {}
var _is_mobile := false
var _vsize := Vector2(1280, 720)
var _time := 0.0

# in-game state mirrored from the game (see set_stats)
var _hp_frac := 1.0
var _hp_text := "100"
var _wave := 1
var _score := 0
var _left := 0
var _mag := 0
var _mag_max := 8
var _reserve := 0
var _reloading := false
var _weapon_name := ""
var _hit_marker := 0.0
var _hit_head := false
var _hit_kill := false
var _hit_dirs: Array = []       # [angle, life]
var _dmg_i := 0.0

var touch: Control
var root_menu: Control
var menu_title: Label
var menu_sub: Label
var badge: PanelContainer
var badge_value: Label
var menu_col: VBoxContainer
var credits_icon: Button
var quality_btn: Button
var pause_panel: Control
var over_panel: Control
var over_title: Label
var over_stats: Label
var credits_panel: Control
var credits_back: Button
var fade_rect: ColorRect
var vignette: ColorRect
var vignette_mat: ShaderMaterial
var banner_title: Label
var banner_sub: Label
var toast_label: Label
var info_wave: Label
var info_score: Label
var info_left: Label
var ammo_name: Label
var ammo_num: Label
var ammo_res: Label
var hp_num: Label
var sens_sliders: Array[HSlider] = []
var sens_labels: Array[Label] = []

var _sb_bar_bg: StyleBoxFlat
var _sb_bar_fill: StyleBoxFlat
var _sb_pill: StyleBoxFlat
var _flick_t := 3.0
var _flick_left := 0.0
var _toast_t := 0.0
var _banner_tw: Tween


# ================================================================ drawing helpers

static func draw_icon(ci: CanvasItem, kind: String, c: Vector2, r: float, col: Color) -> void:
	var w := maxf(2.5, r * 0.16)
	match kind:
		"back":
			ci.draw_line(c + Vector2(r * 0.75, 0), c + Vector2(-r * 0.7, 0), col, w)
			ci.draw_line(c + Vector2(-r * 0.7, 0), c + Vector2(-r * 0.05, -r * 0.65), col, w)
			ci.draw_line(c + Vector2(-r * 0.7, 0), c + Vector2(-r * 0.05, r * 0.65), col, w)
		"info":
			ci.draw_arc(c, r * 0.95, 0.0, TAU, 40, col, w)
			ci.draw_circle(c + Vector2(0, -r * 0.45), w * 0.8, col)
			ci.draw_line(c + Vector2(0, -r * 0.08), c + Vector2(0, r * 0.55), col, w)
		"pause":
			ci.draw_rect(Rect2(c + Vector2(-r * 0.5, -r * 0.6), Vector2(r * 0.3, r * 1.2)), col)
			ci.draw_rect(Rect2(c + Vector2(r * 0.2, -r * 0.6), Vector2(r * 0.3, r * 1.2)), col)
		"jump":
			for dy in [-0.32, 0.3]:
				var p := c + Vector2(0, r * dy)
				ci.draw_line(p + Vector2(-r * 0.65, r * 0.3), p + Vector2(0, -r * 0.3), col, w)
				ci.draw_line(p + Vector2(0, -r * 0.3), p + Vector2(r * 0.65, r * 0.3), col, w)
		"reload":
			var a0 := 0.9
			var a1 := a0 + 4.6
			ci.draw_arc(c, r * 0.7, a0, a1, 32, col, w)
			var p := c + Vector2(cos(a1), sin(a1)) * r * 0.7
			var tg := Vector2(-sin(a1), cos(a1))
			var nm := Vector2(cos(a1), sin(a1))
			ci.draw_colored_polygon(PackedVector2Array([p + tg * r * 0.5, p + nm * r * 0.34, p - nm * r * 0.34]), col)
		"light":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.75, -r * 0.2), c + Vector2(-r * 0.1, -r * 0.2), c + Vector2(-r * 0.1, r * 0.2), c + Vector2(-r * 0.75, r * 0.2)]), col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.1, -r * 0.32), c + Vector2(r * 0.3, -r * 0.55), c + Vector2(r * 0.3, r * 0.55), c + Vector2(-r * 0.1, r * 0.32)]), col)
			for a in [-0.45, 0.0, 0.45]:
				ci.draw_line(c + Vector2(r * 0.5, r * a * 0.8), c + Vector2(r * 0.95, r * a * 1.2), col, w * 0.8)
		"fire":
			var body := Rect2(c + Vector2(-r * 0.34, -r * 0.85), Vector2(r * 0.68, r * 1.15))
			ci.draw_rect(body, Color(0.82, 0.12, 0.08))
			ci.draw_rect(Rect2(body.position + Vector2(0, r * 0.05), Vector2(r * 0.68, r * 0.1)), Color(1, 1, 1, 0.22))
			var base := Rect2(c + Vector2(-r * 0.4, r * 0.3), Vector2(r * 0.8, r * 0.5))
			ci.draw_rect(base, BRASS)
			ci.draw_circle(c + Vector2(0, r * 0.55), r * 0.12, Color(0.25, 0.18, 0.08))
			ci.draw_rect(body, Color(1, 1, 1, 0.85), false, maxf(2.0, r * 0.07))
			ci.draw_rect(base, Color(1, 1, 1, 0.85), false, maxf(2.0, r * 0.07))
		"heart":
			ci.draw_circle(c + Vector2(-r * 0.27, -r * 0.2), r * 0.33, col)
			ci.draw_circle(c + Vector2(r * 0.27, -r * 0.2), r * 0.33, col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.58, -r * 0.05), c + Vector2(r * 0.58, -r * 0.05), c + Vector2(0, r * 0.62)]), col)
		"skull":
			ci.draw_circle(c + Vector2(0, -r * 0.1), r * 0.62, col)
			ci.draw_rect(Rect2(c + Vector2(-r * 0.35, r * 0.3), Vector2(r * 0.7, r * 0.42)), col)
			ci.draw_circle(c + Vector2(-r * 0.25, -r * 0.1), r * 0.16, Color(0, 0, 0, 0.85))
			ci.draw_circle(c + Vector2(r * 0.25, -r * 0.1), r * 0.16, Color(0, 0, 0, 0.85))


class IconBtn extends Button:
	var kind := "back"
	var col := Color(1, 1, 1, 0.95)

	func _draw() -> void:
		Hud.draw_icon(self, kind, size * 0.5, minf(size.x, size.y) * 0.3, col)


# ================================================================ construction

func _ready() -> void:
	layer = 10
	_is_mobile = OS.has_feature("mobile")
	_build()
	get_viewport().size_changed.connect(_layout)
	_layout()
	show_menu(0)


func _sbox(bg: Color, border: Color, radius := 14, bw := 3, glow := 0.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 22
	s.content_margin_right = 22
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	if glow > 0.0:
		s.shadow_color = Color(border.r, border.g, border.b, glow)
		s.shadow_size = 16
	return s


func _font(base: FontFile, spacing := 0) -> FontVariation:
	var fv := FontVariation.new()
	fv.base_font = base
	fv.spacing_glyph = spacing
	return fv


func _label(text: String, size: int, color := Color.WHITE, base: FontFile = F_BOLD, spacing := 0, parent: Node = null) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", _font(base, spacing))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	l.add_theme_constant_override("outline_size", maxi(3, size / 9))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if parent:
		parent.add_child(l)
	return l


func _button(text: String, parent: Node, cb: Callable, h := 88.0, fsize := 42, w := 540.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(w, h)
	b.add_theme_font_override("font", _font(F_BOLD, 4))
	b.add_theme_font_size_override("font_size", fsize)
	b.add_theme_color_override("font_color", Color(1, 0.93, 0.9))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	b.add_theme_constant_override("outline_size", 4)
	var n := _sbox(Color(0.24, 0.03, 0.04, 0.92), Color(0.85, 0.13, 0.1), 16, 3, 0.28)
	var hv := _sbox(Color(0.42, 0.05, 0.06, 0.96), Color(1.0, 0.3, 0.22), 16, 3, 0.5)
	var pr := _sbox(Color(0.58, 0.07, 0.08, 1.0), Color(1.0, 0.45, 0.35), 16, 3, 0.6)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", hv)
	b.add_theme_stylebox_override("pressed", pr)
	b.add_theme_stylebox_override("focus", n)
	b.resized.connect(func(): b.pivot_offset = b.size * 0.5)
	b.button_down.connect(func():
		b.create_tween().tween_property(b, "scale", Vector2(0.95, 0.95), 0.06))
	b.button_up.connect(func():
		b.create_tween().tween_property(b, "scale", Vector2.ONE, 0.1))
	b.pressed.connect(func(): ui_click.emit())
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _icon_button(kind: String, cb: Callable) -> IconBtn:
	var b := IconBtn.new()
	b.kind = kind
	b.custom_minimum_size = Vector2(84, 84)
	b.size = Vector2(84, 84)
	var n := _sbox(Color(0.05, 0.02, 0.02, 0.7), Color(1, 1, 1, 0.45), 42, 3, 0.0)
	var hv := _sbox(Color(0.3, 0.04, 0.04, 0.9), Color(1, 0.35, 0.3, 0.9), 42, 3, 0.35)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", hv)
	b.add_theme_stylebox_override("pressed", hv)
	b.add_theme_stylebox_override("focus", n)
	b.pressed.connect(func(): ui_click.emit())
	b.pressed.connect(cb)
	add_child(b)
	return b


func _panel(dim := 0.62) -> Control:
	var c := Control.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, dim)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.add_child(bg)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.add_child(cc)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	cc.add_child(vb)
	c.set_meta("box", vb)
	add_child(c)
	return c


func _knob(col: Color, ring: Color) -> ImageTexture:
	var s := 44
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var ctr := Vector2(s, s) * 0.5 - Vector2(0.5, 0.5)
	for y in s:
		for x in s:
			var d := Vector2(x, y).distance_to(ctr)
			var a := clampf(21.0 - d, 0.0, 1.0)
			var c := ring if d > 15.5 else col
			img.set_pixel(x, y, Color(c.r, c.g, c.b, a))
	return ImageTexture.create_from_image(img)


func _sens_row(parent: Node, w := 540.0) -> void:
	var pc := PanelContainer.new()
	pc.custom_minimum_size = Vector2(w, 84)
	pc.add_theme_stylebox_override("panel", _sbox(Color(0.07, 0.03, 0.03, 0.82), Color(0.5, 0.1, 0.08), 16, 2, 0.0))
	parent.add_child(pc)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 14)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	pc.add_child(hb)
	_label("SENSITIVITY", 26, Color(1, 0.9, 0.88), F_BOLD, 2, hb)
	var sl := HSlider.new()
	sl.min_value = SENS_MIN
	sl.max_value = SENS_MAX
	sl.step = 0.05
	sl.value = sensitivity
	sl.custom_minimum_size = Vector2(210, 44)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var bar := _sbox(Color(0.02, 0.02, 0.02, 0.95), Color(0.4, 0.4, 0.4, 0.6), 6, 1)
	bar.content_margin_top = 5
	bar.content_margin_bottom = 5
	var fill := _sbox(RED, RED, 6, 0)
	fill.content_margin_top = 5
	fill.content_margin_bottom = 5
	sl.add_theme_stylebox_override("slider", bar)
	sl.add_theme_stylebox_override("grabber_area", fill)
	sl.add_theme_stylebox_override("grabber_area_highlight", fill)
	var k := _knob(Color(0.96, 0.95, 0.95), RED)
	sl.add_theme_icon_override("grabber", k)
	sl.add_theme_icon_override("grabber_highlight", k)
	sl.add_theme_icon_override("grabber_disabled", k)
	hb.add_child(sl)
	var val := _label("1.0x", 28, Color(1, 1, 1), F_NUM, 0, hb)
	val.custom_minimum_size = Vector2(72, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	sl.value_changed.connect(_on_sens_changed)
	sens_sliders.append(sl)
	sens_labels.append(val)
	_refresh_sens_labels()


func _on_sens_changed(v: float) -> void:
	sensitivity = v
	_refresh_sens_labels()
	for s in sens_sliders:
		s.set_value_no_signal(v)
	sensitivity_changed.emit(v)


func _refresh_sens_labels() -> void:
	for l in sens_labels:
		l.text = "%.2fx" % sensitivity if absf(sensitivity * 10.0 - round(sensitivity * 10.0)) > 0.01 else "%.1fx" % sensitivity


func set_sensitivity(v: float) -> void:
	sensitivity = clampf(v, SENS_MIN, SENS_MAX)
	for s in sens_sliders:
		s.set_value_no_signal(sensitivity)
	_refresh_sens_labels()


func _build() -> void:
	# --- full-screen vignette + film grain (also used for the red damage flash)
	vignette = ColorRect.new()
	vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform float intensity = 0.0;
uniform float base_dark = 0.55;
uniform float grain = 0.05;
uniform float time = 0.0;
void fragment() {
	vec2 uv = UV - 0.5;
	float d = length(uv * vec2(1.0, 0.85));
	float vig = smoothstep(0.28, 0.82, d);
	vec3 red = vec3(0.62, 0.0, 0.0);
	float a = clamp(vig * base_dark + vig * intensity, 0.0, 1.0);
	vec3 vc = mix(vec3(0.0), red, clamp(intensity, 0.0, 1.0));
	float g = fract(sin(dot(FRAGCOORD.xy + vec2(time * 61.0, time * 37.0), vec2(12.9898, 78.233))) * 43758.5453);
	float ga = grain * g;
	float oa = clamp(a + ga * (1.0 - a), 0.0, 1.0);
	vec3 oc = (vc * a + vec3(g) * ga * (1.0 - a)) / max(oa, 0.0001);
	COLOR = vec4(oc, oa);
}
"""
	vignette_mat = ShaderMaterial.new()
	vignette_mat.shader = sh
	vignette.material = vignette_mat
	add_child(vignette)

	# --- in-game HUD canvas
	touch = Control.new()
	touch.set_anchors_preset(Control.PRESET_FULL_RECT)
	touch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	touch.draw.connect(_draw_touch)
	add_child(touch)
	_sb_bar_bg = _sbox(Color(0, 0, 0, 0.62), Color(1, 1, 1, 0.28), 15, 2)
	_sb_bar_fill = _sbox(RED, Color(0, 0, 0, 0), 12, 0)
	_sb_pill = _sbox(Color(0, 0, 0, 0.5), Color(1, 1, 1, 0.3), 18, 2)
	info_wave = _label("WAVE I", 46, Color(1.0, 0.32, 0.26), F_BOLD, 3, touch)
	info_score = _label("SCORE 0", 30, Color(1, 1, 1), F_SEMI, 2, touch)
	info_left = _label("LEFT 0", 28, Color(0.9, 0.85, 0.82), F_SEMI, 2, touch)
	hp_num = _label("100", 34, Color(1, 1, 1), F_NUM, 0, touch)
	ammo_name = _label("", 26, Color(0.82, 0.82, 0.84), F_SEMI, 3, touch)
	ammo_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ammo_num = _label("8", 72, Color(1, 1, 1), F_NUM, 0, touch)
	ammo_num.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ammo_res = _label("/ 24", 36, Color(0.75, 0.75, 0.78), F_NUM, 0, touch)

	toast_label = _label("", 36, Color(1, 0.88, 0.55), F_BOLD, 3, self)
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.modulate.a = 0.0
	banner_title = _label("", 124, Color(0.9, 0.1, 0.07), F_TITLE, 4, self)
	banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_title.add_theme_constant_override("outline_size", 12)
	banner_title.modulate.a = 0.0
	banner_sub = _label("", 34, Color(0.95, 0.9, 0.85), F_SEMI, 6, self)
	banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_sub.modulate.a = 0.0

	_build_menu()
	_build_pause()
	_build_over()
	_build_credits()

	fade_rect = ColorRect.new()
	fade_rect.color = Color(0, 0, 0, 0)
	fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fade_rect)


func _build_menu() -> void:
	root_menu = Control.new()
	root_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root_menu)
	menu_title = _label("ZOMBIE X", 168, Color(0.9, 0.07, 0.05), F_TITLE, 6, root_menu)
	menu_title.add_theme_constant_override("outline_size", 14)
	menu_title.add_theme_color_override("font_shadow_color", Color(0.95, 0.0, 0.0, 0.5))
	menu_title.add_theme_constant_override("shadow_offset_y", 8)
	menu_title.add_theme_constant_override("shadow_outline_size", 26)
	menu_sub = _label("SURVIVE THE NIGHT", 28, Color(0.82, 0.8, 0.8, 0.85), F_SEMI, 10, root_menu)

	badge = PanelContainer.new()
	badge.add_theme_stylebox_override("panel", _sbox(Color(0, 0, 0, 0.5), Color(0.9, 0.14, 0.1), 12, 2, 0.35))
	root_menu.add_child(badge)
	var bv := VBoxContainer.new()
	bv.add_theme_constant_override("separation", -4)
	badge.add_child(bv)
	var bl := _label("BEST SCORE", 22, Color(1.0, 0.35, 0.28), F_BOLD, 5, bv)
	bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge_value = _label("0", 66, Color(1, 1, 1), F_NUM, 0, bv)
	badge_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	menu_col = VBoxContainer.new()
	menu_col.add_theme_constant_override("separation", 16)
	root_menu.add_child(menu_col)
	_button("PLAY", menu_col, func(): play_pressed.emit(), 104, 52)
	quality_btn = _button("GRAPHICS: MEDIUM", menu_col, _cycle_quality, 92, 38)
	_sens_row(menu_col)

	credits_icon = _icon_button("info", func():
		credits_panel.show()
		root_menu.hide()
		credits_icon.hide()
		credits_back.show())
	credits_icon.hide()


func _build_pause() -> void:
	pause_panel = _panel(0.7)
	var pv: VBoxContainer = pause_panel.get_meta("box")
	var t := _label("PAUSED", 120, Color(0.95, 0.9, 0.88), F_TITLE, 4, pv)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_button("RESUME", pv, func(): resume_pressed.emit(), 88, 42, 520)
	_sens_row(pv, 520)
	_button("RESTART", pv, func(): restart_pressed.emit(), 76, 36, 520)
	_button("MAIN MENU", pv, func(): menu_pressed.emit(), 76, 36, 520)
	pause_panel.hide()


func _build_over() -> void:
	over_panel = _panel(0.78)
	var ov: VBoxContainer = over_panel.get_meta("box")
	over_title = _label("YOU DIED", 150, Color(0.9, 0.07, 0.05), F_TITLE, 4, ov)
	over_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	over_stats = _label("", 36, Color.WHITE, F_SEMI, 3, ov)
	over_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_button("TRY AGAIN", ov, func(): restart_pressed.emit(), 92, 42, 520)
	_button("MAIN MENU", ov, func(): menu_pressed.emit(), 80, 36, 520)
	over_panel.hide()


func _build_credits() -> void:
	credits_panel = _panel(0.88)
	var cv: VBoxContainer = credits_panel.get_meta("box")
	cv.add_theme_constant_override("separation", 6)
	var ct := _label("CREDITS", 110, Color(0.9, 0.9, 0.9), F_TITLE, 4, cv)
	ct.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var d1 := _label("DIRECTED BY", 24, Color(1.0, 0.35, 0.28), F_BOLD, 8, cv)
	d1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var d2 := _label("SAKIB", 64, Color(1, 1, 1), F_BOLD, 10, cv)
	d2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 8)
	cv.add_child(gap)
	var lines := "Map  \"Fps Tdm Map\" by Riyan  (CC BY 4.0)\nZombie  \"Zombie\" by Giuseppe / losko  (CC BY 4.0)\nShotgun  \"SPAS Shotgun\" by TORI106  (CC BY 4.0)\nAll models via Sketchfab\nFonts  Creepster, Rajdhani, Oswald  (SIL OFL)\nMade with Godot Engine"
	var cl := _label(lines, 27, Color(0.88, 0.88, 0.9), F_SEMI, 1, cv)
	cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cl.add_theme_constant_override("line_spacing", 6)
	credits_panel.hide()
	credits_back = _icon_button("back", func():
		credits_panel.hide()
		root_menu.show()
		credits_icon.show()
		credits_back.hide())
	credits_back.hide()


func _layout() -> void:
	_vsize = get_viewport().get_visible_rect().size
	var vw := _vsize.x
	var vh := _vsize.y
	# --- menu
	menu_title.reset_size()
	menu_sub.reset_size()
	var tw := menu_title.size.x
	var shift := 70.0                       # title sits a bit left of centre to make room for the score badge
	menu_title.position = Vector2((vw - tw) * 0.5 - shift, 8)
	menu_sub.position = Vector2((vw - menu_sub.size.x) * 0.5 - shift, 8 + menu_title.size.y * 0.84)
	badge.reset_size()
	badge.position = Vector2(menu_title.position.x + tw + 26, 28 + menu_title.size.y * 0.18)
	menu_col.reset_size()
	menu_col.position = Vector2((vw - 540.0) * 0.5, vh * 0.385)
	if credits_icon:
		credits_icon.position = Vector2(30, vh - 114)
	if credits_back:
		credits_back.position = Vector2(30, 26)
	toast_label.size = Vector2(vw, 50)
	toast_label.position = Vector2(0, vh * 0.66)
	banner_title.size = Vector2(vw, 150)
	banner_title.position = Vector2(0, vh * 0.12)
	banner_sub.size = Vector2(vw, 50)
	banner_sub.position = Vector2(0, vh * 0.12 + 148)
	# --- in-game text
	info_wave.position = Vector2(28, 8)
	info_score.position = Vector2(30, 62)
	info_left.position = Vector2(30, 98)
	var bar := _bar_rect()
	hp_num.position = Vector2(bar.end.x + 14, bar.position.y - 2)
	var ar := _ammo_right()
	ammo_name.size = Vector2(420, 34)
	ammo_name.position = Vector2(ar - 420, vh - 150)
	ammo_num.reset_size()
	ammo_res.reset_size()


func _bar_rect() -> Rect2:
	var w := clampf(_vsize.x * 0.34, 340.0, 500.0)
	return Rect2((_vsize.x - w) * 0.5 - 36.0, 24.0, w, 30.0)


func _ammo_right() -> float:
	return _vsize.x * 0.56


func _cells() -> Array[Rect2]:
	var x0 := _vsize.x - 346.0
	return [Rect2(x0, 18, 82, 68), Rect2(x0 + 82, 18, 82, 68), Rect2(x0 + 164, 18, 82, 68)]


func _zones() -> Dictionary:
	var cells := _cells()
	return {
		"fire": [Vector2(_vsize.x - 158, _vsize.y - 170), 100.0],
		"pause": [Vector2(_vsize.x - 52, 52), 38.0],
		"light": cells[0],
		"reload": cells[1],
		"jump": cells[2],
	}


# ================================================================ screens

func show_menu(best: int) -> void:
	in_game = false
	blocked = false
	_release_all()
	root_menu.show()
	pause_panel.hide()
	over_panel.hide()
	credits_panel.hide()
	credits_back.hide()
	credits_icon.show()
	touch.hide()
	toast_label.modulate.a = 0.0
	banner_title.modulate.a = 0.0
	banner_sub.modulate.a = 0.0
	badge_value.text = str(best)
	_layout()
	_set_mouse(false)


func show_game() -> void:
	in_game = true
	blocked = false
	root_menu.hide()
	credits_icon.hide()
	credits_back.hide()
	pause_panel.hide()
	over_panel.hide()
	touch.show()
	_set_mouse(true)
	_layout()


func show_pause(on: bool) -> void:
	pause_panel.visible = on
	blocked = on
	if on:
		_release_all()
		_set_mouse(false)
	else:
		_set_mouse(true)


func show_over(score: int, wave: int, kills: int, best: int, won := false) -> void:
	blocked = true
	_release_all()
	if won:
		over_title.text = "YOU SURVIVED"
		over_title.add_theme_color_override("font_color", Color(1.0, 0.82, 0.3))
	else:
		over_title.text = "YOU DIED"
		over_title.add_theme_color_override("font_color", Color(0.9, 0.07, 0.05))
	over_stats.text = "SCORE %d     WAVE %s     KILLS %d\nBEST %d" % [score, ROMAN[clampi(wave, 1, 10)], kills, best]
	over_panel.show()
	_set_mouse(false)


func fade_to(alpha: float, dur: float) -> Tween:
	var tw := create_tween()
	tw.tween_property(fade_rect, "color:a", alpha, dur)
	return tw


func _set_mouse(captured: bool) -> void:
	if _is_mobile:
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE


func _release_all() -> void:
	_joy_id = -1
	_look_id = -1
	_fire_id = -1
	_btn_ids.clear()
	move_vec = Vector2.ZERO
	fire_held = false
	_look = Vector2.ZERO


func _cycle_quality() -> void:
	quality = (quality + 1) % 3
	quality_btn.text = "GRAPHICS: " + QUALITY_NAMES[quality]
	quality_changed.emit(quality)


func set_quality(q: int) -> void:
	quality = q
	quality_btn.text = "GRAPHICS: " + QUALITY_NAMES[q]


# ================================================================ state from the game

func set_stats(hp: float, max_hp: float, wave: int, score: int, left: int, weapon: String, mag: int, mag_max: int, reserve: int, reloading: bool) -> void:
	_hp_frac = clampf(hp / max_hp, 0.0, 1.0)
	_hp_text = str(int(ceil(hp)))
	_wave = wave
	_score = score
	_left = left
	_mag = mag
	_mag_max = mag_max
	_reserve = reserve
	_reloading = reloading
	_weapon_name = weapon
	info_wave.text = "WAVE " + ROMAN[clampi(wave, 1, 10)]
	info_score.text = "SCORE  %d" % score
	info_left.text = "LEFT  %d" % left
	hp_num.text = _hp_text
	ammo_name.text = weapon
	ammo_num.text = str(mag)
	ammo_res.text = "/ %d" % reserve
	ammo_num.add_theme_color_override("font_color", Color(1, 0.3, 0.25) if mag == 0 else Color.WHITE)
	var ar := _ammo_right()
	ammo_res.reset_size()
	ammo_num.reset_size()
	ammo_res.position = Vector2(ar - ammo_res.size.x, _vsize.y - 88)
	ammo_num.position = Vector2(ar - ammo_res.size.x - ammo_num.size.x - 8, _vsize.y - 118)


func toast(text: String, secs := 2.0) -> void:
	toast_label.text = text
	_toast_t = secs
	toast_label.modulate.a = 1.0


func banner(title: String, sub := "", hold := 2.2) -> void:
	banner_title.text = title
	banner_sub.text = sub
	if _banner_tw:
		_banner_tw.kill()
	banner_title.pivot_offset = Vector2(_vsize.x * 0.5, 75)
	banner_title.scale = Vector2(1.18, 1.18)
	banner_title.modulate.a = 0.0
	banner_sub.modulate.a = 0.0
	_banner_tw = create_tween()
	_banner_tw.set_parallel(true)
	_banner_tw.tween_property(banner_title, "modulate:a", 1.0, 0.45)
	_banner_tw.tween_property(banner_title, "scale", Vector2.ONE, 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_banner_tw.tween_property(banner_sub, "modulate:a", 1.0, 0.7).set_delay(0.3)
	_banner_tw.chain().tween_interval(hold)
	_banner_tw.chain().set_parallel(true)
	_banner_tw.tween_property(banner_title, "modulate:a", 0.0, 0.9)
	_banner_tw.tween_property(banner_sub, "modulate:a", 0.0, 0.9)


func flash_damage(amount: float, from_angle := NAN) -> void:
	_dmg_i = maxf(_dmg_i, amount)
	if not is_nan(from_angle):
		_hit_dirs.append([from_angle, 1.0])
		if _hit_dirs.size() > 6:
			_hit_dirs.pop_front()


func hitmarker(head: bool, kill := false) -> void:
	_hit_marker = 0.22
	_hit_head = head
	_hit_kill = kill


func take_look() -> Vector2:
	var v := _look
	_look = Vector2.ZERO
	return v


func consume_jump() -> bool:
	var v := _jump
	_jump = false
	return v


func consume_reload() -> bool:
	var v := _reload
	_reload = false
	return v


func consume_light() -> bool:
	var v := _light
	_light = false
	return v


func consume_fire_tap() -> bool:
	var v := _tap
	_tap = false
	return v


# ================================================================ drawing (in-game)

func _draw_touch() -> void:
	var s := _vsize
	var c := s * 0.5
	# crosshair: ticks open up when the shotgun fires
	var gap := 9.0 + crosshair_gap
	var col := Color(1, 1, 1, 0.85)
	for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		touch.draw_line(c + d * (gap + 1.0), c + d * (gap + 13.0), Color(0, 0, 0, 0.55), 5.0)
		touch.draw_line(c + d * gap, c + d * (gap + 12.0), col, 3.0)
	touch.draw_circle(c, 2.2, col)
	if _hit_marker > 0.0:
		var hc := Color(1.0, 0.15, 0.1, 0.95) if (_hit_head or _hit_kill) else Color(1, 1, 1, 0.95)
		var k := 1.0 + (0.6 if _hit_kill else 0.0)
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			touch.draw_line(c + d * 10.0 * k, c + d * 24.0 * k, hc, 3.5)
	# directional damage arcs
	for h in _hit_dirs:
		var a: float = float(h[0]) - PI * 0.5
		touch.draw_arc(c, s.y * 0.36, a - 0.38, a + 0.38, 24, Color(0.95, 0.05, 0.03, float(h[1]) * 0.85), 22.0)
	# health bar
	var bar := _bar_rect()
	draw_icon(touch, "heart", Vector2(bar.position.x - 26, bar.get_center().y), 17.0, Color(0.9, 0.12, 0.1) if _hp_frac > 0.3 else Color(1.0, 0.35, 0.2))
	touch.draw_style_box(_sb_bar_bg, bar)
	var fw := maxf(0.0, (bar.size.x - 8.0) * _hp_frac)
	if fw > 2.0:
		var pulse := 1.0
		if _hp_frac < 0.3:
			pulse = 0.75 + 0.25 * sin(_time * 8.0)
		_sb_bar_fill.bg_color = Color(0.78 * pulse, 0.07, 0.06, 1.0)
		touch.draw_style_box(_sb_bar_fill, Rect2(bar.position + Vector2(4, 4), Vector2(fw, bar.size.y - 8)))
		touch.draw_rect(Rect2(bar.position + Vector2(8, 6), Vector2(maxf(0.0, fw - 8.0), 4)), Color(1, 1, 1, 0.16))
	# top-left icon beside the zombie counter
	draw_icon(touch, "skull", Vector2(16, 112), 9.0, Color(0.85, 0.82, 0.8, 0.9))
	# loaded shells
	var ar := _ammo_right()
	for i in _mag_max:
		var sc := Vector2(ar - 14.0 - (_mag_max - 1 - i) * 24.0, _vsize.y - 176.0)
		if i < _mag:
			draw_icon(touch, "fire", sc, 11.0, Color.WHITE)
		else:
			touch.draw_rect(Rect2(sc + Vector2(-5, -9), Vector2(10, 22)), Color(1, 1, 1, 0.12), false, 2.0)
	if _reloading:
		var t := _label_time_dots()
		touch.draw_string(F_SEMI, Vector2(ar - 210, _vsize.y - 196), "RELOADING" + t, HORIZONTAL_ALIGNMENT_RIGHT, 210, 22, Color(1, 0.85, 0.4, 0.95))
	# top-right segmented buttons
	var cells := _cells()
	var whole := Rect2(cells[0].position, Vector2(246, 68))
	touch.draw_style_box(_sb_pill, whole)
	var names := ["light", "reload", "jump"]
	for i in 3:
		var r: Rect2 = cells[i]
		var down: bool = _btn_ids.values().has(names[i])
		if down:
			touch.draw_style_box(_sbox(Color(0.8, 0.1, 0.08, 0.55), Color(0, 0, 0, 0), 16, 0), r.grow(-3))
		if i > 0:
			touch.draw_line(r.position + Vector2(0, 12), r.position + Vector2(0, r.size.y - 12), Color(1, 1, 1, 0.22), 2.0)
		var ic := Color(1, 1, 1, 0.95)
		if names[i] == "light":
			ic = Color(1.0, 0.92, 0.55, 0.98) if light_on else Color(1, 1, 1, 0.35)
		draw_icon(touch, names[i], r.get_center(), 22.0, ic)
	# pause
	var pz: Array = _zones()["pause"]
	var pdown: bool = _btn_ids.values().has("pause")
	touch.draw_circle(pz[0], pz[1] - 2.0, Color(0.8, 0.1, 0.08, 0.55) if pdown else Color(0, 0, 0, 0.5))
	touch.draw_arc(pz[0], pz[1] - 1.0, 0.0, TAU, 40, Color(1, 1, 1, 0.3), 2.0)
	draw_icon(touch, "pause", pz[0], 22.0, Color(1, 1, 1, 0.95))
	if not _is_mobile and not OS.has_feature("web"):
		return
	# joystick
	var base := _joy_origin if _joy_id != -1 else Vector2(s.x * 0.13, s.y * 0.74)
	var knob := _joy_pos if _joy_id != -1 else base
	touch.draw_circle(base, 92.0, Color(0, 0, 0, 0.22))
	touch.draw_arc(base, 90.0, 0.0, TAU, 56, Color(1, 1, 1, 0.38), 3.0)
	touch.draw_arc(base, 60.0, 0.0, TAU, 40, Color(1, 1, 1, 0.12), 2.0)
	touch.draw_circle(knob, 44.0, Color(1, 1, 1, 0.3))
	touch.draw_arc(knob, 44.0, 0.0, TAU, 32, Color(1, 1, 1, 0.55), 2.5)
	# fire button
	var fz: Array = _zones()["fire"]
	var fdown: bool = _fire_id != -1
	touch.draw_circle(fz[0], fz[1], Color(0.75, 0.08, 0.06, 0.5) if fdown else Color(0, 0, 0, 0.38))
	touch.draw_arc(fz[0], fz[1] - 1.5, 0.0, TAU, 56, Color(1, 1, 1, 0.5), 3.5)
	touch.draw_arc(fz[0], fz[1] - 12.0, 0.0, TAU, 56, Color(1, 1, 1, 0.14), 2.0)
	draw_icon(touch, "fire", fz[0], 46.0, Color.WHITE)


func _label_time_dots() -> String:
	return ".".repeat(1 + int(_time * 3.0) % 3)


func _process(delta: float) -> void:
	_time += delta
	_vsize = get_viewport().get_visible_rect().size
	if _dmg_i > 0.0:
		_dmg_i = maxf(0.0, _dmg_i - delta * 1.1)
	var low := clampf((0.4 - _hp_frac) / 0.4, 0.0, 1.0) * 0.4 if in_game else 0.0
	vignette_mat.set_shader_parameter("intensity", maxf(_dmg_i, low))
	vignette_mat.set_shader_parameter("base_dark", 0.5 if in_game else 0.75)
	vignette_mat.set_shader_parameter("time", fmod(_time, 50.0))
	if _hit_marker > 0.0:
		_hit_marker -= delta
	for h in _hit_dirs:
		h[1] = float(h[1]) - delta * 0.9
	while _hit_dirs.size() > 0 and float(_hit_dirs[0][1]) <= 0.0:
		_hit_dirs.pop_front()
	if _toast_t > 0.0:
		_toast_t -= delta
		toast_label.modulate.a = clampf(_toast_t * 2.0, 0.0, 1.0)
	if root_menu.visible:
		_flick_t -= delta
		if _flick_t <= 0.0 and _flick_left <= 0.0:
			_flick_left = 0.35
			_flick_t = randf_range(2.5, 6.0)
		if _flick_left > 0.0:
			_flick_left -= delta
			menu_title.modulate.a = randf_range(0.3, 1.0)
		else:
			menu_title.modulate.a = 1.0
	if in_game:
		touch.queue_redraw()
		if not _is_mobile:
			_desktop_keys()


func _desktop_keys() -> void:
	var v := Vector2.ZERO
	if Input.is_key_pressed(KEY_W): v.y -= 1.0
	if Input.is_key_pressed(KEY_S): v.y += 1.0
	if Input.is_key_pressed(KEY_A): v.x -= 1.0
	if Input.is_key_pressed(KEY_D): v.x += 1.0
	if v.length() > 0.0:
		v = v.normalized() * (1.0 if Input.is_key_pressed(KEY_SHIFT) else 0.8)
	move_vec = v


# ================================================================ input

func _input(event: InputEvent) -> void:
	if not in_game or blocked:
		return
	if event is InputEventScreenTouch:
		_on_touch(event)
	elif event is InputEventScreenDrag:
		_on_drag(event)
	elif not _is_mobile:
		_on_desktop(event)


func _hit_zone(p: Vector2) -> String:
	var z := _zones()
	for k in z:
		var v = z[k]
		if v is Rect2:
			if (v as Rect2).grow(6).has_point(p):
				return k
		elif p.distance_to(v[0]) <= float(v[1]) + 8.0:
			return k
	return ""


func _on_touch(e: InputEventScreenTouch) -> void:
	var p := e.position
	if e.pressed:
		var k := _hit_zone(p)
		if k != "":
			_btn_ids[e.index] = k
			match k:
				"fire":
					_fire_id = e.index
					fire_held = true
					_tap = true
				"jump": _jump = true
				"reload": _reload = true
				"light": _light = true
				"pause": pause_pressed.emit()
		elif p.x < _vsize.x * 0.42 and _joy_id == -1:
			_joy_id = e.index
			_joy_origin = p
			_joy_pos = p
		elif _look_id == -1:
			_look_id = e.index
	else:
		if e.index == _joy_id:
			_joy_id = -1
			move_vec = Vector2.ZERO
		if e.index == _look_id:
			_look_id = -1
		if e.index == _fire_id:
			_fire_id = -1
			fire_held = false
		_btn_ids.erase(e.index)


func _on_drag(e: InputEventScreenDrag) -> void:
	if e.index == _joy_id:
		var d := e.position - _joy_origin
		var maxr := 90.0
		if d.length() > maxr:
			_joy_origin += d.normalized() * (d.length() - maxr)
			d = d.limit_length(maxr)
		_joy_pos = _joy_origin + d
		var v := d / maxr
		if v.length() < 0.12:
			v = Vector2.ZERO
		move_vec = v
	elif e.index == _look_id:
		_look += e.relative
	elif e.index == _fire_id:
		_look += e.relative * 0.8       # keep aiming while the thumb stays on FIRE


func _on_desktop(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_look += event.relative
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			fire_held = event.pressed
			if event.pressed:
				_tap = true
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE: _jump = true
			KEY_R: _reload = true
			KEY_F: _light = true
			KEY_ESCAPE: pause_pressed.emit()
