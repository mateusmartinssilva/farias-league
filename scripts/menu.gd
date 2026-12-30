extends Control
## Menu principal: arena 3D ao fundo, botões grandes à esquerda e o conteúdo de cada
## opção num painel à direita (entrar numa partida, garagem).

var stage: MenuStage
var pages := {}
var name_edit: LineEdit
var ip_edit: LineEdit
var server_list: ItemList
var skin_label: Label
var toast: Label
var player_card: Label
var _server_ips: Array[String] = []
var _skins := PackedStringArray()
var _skin_index := 0
var _preview_team := 0
var _toast_time := 0.0
var _bot_cfg := {"per_team": 2, "level": 1, "team": 0, "rules": Net.Rules.TEAMS}
var _bot_buttons := {}
var _bot_tip: Label
var _map_buttons := {}
var _map_header: Label
var tip_label: Label
var _tip_i := 0
var _tip_time := 0.0
var card_name: Label
var card_car: Label
var card_stripe: ColorRect
var card_panel: Control
var update_status: Label
var update_bar: ProgressBar
var update_ip: LineEdit
var update_check: Button
var update_cancel: Button
var update_reopen: Button

const TIPS := [
	"TAB mostra o placar durante a partida.",
	"Grande defesa (bola quase entrando) vale 100 pontos; defesa normal vale 50.",
	"Gol vale 100, assistência 25, chute a gol 25 e demolição 10.",
	"No replay do gol, o botão direito vota para pular. Com a maioria, ele acaba para todos.",
	"Boost grande fica nos cantos e no meio das laterais: 100 de boost.",
	"Bater num adversário em velocidade supersônica destrói o carro dele.",
	"Ajuste a câmera em Configurações. O padrão é o dos profissionais do RL.",
	"Coloque arquivos .glb na pasta de skins para ter carros novos na garagem.",
]

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UI.theme()
	stage = MenuStage.new()
	add_child(stage)
	UI.vignette(self)

	# Faixa de cima com o logotipo
	var logo := UI.logo(74)
	logo.position = Vector2(70, 34)
	add_child(logo)
	var tag := UI.label("FUTEBOL DE CARRO  ·  LAN  ·  VERSÃO " + Boot.version, 15, Color(1, 1, 1, 0.45))
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	tag.position = Vector2(74, 178)
	add_child(tag)

	# Menu lateral
	var nav := VBoxContainer.new()
	nav.add_theme_constant_override("separation", 5)
	nav.position = Vector2(70, 208)
	nav.custom_minimum_size = Vector2(440, 0)
	add_child(nav)
	var buttons := [
		UI.nav_button("Jogar contra bots", func(): _show_page("bots"), "Futebol, Misto ou Twisted Metal", "▶", UI.ACCENT2),
		UI.nav_button("Treino", _on_training, "Campo livre, sozinho", "◎"),
		UI.nav_button("Hospedar partida", _on_host, "Crie a sala para os amigos na rede", "⌂"),
		UI.nav_button("Entrar numa partida", func(): _show_page("join"), "Partidas abertas na rede", "⇥"),
		UI.nav_button("Garagem", func(): _show_page("garage"), "Seu nome e seu carro", "✦"),
		UI.nav_button("Configurações", func(): add_child(SettingsPanel.new()), "Câmera, controles, som e vídeo", "⚙"),
		UI.nav_button("Verificar atualizações", _on_check_updates, "Baixa a versão mais nova de quem está na rede", "↻"),
	]
	for b in buttons:
		nav.add_child(b)
	nav.add_child(UI.spacer(2))
	var quit := UI.nav_button("Sair", func(): get_tree().quit(), "", "✕", Color(1, 0.45, 0.45))
	nav.add_child(quit)
	buttons.append(quit)
	UI.stagger_in(buttons)
	UI.pop_in(nav, -50.0)
	UI.pop_in(logo, -50.0)

	_build_join_page()
	_build_bots_page()
	_build_garage_page()
	_build_update_page()

	# Cartão do jogador (canto inferior direito) e avisos
	_build_player_card()
	toast = UI.label("", 22, Color(1, 0.85, 0.45))
	toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	toast.offset_left = -500
	toast.offset_right = 500
	toast.offset_top = -120
	toast.offset_bottom = -80
	toast.autowrap_mode = TextServer.AUTOWRAP_WORD
	add_child(toast)
	# Dicas que vão trocando (canto inferior esquerdo)
	var tip_box := HBoxContainer.new()
	tip_box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	tip_box.offset_left = 70
	tip_box.offset_top = -62
	tip_box.offset_right = 800
	tip_box.offset_bottom = -30
	tip_box.add_theme_constant_override("separation", 10)
	add_child(tip_box)
	var tip_tag := UI.label(" DICA ", 14, Color(0.02, 0.03, 0.08))
	var tb := StyleBoxFlat.new()
	tb.bg_color = UI.ACCENT2
	tb.set_corner_radius_all(3)
	tb.content_margin_left = 6
	tb.content_margin_right = 6
	tip_tag.add_theme_stylebox_override("normal", tb)
	tip_tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tip_box.add_child(tip_tag)
	tip_label = UI.label(TIPS[0], 16, Color(1, 1, 1, 0.7))
	tip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	tip_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tip_box.add_child(tip_label)
	_tip_i = randi() % TIPS.size()
	tip_label.text = TIPS[_tip_i]

	Net.connection_failed.connect(_on_failed)
	Net.connected_to_host.connect(_on_connected)
	Net.servers_changed.connect(_refresh_servers)
	Net.start_listening()
	_refresh_servers()
	_reload_skins()
	_show_page("")
	if Net.has_meta("menu_message"):
		_show_toast(Net.get_meta("menu_message"))
		Net.remove_meta("menu_message")
	if Boot.notice != "":
		_show_toast(Boot.notice)
		Boot.notice = ""
	get_tree().create_timer(1.0).timeout.connect(Boot.confirm_update)
	_auto_test_args.call_deferred()


func _process(delta: float) -> void:
	_tip_time += delta
	if _tip_time > 7.0:
		_tip_time = 0.0
		_tip_i = (_tip_i + 1) % TIPS.size()
		var tw := create_tween()
		tw.tween_property(tip_label, "modulate:a", 0.0, 0.3)
		tw.tween_callback(func(): tip_label.text = TIPS[_tip_i])
		tw.tween_property(tip_label, "modulate:a", 1.0, 0.3)
	if _toast_time > 0.0:
		_toast_time -= delta
		toast.modulate.a = clampf(_toast_time, 0.0, 1.0)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		_show_page("")


# ---------------------------------------------------------------- Painéis
func _page_panel(key: String, title: String) -> VBoxContainer:
	var p := UI.panel(Vector2(600, 0))
	p.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	p.offset_left = -660
	p.offset_right = -60
	p.offset_top = -300
	p.offset_bottom = 300
	p.grow_vertical = Control.GROW_DIRECTION_BOTH   # conteúdo maior que isso cresce para os dois lados
	p.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	add_child(p)
	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 18)
	p.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	m.add_child(v)
	var head := HBoxContainer.new()
	var t := UI.label(title.to_upper(), 32, Color.WHITE)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.add_theme_color_override("font_outline_color", UI.ACCENT.darkened(0.4))
	t.add_theme_constant_override("outline_size", 4)
	head.add_child(t)
	var close := UI.button("✕", func(): _show_page(""), 40, 18)
	close.custom_minimum_size = Vector2(52, 40)
	head.add_child(close)
	v.add_child(head)
	var line := ColorRect.new()
	line.color = Color(UI.ACCENT, 0.5)
	line.custom_minimum_size = Vector2(0, 2)
	v.add_child(line)
	pages[key] = p
	return v


func _show_page(key: String) -> void:
	for k in pages:
		var was: bool = pages[k].visible
		pages[k].visible = k == key
		if k == key and not was:
			UI.pop_in(pages[k])
	stage.set_focus(key == "garage")
	stage.show_ball(key != "bots" or _bot_cfg["rules"] != Net.Rules.TWISTED_METAL)
	if key == "bots":
		_refresh_maps()
	elif _bot_cfg["rules"] == Net.Rules.TWISTED_METAL:
		stage.set_map(Net.selected_map(false))
	if card_panel:
		card_panel.visible = key == ""
	if key == "join":
		ip_edit.grab_focus()


func _build_join_page() -> void:
	var v := _page_panel("join", "Entrar numa partida")
	v.add_child(UI.header("Partidas encontradas na rede"))
	server_list = ItemList.new()
	server_list.custom_minimum_size = Vector2(0, 230)
	server_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	server_list.add_theme_font_size_override("font_size", 20)
	server_list.item_activated.connect(func(i): if i < _server_ips.size(): _join(_server_ips[i]))
	server_list.item_selected.connect(func(i): if i < _server_ips.size(): ip_edit.text = _server_ips[i])
	v.add_child(server_list)
	v.add_child(UI.header("Ou digite o IP do host"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	ip_edit = LineEdit.new()
	ip_edit.placeholder_text = "ex.: 192.168.1.5"
	ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ip_edit.custom_minimum_size = Vector2(0, 50)
	ip_edit.add_theme_font_size_override("font_size", 22)
	ip_edit.text_submitted.connect(func(t): _join(t))
	row.add_child(ip_edit)
	var b := UI.button("ENTRAR", func(): _join(ip_edit.text), 50, 22)
	b.custom_minimum_size = Vector2(150, 50)
	row.add_child(b)
	v.add_child(row)
	var tip := UI.label("O host vê o próprio IP na tela do lobby.", 16, UI.TEXT_DIM)
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	v.add_child(tip)


func _build_garage_page() -> void:
	var v := _page_panel("garage", "Garagem")
	v.add_child(UI.header("Seu nome"))
	name_edit = LineEdit.new()
	name_edit.text = Net.local_name
	name_edit.max_length = 16
	name_edit.custom_minimum_size = Vector2(0, 50)
	name_edit.add_theme_font_size_override("font_size", 24)
	name_edit.text_changed.connect(func(t):
		Net.local_name = t if t.strip_edges() != "" else "Jogador"
		_update_card())
	v.add_child(name_edit)
	v.add_child(UI.spacer(6))
	v.add_child(UI.header("Carro"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var prev := UI.button("◀", func(): _step_skin(-1), 56, 22)
	prev.custom_minimum_size = Vector2(70, 56)
	row.add_child(prev)
	skin_label = UI.label("", 28, Color.WHITE)
	skin_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(skin_label)
	var nxt := UI.button("▶", func(): _step_skin(1), 56, 22)
	nxt.custom_minimum_size = Vector2(70, 56)
	row.add_child(nxt)
	v.add_child(row)
	var colors := HBoxContainer.new()
	colors.add_theme_constant_override("separation", 10)
	for team in [0, 1]:
		var cb := UI.button("Ver em azul" if team == 0 else "Ver em laranja", func():
			_preview_team = team
			_update_preview(), 46, 18)
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cb.add_theme_color_override("font_color", Car.TEAM_COLORS[team].lightened(0.45))
		colors.add_child(cb)
	v.add_child(colors)
	v.add_child(UI.spacer(6))
	v.add_child(UI.header("Propulsor"))
	var boosts := HBoxContainer.new()
	boosts.add_theme_constant_override("separation", 10)
	var group := ButtonGroup.new()
	for style in [Car.Boost.FIRE, Car.Boost.SMOKE]:
		var bb := UI.button("Fogo" if style == Car.Boost.FIRE else "Fumaça", func():
			Net.local_boost = style
			Net.save_settings(), 46, 18)
		bb.toggle_mode = true
		bb.button_group = group
		bb.button_pressed = Net.local_boost == style
		bb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		boosts.add_child(bb)
	v.add_child(boosts)
	v.add_child(UI.spacer(6))
	v.add_child(UI.header("Skins"))
	var tip := UI.label("Coloque arquivos .glb na pasta de skins e clique em Recarregar.", 16, UI.TEXT_DIM)
	tip.custom_minimum_size = Vector2(520, 0)   # largura fixa: sem ela o texto estica o painel
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD
	v.add_child(tip)
	var r2 := HBoxContainer.new()
	r2.add_theme_constant_override("separation", 10)
	var f := UI.button("Abrir pasta de skins", func(): OS.shell_open(SkinLoader.skins_dir()), 46, 18)
	f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r2.add_child(f)
	var rl := UI.button("Recarregar", _reload_skins, 46, 18)
	rl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r2.add_child(rl)
	v.add_child(r2)
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(fill)
	v.add_child(UI.button("PRONTO", func():
		Net.save_settings()
		_show_page(""), 54, 22))


func _build_update_page() -> void:
	var v := _page_panel("update", "Atualizações")
	v.add_child(UI.header("Sua versão: " + Boot.version))
	update_status = UI.label("", 20)
	update_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	update_status.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	update_status.autowrap_mode = TextServer.AUTOWRAP_WORD
	update_status.custom_minimum_size = Vector2(520, 120)   # largura fixa: sem ela o texto quebra letra a letra e estica o painel
	update_status.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(update_status)
	update_bar = ProgressBar.new()
	update_bar.max_value = 1.0
	update_bar.step = 0.001
	update_bar.show_percentage = false
	update_bar.custom_minimum_size = Vector2(0, 14)
	v.add_child(update_bar)
	update_reopen = UI.button("REABRIR JOGO", Updater.reopen_game, 60, 24)
	v.add_child(update_reopen)
	update_cancel = UI.button("Cancelar", Updater.cancel, 50, 20)
	v.add_child(update_cancel)
	update_check = UI.button("VERIFICAR DE NOVO", func(): Updater.check(update_ip.text), 54, 22)
	v.add_child(update_check)
	v.add_child(UI.header("Não achou? Digite o IP de quem tem a versão nova"))
	update_ip = LineEdit.new()
	update_ip.placeholder_text = "ex.: 192.168.1.5 (opcional)"
	update_ip.custom_minimum_size = Vector2(0, 50)
	update_ip.add_theme_font_size_override("font_size", 22)
	update_ip.text_submitted.connect(func(t): Updater.check(t))
	v.add_child(update_ip)
	var tip := UI.label("Quem tem a versão nova precisa estar com o jogo aberto, na mesma rede. Só entram versões assinadas do Farias League.", 16, UI.TEXT_DIM)
	tip.custom_minimum_size = Vector2(520, 0)
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD
	v.add_child(tip)
	Updater.changed.connect(_refresh_update_page)
	_refresh_update_page()


func _refresh_update_page() -> void:
	var ready := Updater.state == Updater.State.READY
	update_status.text = Updater.message
	update_bar.visible = Updater.state == Updater.State.DOWNLOADING
	update_bar.value = Updater.progress
	update_reopen.visible = ready
	update_cancel.visible = Updater.is_busy()
	update_check.visible = not ready and not Updater.is_busy()
	update_ip.editable = update_check.visible


func _on_check_updates() -> void:
	_show_page("update")
	Updater.check(update_ip.text)


## Atalhos para testes automáticos (linha de comando depois de `--`).
func _auto_test_args() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2 or Net.has_meta("auto_done"):
		return
	Net.set_meta("auto_done", true)
	if args[0] in ["--botshot", "--botgame", "--endshot"]:
		if "--twisted" in args:
			_bot_cfg["rules"] = Net.Rules.TWISTED_METAL
		elif "--mixed" in args:
			_bot_cfg["rules"] = Net.Rules.MIXED
	match args[0]:
		"--screenshots", "--boostshot", "--demoshot", "--stadiumshot", "--ballfit":
			_on_training()
		"--autohost":
			Net.set_meta("auto_start_players", int(args[1]))
			_on_host()
		"--autojoin":
			_join(args[1])
		"--botshot":
			_refresh_bot_buttons()
			_show_page("bots")
			await get_tree().create_timer(1.5).timeout
			get_viewport().get_texture().get_image().save_png(args[1])
			get_tree().quit()
		"--menushot":
			var base: String = args[1].get_basename()
			await get_tree().create_timer(2.0).timeout
			get_viewport().get_texture().get_image().save_png(base + ".png")
			_show_page("garage")
			await get_tree().create_timer(2.0).timeout
			get_viewport().get_texture().get_image().save_png(base + "_garage.png")
			_show_page("join")
			await get_tree().create_timer(0.6).timeout
			get_viewport().get_texture().get_image().save_png(base + "_join.png")
			_show_page("")
			add_child(SettingsPanel.new())
			await get_tree().create_timer(0.6).timeout
			get_viewport().get_texture().get_image().save_png(base + "_settings.png")
			get_tree().quit()
		"--updatetest":
			# Verifica atualizações, mostra o resultado no terminal e reabre se baixou uma versão
			# nova. args[1] é o IP; args[2], opcional, a pasta para as fotos da tela.
			print("UPDATE versao=%s aviso=%s" % [Boot.version, toast.text])
			await get_tree().create_timer(1.5).timeout
			update_ip.text = args[1]
			_on_check_updates()
			while Updater.is_busy():
				await get_tree().process_frame
			print("UPDATE estado=%s %s" % [Updater.State.keys()[Updater.state], Updater.message])
			if args.size() > 2:
				await get_tree().create_timer(0.6).timeout
				get_viewport().get_texture().get_image().save_png(args[2].path_join("atualizacao.png"))
			if Updater.state == Updater.State.READY:
				Updater.reopen_game()
			else:
				get_tree().quit()
		"--botgame", "--endshot":
			# Partida 2x2 contra bots (médio) para testes automáticos
			_on_bots()
		"--garageshots":
			# Foto de cada carro na garagem, nos dois times
			var keep: String = Net.local_skin
			_show_page("garage")
			for team in 2:
				_preview_team = team
				for i in _skins.size():
					_choose_skin(i)
					await get_tree().create_timer(1.5).timeout
					get_viewport().get_texture().get_image().save_png(args[1].path_join("garage_%s_%d.png" % [_skins[i].get_basename(), team]))
			Net.local_skin = keep
			get_tree().quit()


func _exit_tree() -> void:
	Net.stop_listening()
	Net.save_settings()


# ---------------------------------------------------------------- Garagem
func _reload_skins() -> void:
	_skins = SkinLoader.list_skins()
	if _skins.is_empty():
		_skins.append(SkinLoader.DEFAULT_SKIN)
	_skin_index = maxi(_skins.find(Net.local_skin), 0)
	_choose_skin(_skin_index)


func _step_skin(d: int) -> void:
	_choose_skin(wrapi(_skin_index + d, 0, _skins.size()))


func _choose_skin(i: int) -> void:
	_skin_index = i
	Net.local_skin = _skins[i]
	skin_label.text = SkinLoader.display_name(_skins[i])
	_update_preview()
	_update_card()


func _update_preview() -> void:
	stage.set_cars([{"skin": Net.local_skin, "team": _preview_team}])


func _update_card() -> void:
	card_name.text = Net.local_name
	card_car.text = SkinLoader.display_name(Net.local_skin).to_upper()
	card_stripe.color = Car.TEAM_COLORS[_preview_team]


## Cartão do piloto no canto inferior direito.
func _build_player_card() -> void:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.05, 0.11, 0.78)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 0
	sb.content_margin_right = 18
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	sb.shadow_size = 10
	sb.shadow_color = Color(0, 0, 0, 0.4)
	p.add_theme_stylebox_override("panel", sb)
	p.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	p.offset_left = -340
	p.offset_top = -96
	p.offset_right = -40
	p.offset_bottom = -26
	p.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	add_child(p)
	card_panel = p
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	p.add_child(row)
	card_stripe = ColorRect.new()
	card_stripe.custom_minimum_size = Vector2(6, 0)
	row.add_child(card_stripe)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", -2)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	col.add_child(UI.header("Piloto", UI.TEXT_DIM))
	card_name = UI.label("", 26, Color.WHITE)
	card_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	col.add_child(card_name)
	card_car = UI.label("", 15, UI.ACCENT2)
	card_car.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	col.add_child(card_car)
	var g := UI.button("Garagem", func(): _show_page("garage"), 40, 16)
	g.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(g)
	player_card = card_name


func _show_toast(text: String) -> void:
	toast.text = text
	_toast_time = 6.0


# ---------------------------------------------------------------- Rede
func _refresh_servers() -> void:
	server_list.clear()
	_server_ips.clear()
	for ip in Net.found_servers:
		var s: Dictionary = Net.found_servers[ip]
		server_list.add_item("  %s   ·   %d/4 jogadores   ·   %s" % [s["name"], s["players"], ip])
		_server_ips.append(ip)
	if _server_ips.is_empty():
		server_list.add_item("  Procurando partidas na rede...")
		server_list.set_item_disabled(0, true)


func _on_training() -> void:
	Net.save_settings()
	Net.start_offline()
	get_tree().change_scene_to_file("res://scenes/game.tscn")


func _build_bots_page() -> void:
	var v := _page_panel("bots", "Jogar contra bots")
	v.add_theme_constant_override("separation", 8)
	_bot_choice(v, "Modo de jogo", "rules", [
		[Net.Rules.TEAMS, "Futebol"],
		[Net.Rules.MIXED, Net.RULES_NAMES[Net.Rules.MIXED]],
		[Net.Rules.TWISTED_METAL, Net.RULES_NAMES[Net.Rules.TWISTED_METAL]],
	])
	_bot_tip = UI.label("", 16, UI.TEXT_DIM)
	_bot_tip.custom_minimum_size = Vector2(520, 46)
	_bot_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_bot_tip.autowrap_mode = TextServer.AUTOWRAP_WORD
	v.add_child(_bot_tip)
	_bot_choice(v, "Formato", "per_team", [[1, "1 x 1"], [2, "2 x 2"], [3, "3 x 3"]])
	_bot_choice(v, "Dificuldade", "level", [[0, "Fácil\nlentos, sem boost"], [1, "Médio\njogam o básico"], [2, "Difícil\nrápidos, dão flip"]])
	_bot_choice(v, "Seu time", "team", [[0, "Azul"], [1, "Laranja"]])
	_map_choice(v)
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(fill)
	v.add_child(UI.button("JOGAR", _on_bots, 58, 24))
	_refresh_bot_buttons()


## Linha de botões de escolha (um fica marcado).
func _bot_choice(v: VBoxContainer, title: String, key: String, options: Array) -> void:
	v.add_child(UI.header(title))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	for o in options:
		var value: int = o[0]
		var b := UI.button(o[1], func():
			_bot_cfg[key] = value
			_refresh_bot_buttons(), 64 if "\n" in o[1] else 50, 16 if "\n" in o[1] else 20)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.toggle_mode = true
		row.add_child(b)
		_bot_buttons[[key, value]] = b
	v.add_child(row)


## Os mapas comuns também ficam disponíveis para treino e para hospedar.
func _map_choice(v: VBoxContainer) -> void:
	_map_header = UI.header("")
	v.add_child(_map_header)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var group := ButtonGroup.new()
	for id in Maps.available(true):
		var b := UI.button(Maps.NAMES[id], func():
			Net.choose_map(id, _bot_cfg["rules"] == Net.Rules.TWISTED_METAL)
			_refresh_maps(), 50, 20)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.toggle_mode = true
		b.button_group = group
		# Folga para quatro nomes completos na mesma linha, sem aumentar o painel.
		for state in ["normal", "hover", "pressed", "focus", "disabled"]:
			var style := theme.get_stylebox(state, "Button").duplicate() as StyleBoxFlat
			style.content_margin_left = 9
			style.content_margin_right = 9
			b.add_theme_stylebox_override(state, style)
		b.toggled.connect(func(on: bool): b.add_theme_color_override("font_color", Color.WHITE if on else UI.TEXT_DIM))
		_map_buttons[id] = b
		row.add_child(b)
	v.add_child(row)


func _refresh_maps() -> void:
	var battle: bool = _bot_cfg["rules"] == Net.Rules.TWISTED_METAL
	var selected := Net.selected_map(battle)
	var choices := Maps.available(battle)
	_map_header.text = "MAPA  ·  PORTO DE FERRO EXCLUSIVO DESTE MODO" if battle else "MAPA (VALE TAMBÉM PARA O TREINO)"
	for id in _map_buttons:
		var b: Button = _map_buttons[id]
		b.visible = id in choices
		b.add_theme_font_size_override("font_size", 16 if battle else 20)
		b.button_pressed = id == selected
		b.add_theme_color_override("font_color", Color.WHITE if b.button_pressed else UI.TEXT_DIM)
	if pages["bots"].visible:
		stage.set_map(selected)


func _refresh_bot_buttons() -> void:
	stage.show_ball(_bot_cfg["rules"] != Net.Rules.TWISTED_METAL)
	_refresh_maps()
	match _bot_cfg["rules"]:
		Net.Rules.TWISTED_METAL:
			_bot_tip.text = "5 min sem bola. Vence o time com mais eliminações.\n" + Net.TWISTED_CONTROLS
		Net.Rules.MIXED:
			_bot_tip.text = "Futebol com armas. Vence quem fizer mais gols em 5 min.\n" + Net.TWISTED_CONTROLS
		_:
			_bot_tip.text = "Partida de futebol de 5 minutos contra bots. Vence quem fizer mais gols."
	for k in _bot_buttons:
		var b: Button = _bot_buttons[k]
		var on: bool = _bot_cfg[k[0]] == k[1]
		b.set_pressed_no_signal(on)
		var col: Color = Color.WHITE if on else UI.TEXT_DIM
		if k[0] == "team":
			col = Car.TEAM_COLORS[k[1]].lightened(0.45 if on else 0.15)
		b.add_theme_color_override("font_color", col)


func _on_bots() -> void:
	Net.save_settings()
	Net.start_bots(_bot_cfg)
	get_tree().change_scene_to_file("res://scenes/game.tscn")


func _on_host() -> void:
	Net.save_settings()
	if Net.host() == OK:
		get_tree().change_scene_to_file("res://scenes/lobby.tscn")


func _join(ip: String) -> void:
	if ip.strip_edges() == "":
		_show_toast("Digite o IP do host ou escolha uma partida da lista.")
		return
	Net.save_settings()
	_show_toast("Conectando em %s..." % ip)
	Net.join(ip)


func _on_connected() -> void:
	get_tree().change_scene_to_file("res://scenes/lobby.tscn")


func _on_failed(reason: String) -> void:
	_show_toast(reason)
