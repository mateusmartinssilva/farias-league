class_name SettingsPanel
extends Control
## Tela de configurações (câmera, controles, áudio e vídeo). Usada no menu e na pausa.
## Tudo é aplicado na hora e salvo ao fechar.

signal closed

var _rows := {}   # chave do Settings -> função que recarrega o controle


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = UI.theme()
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.04, 0.08, 0.94)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var box := UI.center_column(self, 760)
	box.add_child(UI.title("CONFIGURAÇÕES"))

	var tabs := TabContainer.new()
	tabs.custom_minimum_size = Vector2(760, 520)
	tabs.add_theme_font_size_override("font_size", 20)
	box.add_child(tabs)

	var cam := _page(tabs, "Câmera")
	_slider(cam, "Campo de visão (FOV)", "cam_fov", 60, 110, 1, "%d°")
	_slider(cam, "Distância", "cam_distance", 100, 400, 10, "%d")
	_slider(cam, "Altura", "cam_height", 40, 200, 10, "%d")
	_slider(cam, "Ângulo", "cam_angle", -15, 0, 1, "%d°")
	_slider(cam, "Rigidez", "cam_stiffness", 0, 1, 0.05, "%.2f")
	_slider(cam, "Velocidade de giro", "cam_swivel", 1, 10, 0.1, "%.1f")
	_slider(cam, "Velocidade de transição", "cam_transition", 1, 2, 0.1, "%.1f")
	_check(cam, "Começar com a ball cam ligada", "ball_cam_default")
	_check(cam, "Tremer a câmera (gols, demolições)", "cam_shake")
	var reset := UI.button("Voltar ao padrão do Rocket League", func():
		Settings.reset_camera()
		for f in _rows.values():
			f.call())
	cam.add_child(reset)

	var ctl := _page(tabs, "Controles")
	_slider(ctl, "Sensibilidade do mouse", "mouse_sensitivity", 0.1, 3.0, 0.05, "%.2f")
	_slider(ctl, "Sensibilidade do analógico (câmera)", "stick_sensitivity", 0.5, 2.0, 0.05, "%.2f")
	_slider(ctl, "Zona morta do analógico", "stick_deadzone", 0.0, 0.4, 0.01, "%.2f")
	_check(ctl, "Inverter o eixo vertical da câmera", "invert_look_y")
	var help := Label.new()
	help.add_theme_font_size_override("font_size", 16)
	help.add_theme_color_override("font_color", Color(1, 1, 1, 0.75))
	help.text = "Xbox  ·  RT acelera, LT ré, A pulo, B boost, X powerslide/air roll, Y ball cam,\nLB/RB air roll, analógico direito olha em volta, Start menu.\nTeclado  ·  W/S acelera/ré, A/D direção, botão direito pulo, botão esquerdo boost,\nShift powerslide, Q/E air roll, Espaço ball cam, Esc menu.\nPara olhar para trás, segure R3 ou o botão do meio do mouse.\nF ou L3 dispara a metralhadora ou pula a câmera de morte.\nG ou direcional para cima (D-pad) dispara a bazuca."
	help.text += "\nKart  ·  Espaço / RB para pular, V / Y para trocar a câmera.\nBotão direito, F ou A para usar o item, R ou ↓ no direcional para descartar."
	ctl.add_child(help)

	var av := _page(tabs, "Áudio e vídeo")
	_slider(av, "Volume geral", "volume_master", 0, 1, 0.05, "%.0f%%", 100.0)
	_slider(av, "Efeitos", "volume_effects", 0, 1, 0.05, "%.0f%%", 100.0)
	_slider(av, "Motor e boost", "volume_engine", 0, 1, 0.05, "%.0f%%", 100.0)
	_slider(av, "Música", "volume_music", 0, 1, 0.05, "%.0f%%", 100.0)
	_track_row(av)
	_quality_row(av)
	_check(av, "Reduzir gráficos automaticamente se a partida ficar lenta", "adaptive_graphics")
	_check(av, "Tela cheia", "fullscreen")
	_check(av, "V-Sync (sem cortes na imagem)", "vsync")

	box.add_child(UI.button("Voltar", close))


func close() -> void:
	Settings.save_settings()
	closed.emit()
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		close()


func _page(tabs: TabContainer, title: String) -> VBoxContainer:
	var margin := MarginContainer.new()
	margin.name = title
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 18)
	tabs.add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	margin.add_child(v)
	return v


func _slider(parent: Control, text: String, key: String, lo: float, hi: float, step: float, fmt: String, show_scale := 1.0) -> void:
	var row := HBoxContainer.new()
	var l := UI.label(text, 18)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.custom_minimum_size = Vector2(330, 0)
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(s)
	var val := UI.label("", 18, Color(1, 0.8, 0.4))
	val.custom_minimum_size = Vector2(80, 0)
	row.add_child(val)
	parent.add_child(row)
	var refresh := func():
		s.set_value_no_signal(Settings.get(key))
		val.text = fmt % (float(Settings.get(key)) * show_scale)
	refresh.call()
	_rows[key] = refresh
	s.value_changed.connect(func(v):
		Settings.set(key, v)
		val.text = fmt % (v * show_scale)
		Settings.apply())


func _track_row(parent: Control) -> void:
	var row := HBoxContainer.new()
	var label := UI.label("Música do menu", 18)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.custom_minimum_size.x = 330
	row.add_child(label)
	var pick := OptionButton.new()
	pick.name = "MusicaMenu"
	pick.fit_to_longest_item = false
	pick.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pick.add_theme_font_size_override("font_size", 18)
	pick.tooltip_text = "Adicione arquivos MP3 ou OGG em %s e reabra as configurações." % Settings.music_folder()
	var tracks := Settings.menu_tracks()
	var selected := Settings.selected_track()
	for key in tracks:
		pick.add_item(tracks[key])
		pick.set_item_metadata(pick.item_count - 1, key)
		if key == selected:
			pick.select(pick.item_count - 1)
	pick.item_selected.connect(func(index: int):
		Settings.menu_track = pick.get_item_metadata(index)
		Settings.menu_track_changed.emit())
	row.add_child(pick)
	parent.add_child(row)


## Baixa | Média | Alta, com uma linha explicando o nível escolhido.
func _quality_row(parent: Control) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var l := UI.label("Qualidade gráfica", 18)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.custom_minimum_size = Vector2(330, 0)
	row.add_child(l)
	var hint := UI.label("", 15, Color(1, 1, 1, 0.7))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(0, 46)   # duas linhas: nada pula de lugar ao trocar
	var group := ButtonGroup.new()
	var buttons: Array[Button] = []
	for level in Quality.NAMES.size():
		var b := UI.button(Quality.NAMES[level], func():
			Settings.set_quality(level)
			hint.text = Quality.HINTS[level], 38, 18)
		b.toggle_mode = true
		b.button_group = group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
		buttons.append(b)
	parent.add_child(row)
	parent.add_child(hint)
	buttons[Settings.quality].set_pressed_no_signal(true)
	hint.text = Quality.HINTS[Settings.quality]


func _check(parent: Control, text: String, key: String) -> void:
	var c := CheckBox.new()
	c.text = text
	c.add_theme_font_size_override("font_size", 18)
	parent.add_child(c)
	var refresh := func(): c.set_pressed_no_signal(Settings.get(key))
	refresh.call()
	_rows[key] = refresh
	c.toggled.connect(func(on):
		Settings.set(key, on)
		Settings.apply())
