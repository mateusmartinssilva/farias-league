extends Control
## Lobby: mapa e modo definidos na criação. Aqui se escolhem o carro e, se houver, o time.
## Os carros de todos aparecem no centro da arena, ao fundo.

const ShuffleOverlay := preload("res://scripts/shuffle_overlay.gd")

const GarageForm := preload("res://scripts/garage_form.gd")
var garage: GarageForm
var garage_btn: Button
var _garage_panel: PanelContainer
var _waiting_garage := false
var _room: Control

var stage: MenuStage
var _arena_background := TextureRect.new()
var blue_list: VBoxContainer
var orange_list: VBoxContainer
var pilots_list: VBoxContainer
var _team_panels: Array[PanelContainer] = []
var _pilots_panel: PanelContainer
var skin_label: Label
var start_btn: Button
var shuffle_btn: Button
var info: Label
var map_label: Label
var rules_label: Label
var rules_hint: Label
var start_hint: Label
var ip_label: Label
var _skins := PackedStringArray()
var _skin_index := 0
var _last_cars := ""


func _ready() -> void:
	Settings.play_menu_music()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UI.theme()
	stage = MenuStage.new()
	add_child(stage)
	_arena_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_arena_background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_arena_background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_arena_background.modulate = Color(.66,.69,.79)
	_arena_background.hide()
	add_child(_arena_background)
	UI.vignette(self, 0.6)

	_room = Control.new()
	_room.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_room)
	var top_panel := UI.panel()
	top_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	top_panel.offset_left = -520
	top_panel.offset_right = 520
	top_panel.offset_top = 24
	_room.add_child(top_panel)
	var top := VBoxContainer.new()
	top_panel.add_child(top)
	top.add_child(UI.title("LOBBY"))
	ip_label = UI.label("", 34, UI.ACCENT2)
	top.add_child(ip_label)
	info = UI.label("", 20, UI.TEXT_DIM)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD
	top.add_child(info)
	var choices := HBoxContainer.new()
	choices.alignment = BoxContainer.ALIGNMENT_CENTER
	choices.add_theme_constant_override("separation", 32)
	top.add_child(choices)
	rules_label = UI.label("", 24, Color.WHITE)
	choices.add_child(rules_label)
	map_label = UI.label("", 24, UI.ACCENT2)
	choices.add_child(map_label)
	rules_hint = UI.label("", 18, UI.TEXT_DIM)
	rules_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	top.add_child(rules_hint)
	start_hint = UI.label("", 18, UI.ACCENT2.lightened(.28))
	start_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	top.add_child(start_hint)

	blue_list = _roster_panel("TIME AZUL", Car.TEAM_COLORS[0], 0)
	orange_list = _roster_panel("TIME LARANJA", Car.TEAM_COLORS[1], 1)
	pilots_list = _roster_panel("PILOTOS", UI.ACCENT2)

	# Barra de baixo: skin, iniciar, sair
	var bar := UI.panel()
	bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	bar.offset_left = -700
	bar.offset_right = 700
	bar.offset_top = -120
	bar.offset_bottom = -30
	_room.add_child(bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_child(row)
	var prev := UI.button("◀", func(): _step_skin(-1), 54, 22)
	prev.custom_minimum_size = Vector2(64, 54)
	row.add_child(prev)
	skin_label = UI.label("", 21, Color.WHITE)
	skin_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	skin_label.custom_minimum_size = Vector2(209, 0)
	row.add_child(skin_label)
	var nxt := UI.button("▶", func(): _step_skin(1), 54, 22)
	nxt.custom_minimum_size = Vector2(64, 54)
	row.add_child(nxt)
	garage_btn = UI.button("GARAGEM", _open_garage, 54, 20)
	garage_btn.custom_minimum_size = Vector2(158, 54)
	garage_btn.add_theme_color_override("font_color", UI.ACCENT2.lightened(.24))
	row.add_child(garage_btn)
	shuffle_btn = UI.button("EMBARALHAR TIMES", func(): Net.host_shuffle_teams(), 54, 20)
	shuffle_btn.custom_minimum_size = Vector2(244, 54)
	row.add_child(shuffle_btn)
	start_btn = UI.button("INICIAR PARTIDA", func(): Net.host_start_game(), 54, 24)
	start_btn.custom_minimum_size = Vector2(270, 54)
	start_btn.visible = Net.is_host()
	row.add_child(start_btn)
	var leave := UI.button("SAIR DO LOBBY", _leave, 54, 20)
	leave.custom_minimum_size = Vector2(204, 54)
	row.add_child(leave)
	_build_garage()

	_skins = SkinLoader.list_skins()
	if _skins.is_empty():
		_skins.append(SkinLoader.DEFAULT_SKIN)
	_skin_index = maxi(_skins.find(Net.local_skin), 0)
	skin_label.text = SkinLoader.display_name(_skins[_skin_index])

	Net.players_changed.connect(_refresh)
	Net.map_changed.connect(_show_map)
	Net.rules_changed.connect(_refresh)
	Net.shuffle_started.connect(_show_shuffle)
	Net.shuffle_finished.connect(_refresh)
	Net.host_left.connect(_on_host_left)
	Net.connection_failed.connect(func(r): _back_to_menu(r))
	# Garante que o host sabe a skin escolhida
	Net.request_change(-1, _skins[_skin_index])
	Net.send_boost_style()
	_refresh()
	_show_map()
	if Net.shuffling:
		_show_shuffle()
	var args := OS.get_cmdline_user_args()
	if args.size() >= 4 and args[2] == "--lobbyshot":
		await get_tree().create_timer(2.0).timeout
		get_viewport().get_texture().get_image().save_png(args[3])
		get_tree().quit()


func _roster_panel(title: String, color: Color, team: int = -1) -> VBoxContainer:
	var p := UI.panel(Vector2(400, 0))
	if team < 0:
		_pilots_panel = p
	else:
		_team_panels.append(p)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(color.r * 0.25, color.g * 0.25, color.b * 0.3, 0.85)
	sb.border_color = color
	sb.border_width_top = 5
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(18)
	p.add_theme_stylebox_override("panel", sb)
	var left := team != 1
	p.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT if left else Control.PRESET_CENTER_RIGHT)
	if left:
		p.offset_left = 50
		p.offset_right = 450
	else:
		p.offset_left = -450
		p.offset_right = -50
	p.offset_top = -110   # abaixo do painel de cima, que tem mapa e modo
	p.offset_bottom = 230
	_room.add_child(p)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	p.add_child(col)
	var t := UI.label(title, 30, color.lightened(0.35))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	col.add_child(t)
	var list := VBoxContainer.new()
	list.custom_minimum_size = Vector2(0, 150)
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	col.add_child(list)
	if team >= 0:
		var b := UI.button("Entrar no %s" % title.to_lower(), func(): Net.request_change(team, _skins[_skin_index]), 48, 19)
		col.add_child(b)
	return list


func _step_skin(d: int) -> void:
	_skin_index = wrapi(_skin_index + d, 0, _skins.size())
	skin_label.text = SkinLoader.display_name(_skins[_skin_index])
	Net.request_change(-1, _skins[_skin_index])


func _show_map() -> void:
	map_label.text = "MAPA:  " + Maps.NAMES[Net.map]
	_arena_background.visible = Net.map in Maps.BRAWL_LIST
	stage.visible = not _arena_background.visible
	if _arena_background.visible:
		_arena_background.texture = load("res://assets/menu/%s.jpg"%Net.map)
	else:
		stage.set_map(Maps.FARIAS if Net.map in Maps.KART_LIST else Net.map)
	_show_rules()


## Tela "Embaralhando" por cima do lobby. Ela se fecha sozinha depois de mostrar os times.
func _show_shuffle() -> void:
	_waiting_garage = false
	_show_rules()
	add_child(ShuffleOverlay.new())


func _show_rules() -> void:
	var kart := Net.rules in [Net.Rules.KART, Net.Rules.BRAWL]
	stage.show_ball(not kart and (not _room.visible or (Net.rules != Net.Rules.TWISTED_METAL and Net.players.size() < 3)))
	for panel in _team_panels:
		panel.visible = not kart
	_pilots_panel.visible = kart
	shuffle_btn.visible = Net.is_host() and not kart
	var stays := Net.rules == Net.Rules.WINNER_STAYS
	var problem := ""
	rules_label.text = "MODO:  " + Net.RULES_NAMES[Net.rules]
	var fight := Net.rules == Net.Rules.BRAWL
	for i in 4:
		skin_label.get_parent().get_child(i).visible = not fight
	if fight:
		rules_hint.text = "Cada um por si   ·   3 vidas   ·   Escolha seu motorista quando o host iniciar a seleção."
	elif kart:
		problem = Net.kart_problem()
		rules_hint.text = Net.laps_text(Net.kart_laps) + "   ·   4 caixas por volta   ·   Usar em 15 s com F ou A   ·   Descartar com R ou direcional ↓"
	elif stays:
		problem = Net.stays_problem()
		if Net.players.size() != Net.STAYS_PLAYERS:
			problem = "Este modo exige exatamente %d jogadores no lobby." % Net.STAYS_PLAYERS
		rules_hint.text = "1x1 sorteado. Quem toma gol troca com quem está de fora. O primeiro a fazer %d gols ganha." % MatchSim.STAYS_GOALS
	elif Net.has_weapons(Net.rules):
		problem = Net.combat_problem(Net.rules, true)
		if Net.rules == Net.Rules.TWISTED_METAL:
			rules_hint.text = "Mais eliminações em 5 min   ·   Morte súbita no empate   ·   " + Net.TWISTED_CONTROLS
		else:
			rules_hint.text = "Futebol com armas   ·   Vence quem fizer mais gols   ·   " + Net.TWISTED_CONTROLS
	else:
		rules_hint.text = "Escolha seu time e seu carro. Vence o time que fizer mais gols."
	if problem == "":
		problem = Net.arena_problem()
	start_hint.text = problem
	start_hint.visible = Net.is_host() and problem != ""
	var busy := not Net.garage_users().is_empty()
	start_btn.disabled = busy or Net.shuffling or problem != ""
	start_btn.text = "AGUARDANDO" if busy else ("ESCOLHER PILOTOS" if fight else ("INICIAR CORRIDA" if kart else "INICIAR PARTIDA"))
	shuffle_btn.disabled = busy or Net.shuffling or Net.players.size() < 2 or stays or kart
	garage_btn.disabled = _waiting_garage or Net.shuffling or not Net.garage_available()
	garage_btn.text = "AGUARDE" if _waiting_garage else "GARAGEM"
	garage_btn.tooltip_text = "" if Net.garage_available() else "A garagem no lobby requer um host na versão %s ou superior." % Net.GARAGE_VERSION


func _refresh() -> void:
	_sync_garage()
	_show_rules()
	for list in [blue_list, orange_list, pilots_list]:
		for c in list.get_children():
			c.queue_free()
	var kart := Net.rules in [Net.Rules.KART, Net.Rules.BRAWL]
	var ids := Net.players.keys()
	ids.sort()
	var cars := []
	for id in ids:
		var p: Dictionary = Net.players[id]
		var me: bool = id == Net.my_id()
		var txt := "%s%s" % [p["name"], "   (host)" if id == 1 else ""]
		var l := UI.label(txt, 24, Color(1, 0.9, 0.4) if me else Color.WHITE)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		var roster := pilots_list if kart else (blue_list if p["team"] == 0 else orange_list)
		roster.add_child(l)
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var editing := Net.in_garage(id)
		var line := "NA GARAGEM" if editing else SkinLoader.display_name(str(p["skin"]))
		if Net.rules == Net.Rules.BRAWL:
			line = "Escolha na próxima tela"
		var sk := UI.label("   " + line, 16, UI.ACCENT2 if editing else UI.TEXT_DIM)
		sk.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		sk.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		roster.add_child(sk)
		cars.append({"skin": p["skin"], "team": p["team"]})
	if not kart:
		cars.sort_custom(func(a, b): return a["team"] < b["team"])
	var key := str(cars)
	if _room.visible and key != _last_cars:
		_last_cars = key
		stage.set_cars([] if Net.rules == Net.Rules.BRAWL else cars)
	var users := Net.garage_users()
	var count := "%d de %d %s" % [Net.players.size(), Net.MAX_PLAYERS, "pilotos" if kart else "jogadores"]
	info.add_theme_color_override("font_color", UI.TEXT_DIM if users.is_empty() else UI.ACCENT2.lightened(.28))
	if Net.is_host():
		var ips := Net.local_ips()
		ip_label.text = "IP:  " + ("   ou   ".join(ips) if ips.size() > 0 else "(sem rede local)")
		info.text = "Seus amigos acham a partida na lista do menu ou digitam esse IP.   " + count
		if Net.has_meta("auto_start_players") and Net.players.size() >= int(Net.get_meta("auto_start_players")):
			if kart:
				if Net.kart_problem() != "":
					return
			elif "--stays" in OS.get_cmdline_user_args():
				# Espera a versão de quem acabou de entrar chegar
				if Net.stays_problem() != "":
					return
				Net.host_set_rules.call_deferred(Net.Rules.WINNER_STAYS)
			elif "--twisted" in OS.get_cmdline_user_args() or "--mixed" in OS.get_cmdline_user_args():
				var mode := Net.Rules.TWISTED_METAL if "--twisted" in OS.get_cmdline_user_args() else Net.Rules.MIXED
				if Net.combat_problem(mode, true) != "":
					return
				Net.host_set_rules.call_deferred(mode)
			Net.remove_meta("auto_start_players")
			get_tree().create_timer(1.0).timeout.connect(Net.host_start_game)
	else:
		ip_label.text = ""
		info.text = "Conectado. Esperando o host iniciar a partida.   " + count
	if not users.is_empty():
		info.text = "Na garagem   •   " + ", ".join(users)


func _build_garage() -> void:
	_garage_panel = UI.panel(Vector2(590, 0))
	_garage_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	_garage_panel.offset_left = -650
	_garage_panel.offset_right = -60
	_garage_panel.offset_top = -330
	_garage_panel.offset_bottom = 330
	_garage_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_garage_panel.hide()
	add_child(_garage_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	_garage_panel.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	var title := UI.label("GARAGEM", 32)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	header.add_child(UI.button("VOLTAR AO LOBBY", _close_garage, 42, 16))
	column.add_child(UI.label("A partida aguarda sua volta ao lobby.", 18, UI.ACCENT2.lightened(.28)))
	garage = GarageForm.new()
	garage.stage = stage
	garage.done.connect(_close_garage)
	column.add_child(garage)


func _open_garage() -> void:
	if garage_btn.disabled or _waiting_garage or not _room.visible:
		return
	_waiting_garage = true
	_show_rules()
	Net.request_garage(true)


func _close_garage() -> void:
	if not _garage_panel.visible or _waiting_garage:
		return
	_waiting_garage = true
	get_viewport().gui_release_focus()
	_garage_panel.hide()
	Net.save_settings()
	Net.request_garage(false, Net.local_name, Net.local_skin, Net.local_boost)


func _sync_garage() -> void:
	var me := Net.my_id()
	if Net.in_garage(me):
		if _room.visible:
			_waiting_garage = false
			get_viewport().gui_release_focus()
			_room.hide()
			_garage_panel.show()
			stage.set_focus(true)
			garage.refresh(Net.players[me]["team"])
			UI.pop_in(_garage_panel)
	elif not _room.visible:
		_waiting_garage = false
		_garage_panel.hide()
		stage.set_focus(false)
		_last_cars = ""
		_skins = garage.skins
		_skin_index = maxi(_skins.find(Net.local_skin), 0)
		skin_label.text = SkinLoader.display_name(_skins[_skin_index])
		_room.show()


func _input(event: InputEvent) -> void:
	if not _room.visible and event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		_close_garage()


func _unhandled_input(event: InputEvent) -> void:
	if _room.visible and not _waiting_garage and event.is_action_pressed("pause"):
		_leave()


func _leave() -> void:
	_back_to_menu("")


func _on_host_left() -> void:
	_back_to_menu("O host saiu da partida.")


func _back_to_menu(msg: String) -> void:
	Net.leave()
	if msg != "":
		Net.set_meta("menu_message", msg)
	get_tree().change_scene_to_file("res://scenes/menu.tscn")
