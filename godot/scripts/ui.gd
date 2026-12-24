extends CanvasLayer
class_name GameUI
## الواجهة كلها بالعربي (من اليمين لليسار) ومبنية بالكود.

signal start_pressed
signal skip_pressed
signal pose_toggled
signal track_changed(on: bool)
signal view_toggled
signal clouds_toggled
signal quality_cycled
signal restart_pressed

const GOLD := Color(1.0, 0.82, 0.45)
var font_regular: FontVariation
var font_bold: FontVariation
var theme_main: Theme

var root: Control
var overlay: ColorRect
var glare_mat: ShaderMaterial
var letter_top: ColorRect
var letter_bot: ColorRect
var title_label: Label
var subtitle: Label
var hud: Control
var top_line: Label
var details: Label
var zone_card: PanelContainer
var zone_title: Label
var zone_fact: Label
var controls: Control
var btn_pose: Button
var btn_view: Button
var btn_clouds: Button
var btn_quality: Button
var menu: Control
var update_btn: Button
var skip_btn: Button
var info_panel: Control
var info_title: Label
var info_box: VBoxContainer
var info_scroll: ScrollContainer
var end_panel: Control
var end_label: Label
var _card_timer := 0.0
var _sub_timer := 0.0
var version_text := ""

func _ready() -> void:
	layer = 10
	_build_theme()
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = theme_main
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	overlay = ColorRect.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glare_mat = ShaderMaterial.new()
	glare_mat.shader = load("res://shaders/glare.gdshader")
	overlay.material = glare_mat
	root.add_child(overlay)

	letter_top = _bar(true)
	letter_bot = _bar(false)

	title_label = _label("", 34, true)
	title_label.set_anchors_preset(Control.PRESET_CENTER)
	title_label.anchor_left = 0.0; title_label.anchor_right = 1.0
	title_label.offset_left = 0; title_label.offset_right = 0
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.modulate.a = 0.0
	root.add_child(title_label)

	subtitle = _label("", 17, false)
	subtitle.anchor_left = 0.06; subtitle.anchor_right = 0.94
	subtitle.anchor_top = 0.80; subtitle.anchor_bottom = 0.88
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.modulate.a = 0.0
	subtitle.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	subtitle.add_theme_constant_override("shadow_offset_y", 1)
	root.add_child(subtitle)

	_build_hud()
	_build_menu()
	_build_info()
	_build_end()

	skip_btn = _button("تخطي ›")
	skip_btn.anchor_left = 0.70; skip_btn.anchor_right = 0.95
	skip_btn.anchor_top = 0.92; skip_btn.anchor_bottom = 0.97
	skip_btn.flat = true
	skip_btn.visible = false
	skip_btn.pressed.connect(func(): skip_pressed.emit())
	root.add_child(skip_btn)

func _build_theme() -> void:
	var ar: FontFile = load("res://fonts/NotoSansArabic.ttf")
	var la: FontFile = load("res://fonts/NotoSans.ttf")
	ar.fallbacks = [la]
	font_regular = FontVariation.new()
	font_regular.base_font = ar
	font_regular.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 420}
	font_bold = FontVariation.new()
	font_bold.base_font = ar
	font_bold.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 700}
	theme_main = Theme.new()
	theme_main.default_font = font_regular
	theme_main.default_font_size = 16
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.10)
	sb.set_corner_radius_all(18)
	sb.content_margin_left = 14; sb.content_margin_right = 14
	sb.content_margin_top = 8; sb.content_margin_bottom = 8
	var sbp := sb.duplicate()
	sbp.bg_color = Color(1, 1, 1, 0.22)
	var sbf := StyleBoxEmpty.new()
	theme_main.set_stylebox("normal", "Button", sb)
	theme_main.set_stylebox("hover", "Button", sb)
	theme_main.set_stylebox("pressed", "Button", sbp)
	theme_main.set_stylebox("focus", "Button", sbf)
	var card := StyleBoxFlat.new()
	card.bg_color = Color(0.02, 0.02, 0.05, 0.55)
	card.set_corner_radius_all(16)
	card.content_margin_left = 14; card.content_margin_right = 14
	card.content_margin_top = 10; card.content_margin_bottom = 10
	theme_main.set_stylebox("panel", "PanelContainer", card)

func _bar(top: bool) -> ColorRect:
	var b := ColorRect.new()
	b.color = Color.BLACK
	b.anchor_left = 0.0; b.anchor_right = 1.0
	if top:
		b.anchor_top = 0.0; b.anchor_bottom = 0.0
	else:
		b.anchor_top = 1.0; b.anchor_bottom = 1.0
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(b)
	return b

func set_letterbox(f: float) -> void:
	var h := get_viewport().get_visible_rect().size.y * 0.11 * f
	letter_top.offset_bottom = h
	letter_bot.offset_top = -h

func _label(t: String, size: int, bold: bool) -> Label:
	var l := Label.new()
	l.text = t
	l.text_direction = Control.TEXT_DIRECTION_RTL
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.add_theme_font_size_override("font_size", size)
	if bold:
		l.add_theme_font_override("font", font_bold)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _button(t: String) -> Button:
	var b := Button.new()
	b.text = t
	b.text_direction = Control.TEXT_DIRECTION_RTL
	b.focus_mode = Control.FOCUS_NONE
	return b

func _build_hud() -> void:
	hud = Control.new()
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.visible = false
	root.add_child(hud)
	top_line = _label("", 20, true)
	top_line.anchor_left = 0.05; top_line.anchor_right = 0.95
	top_line.anchor_top = 0.065; top_line.anchor_bottom = 0.10
	top_line.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	hud.add_child(top_line)
	details = _label("", 13, false)
	details.anchor_left = 0.05; details.anchor_right = 0.95
	details.anchor_top = 0.10; details.anchor_bottom = 0.24
	details.modulate = Color(1, 1, 1, 0.78)
	details.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	hud.add_child(details)

	zone_card = PanelContainer.new()
	zone_card.anchor_left = 0.05; zone_card.anchor_right = 0.95
	zone_card.anchor_top = 0.60; zone_card.anchor_bottom = 0.60
	zone_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	zone_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	zone_card.modulate.a = 0.0
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	zone_card.add_child(v)
	zone_title = _label("", 17, true)
	zone_title.add_theme_color_override("font_color", GOLD)
	zone_fact = _label("", 14, false)
	zone_fact.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(zone_title)
	v.add_child(zone_fact)
	hud.add_child(zone_card)

	controls = VBoxContainer.new()
	controls.anchor_left = 0.04; controls.anchor_right = 0.96
	controls.anchor_top = 0.86; controls.anchor_bottom = 0.965
	controls.add_theme_constant_override("separation", 8)
	hud.add_child(controls)
	var r1 := HBoxContainer.new()
	r1.alignment = BoxContainer.ALIGNMENT_CENTER
	r1.add_theme_constant_override("separation", 8)
	var r2 := r1.duplicate()
	controls.add_child(r1)
	controls.add_child(r2)
	btn_pose = _button("وضعية: بطن")
	btn_pose.pressed.connect(func(): pose_toggled.emit())
	var btn_track := _button("انزلاق")
	btn_track.button_down.connect(func(): track_changed.emit(true))
	btn_track.button_up.connect(func(): track_changed.emit(false))
	btn_view = _button("منظور: خوذة")
	btn_view.pressed.connect(func(): view_toggled.emit())
	btn_clouds = _button("غيوم: تشغيل")
	btn_clouds.pressed.connect(func(): clouds_toggled.emit())
	btn_quality = _button("جودة: عالية")
	btn_quality.pressed.connect(func(): quality_cycled.emit())
	for b in [btn_pose, btn_track, btn_view]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r1.add_child(b)
	for b in [btn_clouds, btn_quality]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r2.add_child(b)

func _build_menu() -> void:
	menu = Control.new()
	menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(menu)
	var v := VBoxContainer.new()
	v.anchor_left = 0.08; v.anchor_right = 0.92
	v.anchor_top = 0.52; v.anchor_bottom = 0.94
	v.add_theme_constant_override("separation", 12)
	menu.add_child(v)
	var t := _label("السقوط في الكواكب", 36, true)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var s := _label("قفزة حرة إلى قلب البقعة الحمراء العظيمة على المشتري", 15, false)
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	s.modulate.a = 0.8
	v.add_child(s)
	var go := _button("ابدأ القفزة")
	go.add_theme_font_size_override("font_size", 20)
	go.add_theme_font_override("font", font_bold)
	go.custom_minimum_size.y = 56
	go.pressed.connect(func(): start_pressed.emit())
	v.add_child(go)
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 10)
	g.add_theme_constant_override("v_separation", 10)
	v.add_child(g)
	for p in [["حول التطبيق", "about"], ["المصادر", "sources"], ["سياسة الخصوصية", "privacy"], ["شروط الاستخدام", "terms"]]:
		var b := _button(p[0])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var key: String = p[1]
		b.pressed.connect(func(): show_info(key))
		g.add_child(b)
	update_btn = _button("")
	update_btn.visible = false
	update_btn.add_theme_color_override("font_color", GOLD)
	v.add_child(update_btn)

func _build_info() -> void:
	info_panel = Control.new()
	info_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	info_panel.visible = false
	root.add_child(info_panel)
	var bg := ColorRect.new()
	bg.color = Color(0.015, 0.015, 0.03, 0.97)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	info_panel.add_child(bg)
	info_scroll = ScrollContainer.new()
	info_scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	info_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	info_panel.add_child(info_scroll)
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_theme_constant_override("margin_left", 16)
	m.add_theme_constant_override("margin_right", 16)
	m.add_theme_constant_override("margin_top", 120)
	m.add_theme_constant_override("margin_bottom", 40)
	info_scroll.add_child(m)
	info_box = VBoxContainer.new()
	info_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_box.add_theme_constant_override("separation", 12)
	m.add_child(info_box)
	# الشريط العلوي: تمويه متدرج
	var header := ColorRect.new()
	header.anchor_left = 0.0; header.anchor_right = 1.0
	header.anchor_top = 0.0; header.anchor_bottom = 0.0
	header.offset_bottom = 130
	var hm := ShaderMaterial.new()
	hm.shader = load("res://shaders/blur_header.gdshader")
	header.material = hm
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_panel.add_child(header)
	info_title = _label("", 18, true)
	info_title.anchor_left = 0.2; info_title.anchor_right = 0.8
	info_title.offset_top = 56; info_title.offset_bottom = 90
	info_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info_panel.add_child(info_title)
	var done := _button("تم")
	done.anchor_left = 0.03; done.anchor_right = 0.2
	done.offset_top = 52; done.offset_bottom = 92
	done.flat = true
	done.add_theme_color_override("font_color", GOLD)
	done.pressed.connect(func(): info_panel.visible = false)
	info_panel.add_child(done)

func _card(title: String, lines: Array, link: String = "") -> void:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.07)
	sb.set_corner_radius_all(16)
	sb.content_margin_left = 14; sb.content_margin_right = 14
	sb.content_margin_top = 12; sb.content_margin_bottom = 12
	p.add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	var t := _label(title, 16, true)
	t.add_theme_color_override("font_color", GOLD)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(t)
	for l in lines:
		var x := _label(str(l), 14, false)
		x.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(x)
	if link != "":
		var b := LinkButton.new()
		b.text = link
		b.uri = link
		b.add_theme_font_size_override("font_size", 12)
		b.add_theme_color_override("font_color", Color(0.55, 0.75, 1.0))
		b.size_flags_horizontal = Control.SIZE_SHRINK_END
		v.add_child(b)
	info_box.add_child(p)

func show_info(page: String) -> void:
	for c in info_box.get_children():
		c.queue_free()
	match page:
		"about":
			info_title.text = "حول التطبيق"
			_card("السقوط في الكواكب", [version_text, "المرحلة الأولى: قفزة واحدة في البقعة الحمراء العظيمة على المشتري.", "المطوّر: za7ef", "Copyright © 2026 za7ef"], "https://github.com/za7ef")
			for c in Content.ABOUT:
				_card(c[0], c[1])
		"sources":
			info_title.text = "المصادر"
			var n := _label("كل ثوابت اللعبة مأخوذة من هذي المراجع. القيم المقاسة مباشرة تختلف عن النماذج والفرضيات، والتطبيق يوضح الفرق في الحقائق.", 13, false)
			n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			n.modulate.a = 0.7
			info_box.add_child(n)
			for s in Content.SOURCES:
				_card(s[0], [s[1]], s[2])
		"privacy":
			info_title.text = "سياسة الخصوصية"
			for s in Content.PRIVACY:
				_card(s[0], [s[1]])
		"terms":
			info_title.text = "شروط الاستخدام"
			for s in Content.TERMS:
				_card(s[0], [s[1]])
	info_scroll.scroll_vertical = 0
	info_panel.visible = true

func _build_end() -> void:
	end_panel = PanelContainer.new()
	end_panel.anchor_left = 0.07; end_panel.anchor_right = 0.93
	end_panel.anchor_top = 0.25; end_panel.anchor_bottom = 0.75
	end_panel.visible = false
	root.add_child(end_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	end_panel.add_child(v)
	var t := _label("وصلت قلب المشتري", 24, true)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_color_override("font_color", GOLD)
	v.add_child(t)
	end_label = _label("", 15, false)
	end_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	end_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(end_label)
	var b := _button("قفزة جديدة")
	b.custom_minimum_size.y = 50
	b.pressed.connect(func(): restart_pressed.emit())
	v.add_child(b)

func show_zone(title: String, fact: String) -> void:
	zone_title.text = title
	zone_fact.text = fact
	_card_timer = 11.0

func show_subtitle(t: String, seconds: float = 4.0) -> void:
	subtitle.text = t
	_sub_timer = seconds

func show_title(t: String) -> void:
	title_label.text = t

func _process(delta: float) -> void:
	_card_timer -= delta
	zone_card.modulate.a = move_toward(zone_card.modulate.a, 1.0 if _card_timer > 0.0 else 0.0, delta * 1.2)
	_sub_timer -= delta
	subtitle.modulate.a = move_toward(subtitle.modulate.a, 1.0 if _sub_timer > 0.0 else 0.0, delta * 1.0)
