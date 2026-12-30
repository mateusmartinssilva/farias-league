extends Control
## Lobby: escolher time (azul/laranja) e skin. O host vê o próprio IP e inicia a partida.
## Os carros de todos aparecem no centro da arena, ao fundo.

const ShuffleOverlay := preload("res://scripts/shuffle_overlay.gd")

var stage: MenuStage
var blue_list: VBoxContainer
var orange_list: VBoxContainer
var skin_label: Label
var start_btn: Button
var shuffle_btn: Button
var info: Label
var map_label: Label
var rules_label: Label
var rules_hint: Label
var rules_arrows: Array[Button] = []
var ip_label: Label
var _skins := PackedStringArray()
var _skin_index := 0
var _last_cars := ""


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UI.theme()
	stage = MenuStage.new()
	add_child(stage)
	UI.vignette(self, 0.6)

	var top_panel := UI.panel()
	top_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	top_panel.offset_left = -520
	top_panel.offset_right = 520
	top_panel.offset_top = 24
	add_child(top_panel)
	var top := VBoxContainer.new()
	top_panel.add_child(top)
	top.add_child(UI.title("LOBBY"))
	ip_label = UI.label("", 34, UI.ACCENT2)
	top.add_child(ip_label)
	info = UI.label("", 20, UI.TEXT_DIM)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD
	top.add_child(info)
	var map_row := HBoxContainer.new()
	map_row.alignment = BoxContainer.ALIGNMENT_CENTER
	map_row.add_theme_constant_override("separation", 12)
	top.add_child(map_row)
	map_label = UI.label("", 24, Color.WHITE)
	map_label.custom_minimum_size = Vector2(380, 0)
	map_row.add_child(map_label)
	if Net.is_host():
		for step in [-1, 1]:
			var arrow := UI.button("◀" if step < 0 else "▶", func():
				Net.host_set_map(Maps.next(Net.map, step, Net.rules == Net.Rules.TWISTED_METAL)), 44, 20)
			arrow.custom_minimum_size = Vector2(56, 44)
			map_row.add_child(arrow)
			if step < 0:
				map_row.move_child(arrow, 0)
	var rules_row := HBoxContainer.new()
	rules_row.alignment = BoxContainer.ALIGNMENT_CENTER
	rules_row.add_theme_constant_override("separation", 12)
	top.add_child(rules_row)
	rules_label = UI.label("", 24, Color.WHITE)
	rules_label.custom_minimum_size = Vector2(380, 0)
	rules_row.add_child(rules_label)
	if Net.is_host():
		for step in [-1, 1]:
			var arrow := UI.button("◀" if step < 0 else "▶", func(): Net.host_set_rules(Net.next_rules(step)), 44, 20)
			arrow.custom_minimum_size = Vector2(56, 44)
			rules_row.add_child(arrow)
			rules_arrows.append(arrow)
		rules_row.move_child(rules_arrows[0], 0)
	rules_hint = UI.label("", 18, UI.TEXT_DIM)
	top.add_child(rules_hint)

	blue_list = _team_panel("AZUL", Car.TEAM_COLORS[0], 0, true)
	orange_list = _team_panel("LARANJA", Car.TEAM_COLORS[1], 1, false)

	# Barra de baixo: skin, iniciar, sair
	var bar := UI.panel()
	bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	bar.offset_left = -700
	bar.offset_right = 700
	bar.offset_top = -120
	bar.offset_bottom = -30
	add_child(bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_child(row)
	var prev := UI.button("◀", func(): _step_skin(-1), 54, 22)
	prev.custom_minimum_size = Vector2(64, 54)
	row.add_child(prev)
	skin_label = UI.label("", 24, Color.WHITE)
	skin_label.custom_minimum_size = Vector2(220, 0)
	row.add_child(skin_label)
	var nxt := UI.button("▶", func(): _step_skin(1), 54, 22)
	nxt.custom_minimum_size = Vector2(64, 54)
	row.add_child(nxt)
	var sep := Control.new()
	sep.custom_minimum_size = Vector2(30, 0)
	row.add_child(sep)
	shuffle_btn = UI.button("EMBARALHAR TIMES", func(): Net.host_shuffle_teams(), 54, 20)
	shuffle_btn.custom_minimum_size = Vector2(260, 54)
	shuffle_btn.visible = Net.is_host()
	row.add_child(shuffle_btn)
	start_btn = UI.button("INICIAR PARTIDA", func(): Net.host_start_game(), 54, 24)
	start_btn.custom_minimum_size = Vector2(300, 54)
	start_btn.visible = Net.is_host()
	row.add_child(start_btn)
	var leave := UI.button("SAIR DO LOBBY", _leave, 54, 20)
	leave.custom_minimum_size = Vector2(220, 54)
	row.add_child(leave)

	_skins = SkinLoader.list_skins()
	if _skins.is_empty():
		_skins.append(SkinLoader.DEFAULT_SKIN)
	_skin_index = maxi(_skins.find(Net.local_skin), 0)
	skin_label.text = SkinLoader.display_name(_skins[_skin_index])

	Net.players_changed.connect(_refresh)
	Net.map_changed.connect(_show_map)
	Net.rules_changed.connect(_refresh)
	Net.shuffle_started.connect(_show_shuffle)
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


func _team_panel(title: String, color: Color, team: int, left: bool) -> VBoxContainer:
	var p := UI.panel(Vector2(400, 0))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(color.r * 0.25, color.g * 0.25, color.b * 0.3, 0.85)
	sb.border_color = color
	sb.border_width_top = 5
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(18)
	p.add_theme_stylebox_override("panel", sb)
	p.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT if left else Control.PRESET_CENTER_RIGHT)
	if left:
		p.offset_left = 50
		p.offset_right = 450
	else:
		p.offset_left = -450
		p.offset_right = -50
	p.offset_top = -110   # abaixo do painel de cima, que tem mapa e modo
	p.offset_bottom = 230
	add_child(p)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	p.add_child(col)
	var t := UI.label("TIME " + title, 30, color.lightened(0.35))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	col.add_child(t)
	var list := VBoxContainer.new()
	list.custom_minimum_size = Vector2(0, 150)
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	col.add_child(list)
	var b := UI.button("Entrar no time %s" % title.to_lower(), func(): Net.request_change(team, _skins[_skin_index]), 48, 19)
	col.add_child(b)
	return list


func _step_skin(d: int) -> void:
	_skin_index = wrapi(_skin_index + d, 0, _skins.size())
	skin_label.text = SkinLoader.display_name(_skins[_skin_index])
	Net.request_change(-1, _skins[_skin_index])


func _show_map() -> void:
	map_label.text = "MAPA:  " + Maps.NAMES[Net.map]
	stage.set_map(Net.map)
	_show_rules()


## Tela "Embaralhando" por cima do lobby. Ela se fecha sozinha depois de mostrar os times.
func _show_shuffle() -> void:
	add_child(ShuffleOverlay.new())


func _show_rules() -> void:
	stage.show_ball(Net.rules != Net.Rules.TWISTED_METAL)
	var stays := Net.rules == Net.Rules.WINNER_STAYS
	var combat := Net.has_weapons(Net.rules)
	var problem := Net.combat_problem(Net.rules, true) if combat else ""
	rules_label.text = "MODO:  " + Net.RULES_NAMES[Net.rules]
	if stays:
		rules_hint.text = "1x1 sorteado. Quem toma gol troca com quem está de fora. O primeiro a fazer %d gols ganha." % MatchSim.STAYS_GOALS
	elif combat:
		if Net.is_host() and problem != "":
			rules_hint.text = problem
		elif Net.rules == Net.Rules.TWISTED_METAL:
			rules_hint.text = "Mais eliminações em 5 min   ·   Morte súbita no empate   ·   " + Net.TWISTED_CONTROLS
		else:
			rules_hint.text = "Futebol com armas   ·   Vence quem fizer mais gols   ·   " + Net.TWISTED_CONTROLS
	elif Net.is_host():
		var mixed := Net.combat_problem(Net.Rules.MIXED)
		var twisted := Net.combat_problem(Net.Rules.TWISTED_METAL)
		if mixed != "":
			rules_hint.text = "Para jogar o Misto, " + mixed
		elif twisted != "":
			rules_hint.text = "O Misto está disponível. Para jogar Twisted Metal, " + twisted
		else:
			rules_hint.text = "Use as setas para escolher o modo. Com 3 jogadores, também há a opção Quem toma gol sai."
	else:
		rules_hint.text = ""
	for arrow in rules_arrows:
		arrow.disabled = Net.next_rules(1) == Net.rules
	start_btn.disabled = combat and problem != ""
	shuffle_btn.disabled = Net.players.size() < 2 or stays   # nesse modo o sorteio é no começo da partida


func _refresh() -> void:
	_show_rules()
	for c in blue_list.get_children():
		c.queue_free()
	for c in orange_list.get_children():
		c.queue_free()
	var ids := Net.players.keys()
	ids.sort()
	var cars := []
	for id in ids:
		var p: Dictionary = Net.players[id]
		var me: bool = id == Net.my_id()
		var txt := "%s%s" % [p["name"], "   (host)" if id == 1 else ""]
		var l := UI.label(txt, 24, Color(1, 0.9, 0.4) if me else Color.WHITE)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		(blue_list if p["team"] == 0 else orange_list).add_child(l)
		var sk := UI.label("   " + SkinLoader.display_name(str(p["skin"])), 16, UI.TEXT_DIM)
		sk.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		(blue_list if p["team"] == 0 else orange_list).add_child(sk)
		cars.append({"skin": p["skin"], "team": p["team"]})
	cars.sort_custom(func(a, b): return a["team"] < b["team"])
	var key := str(cars)
	if key != _last_cars:
		_last_cars = key
		stage.set_cars(cars)
	if Net.is_host():
		var ips := Net.local_ips()
		ip_label.text = "IP:  " + ("   ou   ".join(ips) if ips.size() > 0 else "(sem rede local)")
		info.text = "Seus amigos acham a partida na lista do menu ou digitam esse IP.   %d de 4 jogadores" % Net.players.size()
		if Net.has_meta("auto_start_players") and Net.players.size() >= int(Net.get_meta("auto_start_players")):
			if "--stays" in OS.get_cmdline_user_args():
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
		info.text = "Conectado. Esperando o host iniciar a partida.   %d de 4 jogadores" % Net.players.size()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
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
