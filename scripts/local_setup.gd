extends Control
## A ordem de entrada define as telas. Trocar de time não troca o controle de ninguém.
signal dismissed
signal start_requested(players: Array, map_id: String, rules: int)

const KEYBOARD := -1
const PER_TEAM := 3
const MAX_PLAYERS := PER_TEAM * 2
const KART_TINT := Color("51dfca")

var _players := {}    # device -> dados da partida, sem referências aos controles da interface
var _cards := {}
var _columns: Array[Container] = []
var _counts: Array[Label] = []
var _devices: HBoxContainer
var _status: Label
var _start_button: Button
var _skins := PackedStringArray()
var _rules := Net.Rules.TEAMS
var _map_id := Maps.FARIAS
var _laps := Net.DEFAULT_KART_LAPS
var _kart := false  # Grade individual, sem times
var _fight := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UI.theme()
	mouse_filter = MOUSE_FILTER_STOP
	get_viewport().gui_release_focus()
	var dim := ColorRect.new()
	dim.color = Color(.015, .027, .065, .94)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(dim)

	_skins = SkinLoader.list_skins()
	if _skins.is_empty():
		_skins.append(SkinLoader.DEFAULT_SKIN)
	_fight = _rules == Net.Rules.BRAWL
	_kart = _rules == Net.Rules.KART or _fight
	if _map_id not in Maps.for_rules(_rules):
		_map_id = Maps.for_rules(_rules)[0]

	var box := UI.center_column(self, 1440)
	box.add_theme_constant_override("separation", 15)
	var top := _row(box)
	var title := UI.title("ARENA LOCAL" if _fight else "TELA DIVIDIDA")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	top.add_child(title)
	_expand(top, UI.label("2 a 6 jogadores neste PC     ·     Sem bots", 21, UI.TEXT_DIM))
	top.add_child(_button("VOLTAR    Esc", _dismiss))

	var config := _row(box, 20)
	config.add_child(UI.header("Modo"))
	_expand(config, UI.label(Net.RULES_NAMES[_rules], 25))
	config.add_child(UI.header("Pista" if _rules == Net.Rules.KART else "Mapa"))
	_expand(config, UI.label(Maps.NAMES[_map_id], 25))
	if _rules == Net.Rules.KART:
		config.add_child(UI.header("Distância"))
		_expand(config, UI.label(Net.laps_text(_laps), 25, KART_TINT))
	var join := _row(box)
	join.add_child(UI.header("Entrar na partida"))
	_expand(join, UI.label("Pressione Start no controle ou Espaço no teclado. Também dá para clicar abaixo.", 19, UI.TEXT_DIM))
	_devices = _row(box)
	var teams := _row(box, 24)
	for team in (1 if _kart else 2):
		_build_slots(teams, team)
	var team_hint := "" if _kart else "▲  ▼   Trocar de time          "
	var hint := "◀  ▶   Carro          " + team_hint + "Y   Propulsor          B   Sair          Start novamente ou Enter   Iniciar"
	if _fight:
		hint = "B   Sair          Start novamente ou Enter   Escolher os motoristas na próxima tela"
	box.add_child(UI.label(hint, 20, UI.TEXT_DIM))
	var bottom := _row(box)
	if not _kart:
		bottom.add_child(_button("EQUILIBRAR TIMES", _balance))
	_status = UI.label("", 21)
	_expand(bottom, _status)
	_start_button = _button("ESCOLHER PILOTOS" if _fight else "INICIAR PARTIDA     Enter", _start, 23)
	_start_button.custom_minimum_size = Vector2(340, 58)
	_start_button.add_theme_stylebox_override("normal", UI._box(Color(.09, .32, .73), UI.ACCENT, 5, 1, 5, .1))
	bottom.add_child(_start_button)
	Input.joy_connection_changed.connect(_connection_changed)
	_refresh()


func _row(parent: Control, gap := 12) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", gap)
	parent.add_child(row)
	return row


func _expand(parent: Control, child: Control) -> void:
	child.size_flags_horizontal = SIZE_EXPAND_FILL
	parent.add_child(child)


func _button(text: String, action: Callable, font := 20) -> Button:
	var b := UI.button(text, action, 44, font)
	b.focus_mode = FOCUS_NONE  # cada controle comanda sua própria vaga
	return b


func _build_slots(parent: Control, team: int) -> void:
	var color: Color = KART_TINT if _kart else Car.TEAM_COLORS[team]
	var panel := UI.panel()
	panel.add_theme_stylebox_override("panel", UI._box(Color("0b1428").lerp(color, .11), color, 0, 1, 9, 0, 8, 5))
	_expand(parent, panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)
	var header := _row(col)
	var heading := "PILOTOS" if _kart else ("TIME AZUL" if team == 0 else "TIME LARANJA")
	var title := UI.label(heading, 27, color.lightened(.38))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_expand(header, title)
	var count := UI.label("", 22, UI.TEXT_DIM)
	header.add_child(count)
	_counts.append(count)
	var slots: Container
	if _kart:
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 18)
		grid.add_theme_constant_override("v_separation", 8)
		slots = grid
	else:
		slots = VBoxContainer.new()
		slots.add_theme_constant_override("separation", 8)
	col.add_child(slots)
	_columns.append(slots)
	for i in (MAX_PLAYERS if _kart else PER_TEAM):
		var empty := UI.label("Vaga livre", 21, Color(UI.TEXT_DIM, .58))
		empty.custom_minimum_size.y = 112
		empty.add_theme_stylebox_override("normal", UI._box(Color(0, 0, 0, .14), Color(color, .2), 0, 1))
		_expand(slots, empty)


func _device_name(device: int) -> String:
	return "Teclado + mouse" if device == KEYBOARD else "Controle %d" % (device + 1)


func _build_card(device: int, player: Dictionary) -> void:
	var card := PanelContainer.new()
	card.custom_minimum_size.y = 112
	card.add_theme_stylebox_override("panel", UI._box(Color(.018, .035, .078, .74)))
	var col := VBoxContainer.new()
	card.add_child(col)
	var top := _row(col, 10)
	var number := UI.label("", 24)
	top.add_child(number)
	var edit := LineEdit.new()
	edit.text = player.name
	edit.max_length = 16
	edit.context_menu_enabled = false
	edit.select_all_on_focus = true
	edit.text_changed.connect(func(t): player.name = t.strip_edges())
	_expand(top, edit)
	top.add_child(UI.label(_device_name(device), 19, UI.TEXT_DIM))
	if not _kart:
		top.add_child(_button("Trocar time", _change_team.bind(device), 18))
	var leave := _button("✕", _leave.bind(device), 17)
	leave.tooltip_text = "Remover jogador"
	top.add_child(leave)
	if _fight:
		col.add_child(UI.label("Escolha seu piloto na próxima tela", 18, KART_TINT))
		_cards[device] = {"card": card, "number": number, "name": edit}
		_expand(_columns[0], card)
		return
	var car := _row(col, 8)
	car.add_child(_button("◀", _step_car.bind(device, -1)))
	var skin := UI.label("", 21)
	skin.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_expand(car, skin)
	car.add_child(_button("▶", _step_car.bind(device, 1)))
	var boost := _button("", _toggle_boost.bind(device), 18)
	boost.custom_minimum_size.x = 186
	car.add_child(boost)
	_cards[device] = {"card": card, "number": number, "name": edit, "skin": skin, "boost": boost}
	_expand(_columns[0 if _kart else player.team], card)
	_update_car(device)


func _update_car(device: int) -> void:
	var player: Dictionary = _players[device]
	_cards[device].skin.text = SkinLoader.display_name(player.skin)
	_cards[device].boost.text = "Boost   ·   Fogo" if player.boost == Car.Boost.FIRE else "Boost   ·   Fumaça"


func _step_car(device: int, step: int) -> void:
	if _fight:
		return
	var i := _skins.find(_players[device].skin)
	_players[device].skin = _skins[wrapi(i + step, 0, _skins.size())]
	_update_car(device)


func _toggle_boost(device: int) -> void:
	if _fight:
		return
	_players[device].boost = Car.Boost.SMOKE if _players[device].boost == Car.Boost.FIRE else Car.Boost.FIRE
	_update_car(device)


func _connected() -> Array:
	return Input.get_connected_joypads()


func _connection_changed(device: int, connected: bool) -> void:
	if not connected and _players.has(device):
		_leave(device)
	else:
		_refresh()


func _team_size(team: int) -> int:
	var n := 0
	for p in _players.values():
		if p.team == team:
			n += 1
	return n


func _join(device: int) -> void:
	if _players.has(device) or _players.size() >= MAX_PLAYERS:
		return
	if device != KEYBOARD and not _connected().has(device):
		return
	var team := 0 if _team_size(0) <= _team_size(1) else 1
	var skin := maxi(_skins.find(Net.local_skin), 0)
	var pilot := Net.local_name.left(16) if _players.is_empty() and Net.local_name != "Jogador" else ""
	_players[device] = {"device": device, "team": team, "name": pilot,
			"skin": _skins[(skin + _players.size()) % _skins.size()], "boost": Net.local_boost}
	_build_card(device, _players[device])
	_refresh()


func _leave(device: int) -> void:
	var card: Control = _cards[device].card
	card.get_parent().remove_child(card)
	card.queue_free()
	_cards.erase(device)
	_players.erase(device)
	_refresh()


func _balance() -> void:
	var i := 0
	for p in _players.values():
		p.team = i % 2
		i += 1
	_refresh()


func _change_team(device: int) -> void:
	if _kart:
		return
	var target: int = 1 - _players[device].team
	if _team_size(target) == PER_TEAM:
		# Mesmo em 3x3 dá para trocar de lado sem excluir um jogador.
		for p in _players.values():
			if p.team == target:
				p.team = 1 - target
				break
	_players[device].team = target
	_refresh()


func _refresh() -> void:
	for child in _devices.get_children():
		_devices.remove_child(child)
		child.queue_free()
	var pads := _connected()
	var devices := [KEYBOARD]
	devices.append_array(pads.slice(0, MAX_PLAYERS))
	for id in devices:
		var active := _players.has(id)
		var b := _button(("✓  " if active else "+  ") + _device_name(id), _join.bind(id), 19)
		b.disabled = active or _players.size() == MAX_PLAYERS
		if active:
			var tint: Color = KART_TINT if _kart else Car.TEAM_COLORS[_players[id].team]
			b.add_theme_color_override("font_disabled_color", tint.lightened(.48))
		_devices.add_child(b)
	if pads.is_empty():
		_expand(_devices, UI.label("Conecte um controle para jogar com o teclado ou dois para jogar só com controles.", 19, UI.TEXT_DIM))
	var sizes := [0, 0]
	var index := 0
	for id in _players:
		index += 1
		if _kart:
			_players[id].team = (index - 1) % 2
		var team: int = 0 if _kart else _players[id].team
		var slots := _columns[team]
		var card: Control = _cards[id].card
		if card.get_parent() != slots:
			card.reparent(slots, false)
		slots.move_child(card, sizes[team])
		sizes[team] += 1
		_cards[id].number.text = "J%d" % index
		_cards[id].number.add_theme_color_override("font_color", KART_TINT if _kart else Car.TEAM_COLORS[team].lightened(.42))
		_cards[id].name.placeholder_text = "Jogador %d" % index
	for team in _columns.size():
		var capacity := MAX_PLAYERS if _kart else PER_TEAM
		_counts[team].text = "%d / %d" % [sizes[team], capacity]
		for child in _columns[team].get_children():
			if child is Label:
				child.visible = child.get_index() < capacity
	_update_status()


func _update_status() -> void:
	var sizes := [_team_size(0), _team_size(1)]
	_start_button.disabled = _players.size() < 2 if _kart else 0 in sizes
	if _players.size() < 2:
		_status.text = "Aguardando jogadores" if _players.is_empty() else "Falta pelo menos mais um jogador."
	elif _fight:
		_status.text = "%d participantes na mesma tela" % _players.size()
	elif _kart:
		_status.text = "%d pilotos prontos para largar" % _players.size()
	elif _start_button.disabled:
		_status.text = "Coloque pelo menos um jogador em cada time."
	else:
		_status.text = "%d × %d     ·     Times prontos" % [sizes[0], sizes[1]]


func _start() -> void:
	if _start_button.disabled:
		return
	var pads := _connected()
	for id in _players.keys():
		if id != KEYBOARD and not pads.has(id):
			_leave(id)
			return
	var players := _players.values().duplicate(true)
	for i in players.size():
		if players[i].name.is_empty():
			players[i].name = "Jogador %d" % (i + 1)
	start_requested.emit(players, _map_id, _rules)


func _dismiss() -> void:
	dismissed.emit()
	queue_free()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or is_queued_for_deletion():
		return
	if event is InputEventMouseButton and event.pressed:
		var focus := get_viewport().gui_get_focus_owner()
		if focus is LineEdit and not focus.get_global_rect().has_point(event.position):
			focus.release_focus()
	elif event is InputEventJoypadMotion:
		get_viewport().set_input_as_handled()
	elif event is InputEventJoypadButton:
		get_viewport().set_input_as_handled()
		if event.pressed:
			_pad(event.device, event.button_index)
	elif event is InputEventKey:
		var focus := get_viewport().gui_get_focus_owner()
		if focus is LineEdit and is_ancestor_of(focus):
			if event.keycode not in [KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER, KEY_TAB]:
				return
			get_viewport().set_input_as_handled()
			if event.pressed:
				focus.release_focus()
			return
		get_viewport().set_input_as_handled()
		if not event.pressed or event.echo:
			return
		match event.keycode:
			KEY_ESCAPE: _dismiss()
			KEY_SPACE: _join(KEYBOARD)
			KEY_ENTER, KEY_KP_ENTER: _start()
			KEY_LEFT, KEY_RIGHT:
				if _players.has(KEYBOARD):
					_step_car(KEYBOARD, -1 if event.keycode == KEY_LEFT else 1)
			KEY_UP, KEY_DOWN:
				if _players.has(KEYBOARD):
					_change_team(KEYBOARD)


func _pad(device: int, button: JoyButton) -> void:
	if button == JOY_BUTTON_START and not _players.has(device):
		_join(device)
	elif _players.has(device):
		match button:
			JOY_BUTTON_B: _leave(device)
			JOY_BUTTON_START: _start()
			JOY_BUTTON_DPAD_LEFT: _step_car(device, -1)
			JOY_BUTTON_DPAD_RIGHT: _step_car(device, 1)
			JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN: _change_team(device)
			JOY_BUTTON_Y: _toggle_boost(device)
	elif button == JOY_BUTTON_B and _players.is_empty():
		_dismiss()
