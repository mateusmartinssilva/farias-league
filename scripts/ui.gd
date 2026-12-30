class_name UI
## Visual dos menus: tema (botões, campos, listas, abas, sliders) e atalhos para montar telas.

const ACCENT := Color(0.25, 0.6, 1.0)
const ACCENT2 := Color(1.0, 0.55, 0.15)
const PANEL_BG := Color(0.03, 0.05, 0.11, 0.82)
const TEXT := Color(0.94, 0.96, 1.0)
const TEXT_DIM := Color(0.7, 0.76, 0.88)

static var _theme: Theme


static func _box(bg: Color, border: Color = Color(0, 0, 0, 0), left := 0, all := 0, radius := 6, skew := 0.0, shadow := 0, top := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(all)
	if left > 0:
		s.border_width_left = left
	s.set_corner_radius_all(radius)
	s.content_margin_left = 18
	s.content_margin_right = 18
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	s.skew = Vector2(skew, 0)
	if top > 0:
		s.border_width_top = top
	if shadow > 0:
		s.shadow_size = shadow
		s.shadow_color = Color(0, 0, 0, 0.45)
		s.shadow_offset = Vector2(0, 4)
	s.anti_aliasing = true
	return s


## Tema único de todas as telas.
static func theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font_size = 20
	var fv := SystemFont.new()
	fv.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Arial"])
	fv.font_weight = 600
	t.default_font = fv

	# Botões: inclinados, com barra de cor à esquerda
	t.set_stylebox("normal", "Button", _box(Color(0.06, 0.09, 0.17, 0.88), Color(1, 1, 1, 0.12), 0, 1, 4, 0.12))
	t.set_stylebox("hover", "Button", _box(Color(0.1, 0.2, 0.42, 0.95), ACCENT, 6, 1, 4, 0.12))
	t.set_stylebox("pressed", "Button", _box(Color(0.15, 0.32, 0.65, 1.0), ACCENT.lightened(0.3), 6, 1, 4, 0.12))
	t.set_stylebox("focus", "Button", _box(Color(0, 0, 0, 0), ACCENT, 0, 2, 4, 0.12))
	t.set_stylebox("disabled", "Button", _box(Color(0.05, 0.06, 0.1, 0.6), Color(1, 1, 1, 0.05), 0, 1, 4, 0.12))
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_focus_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color(1, 1, 1, 0.35))

	for cls in ["OptionButton", "MenuButton"]:
		t.set_stylebox("normal", cls, _box(Color(0.06, 0.09, 0.17, 0.92), Color(1, 1, 1, 0.15), 0, 1, 4))
		t.set_stylebox("hover", cls, _box(Color(0.1, 0.18, 0.36, 0.95), ACCENT, 0, 1, 4))
		t.set_stylebox("pressed", cls, _box(Color(0.12, 0.24, 0.48, 1.0), ACCENT, 0, 1, 4))
		t.set_stylebox("focus", cls, _box(Color(0, 0, 0, 0), ACCENT, 0, 2, 4))
		t.set_color("font_color", cls, TEXT)

	var field := _box(Color(0.02, 0.03, 0.07, 0.9), Color(1, 1, 1, 0.18), 0, 1, 4)
	t.set_stylebox("normal", "LineEdit", field)
	t.set_stylebox("focus", "LineEdit", _box(Color(0.02, 0.03, 0.07, 0.95), ACCENT, 0, 2, 4))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", Color(1, 1, 1, 0.35))
	t.set_color("caret_color", "LineEdit", ACCENT)

	t.set_stylebox("panel", "ItemList", field)
	t.set_stylebox("focus", "ItemList", _box(Color(0, 0, 0, 0), Color(0, 0, 0, 0)))
	t.set_stylebox("selected", "ItemList", _box(Color(0.15, 0.32, 0.65, 0.9)))
	t.set_stylebox("selected_focus", "ItemList", _box(Color(0.15, 0.32, 0.65, 0.9)))
	t.set_stylebox("hovered", "ItemList", _box(Color(1, 1, 1, 0.06)))
	t.set_color("font_color", "ItemList", TEXT)
	t.set_constant("v_separation", "ItemList", 10)

	var pb := _box(PANEL_BG, Color(1, 1, 1, 0.1), 0, 1, 10, 0.0, 16, 3)
	pb.border_color = Color(ACCENT, 0.55)
	t.set_stylebox("panel", "PanelContainer", pb)
	t.set_stylebox("panel", "PopupMenu", _box(Color(0.04, 0.06, 0.12, 0.98), Color(1, 1, 1, 0.15), 0, 1, 6))
	t.set_stylebox("hover", "PopupMenu", _box(Color(0.15, 0.32, 0.65, 0.9)))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_font_size("font_size", "PopupMenu", 20)

	t.set_stylebox("panel", "TabContainer", _box(PANEL_BG, Color(1, 1, 1, 0.08), 0, 1, 8))
	t.set_stylebox("tab_selected", "TabContainer", _box(Color(0.1, 0.22, 0.46, 0.95), ACCENT, 0, 0, 6))
	t.set_stylebox("tab_unselected", "TabContainer", _box(Color(0.04, 0.06, 0.12, 0.8)))
	t.set_stylebox("tab_hovered", "TabContainer", _box(Color(0.08, 0.14, 0.28, 0.9)))
	t.set_color("font_selected_color", "TabContainer", Color.WHITE)
	t.set_color("font_unselected_color", "TabContainer", TEXT_DIM)

	var track := StyleBoxFlat.new()
	track.bg_color = Color(1, 1, 1, 0.15)
	track.set_corner_radius_all(3)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var fill := track.duplicate() as StyleBoxFlat
	fill.bg_color = ACCENT
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	for st in ["normal", "hover", "pressed", "focus", "hover_pressed", "disabled"]:
		t.set_stylebox(st, "CheckBox", StyleBoxEmpty.new())
	t.set_color("font_color", "CheckBox", TEXT)
	t.set_color("font_pressed_color", "CheckBox", TEXT)
	t.set_color("font_hover_pressed_color", "CheckBox", Color.WHITE)
	t.set_color("font_hover_color", "CheckBox", Color.WHITE)
	t.set_color("font_color", "Label", TEXT)
	_theme = t
	return t


## Fundo simples (usado quando não há a arena 3D atrás).
static func backdrop(parent: Control) -> void:
	parent.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	parent.theme = theme()
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.04, 0.08)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(bg)


## Escurece as bordas da tela (para o texto ler bem por cima da arena 3D).
static func vignette(parent: Control, left_strength := 0.85) -> void:
	var grad := Gradient.new()
	grad.set_color(0, Color(0.01, 0.02, 0.05, left_strength))
	grad.set_color(1, Color(0.01, 0.02, 0.05, 0.55))
	grad.add_point(0.45, Color(0.01, 0.02, 0.05, 0.15))
	grad.add_point(0.6, Color(0.01, 0.02, 0.05, 0.15))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 256
	tex.height = 4
	var r := TextureRect.new()
	r.texture = tex
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(r)


static func center_column(parent: Control, width: float) -> VBoxContainer:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	parent.add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(width, 0)
	box.add_theme_constant_override("separation", 10)
	center.add_child(box)
	return box


## Logotipo do jogo.
static func logo(size := 64) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", -10)
	var a := label("FARIAS", size, Color.WHITE)
	a.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	a.add_theme_color_override("font_outline_color", ACCENT)
	a.add_theme_constant_override("outline_size", 6)
	var b := label("LEAGUE", size, ACCENT2)
	b.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_color_override("font_outline_color", Color(0.35, 0.12, 0.0))
	b.add_theme_constant_override("outline_size", 6)
	v.add_child(a)
	v.add_child(b)
	return v


static func title(text: String) -> Label:
	var l := label(text, 48)
	l.add_theme_color_override("font_outline_color", ACCENT.darkened(0.3))
	l.add_theme_constant_override("outline_size", 6)
	return l


## Cabeçalho de seção (texto pequeno, espaçado, na cor de destaque).
static func header(text: String, color: Color = ACCENT) -> Label:
	var l := label(text.to_upper(), 17, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	return l


static func label(text: String, size: int = 18, color: Color = TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


static func button(text: String, callback: Callable, height := 48, font := 20) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, height)
	b.add_theme_font_size_override("font_size", font)
	if callback.is_valid():
		b.pressed.connect(callback)
	b.mouse_entered.connect(func(): Sfx.play_ui(b, "ui_hover", -18.0))
	b.pressed.connect(func(): if b.is_inside_tree(): Sfx.play_ui(b.get_tree().root, "ui_click", -10.0))
	return b


## Botão grande do menu lateral: ícone, título e uma linha explicando a opção.
## O conteúdo desliza para a direita quando o mouse passa por cima.
static func nav_button(text: String, callback: Callable, subtitle := "", icon := "", color: Color = ACCENT) -> Button:
	var b := button("", callback, 56 if subtitle != "" else 46, 24)
	b.clip_contents = true
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 14)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 18
	b.add_child(row)
	var ic := label(icon, 26, color)
	ic.custom_minimum_size = Vector2(34, 0)
	ic.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(ic)
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", -4)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(col)
	var t := label(text.to_upper(), 22, TEXT)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(t)
	if subtitle != "":
		var s := label(subtitle, 14, TEXT_DIM)
		s.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		s.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(s)
	var slide := func(x: float):
		var tw := b.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(row, "offset_left", x, 0.15)
		t.add_theme_color_override("font_color", Color.WHITE if x > 18.0 else TEXT)
	b.mouse_entered.connect(slide.bind(30.0))
	b.mouse_exited.connect(slide.bind(18.0))
	b.focus_entered.connect(slide.bind(30.0))
	b.focus_exited.connect(slide.bind(18.0))
	return b


## Faz os controles aparecerem um depois do outro, deslizando da esquerda.
static func stagger_in(nodes: Array, from_x := -60.0, step := 0.05) -> void:
	for i in nodes.size():
		var n: CanvasItem = nodes[i]
		n.modulate.a = 0.0
		var tw := n.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_interval(i * step)
		tw.tween_property(n, "modulate:a", 1.0, 0.3)
		if n is Control and not (n.get_parent() is Container):
			var c := n as Control
			var x := c.position.x
			c.position.x = x + from_x
			tw.parallel().tween_property(c, "position:x", x, 0.35)


## Painel entra com fade e um pequeno deslize.
static func pop_in(c: Control, dx := 40.0) -> void:
	c.modulate.a = 0.0
	var x := c.position.x
	c.position.x = x + dx
	var tw := c.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT).set_parallel()
	tw.tween_property(c, "modulate:a", 1.0, 0.22)
	tw.tween_property(c, "position:x", x, 0.28)


static func spacer(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


static func panel(min_size := Vector2.ZERO) -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = min_size
	return p
