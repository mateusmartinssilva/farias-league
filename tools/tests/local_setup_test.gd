extends SceneTree
## Dois a seis controles simulados, sem depender de hardware nem alterar preferências.

var _checks := 0
var _failed := 0
var _starts := []
var _closed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, reason: String) -> void:
	_checks += 1
	if not ok:
		print("FALHA: ", reason)
		_failed += 1


func _press(device: int, button: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.device = device
	event.button_index = button
	event.pressed = true
	root.push_input(event)
	event.pressed = false
	root.push_input(event)


func _key(key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	root.push_input(event)
	event.pressed = false
	root.push_input(event)


func _click(control: Control) -> void:
	var event := InputEventMouseButton.new()
	event.position = control.get_global_rect().get_center()
	event.global_position = event.position
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	root.push_input(event, true)
	event.pressed = false
	root.push_input(event, true)


func _run() -> void:
	# Como nos testes do menu, só carregamos a tela depois dos autoloads.
	var mock := GDScript.new()
	mock.source_code = """extends "res://scripts/local_setup.gd"
var connected := []
func _connected() -> Array:
	return connected
"""
	if mock.reload() != OK:
		quit(1)
		return
	var setup = mock.new()
	setup._rules = 3
	setup._map_id = "porto"
	root.size = Vector2i(960, 540)
	var back := Button.new()
	root.add_child(back)
	back.grab_focus()
	root.add_child(setup)
	setup.start_requested.connect(func(players, id, rules): _starts.append([players, id, rules]))
	setup.dismissed.connect(func(): _closed = true)
	_check(not back.has_focus(), "o menu de trás perdeu o foco")
	_press(4, JOY_BUTTON_START)
	_check(setup._players.is_empty(), "ignora controle ausente")
	_key(KEY_SPACE)
	_key(KEY_ENTER)
	_check(_starts.is_empty() and setup._players.has(-1), "teclado não joga sozinho")
	setup._leave(-1)
	setup.connected = [4, 7]
	setup._connection_changed(4, true)
	_check(setup._devices.get_child_count() == 3, "oferece os dois controles e o teclado")
	_press(4, JOY_BUTTON_A)
	_check(setup._players.is_empty(), "A não entra no lobby")
	for id in [4, 4, 7]:
		_press(id, JOY_BUTTON_START)
	_check(_starts.is_empty() and setup._players.keys() == [4, 7], "Start entra uma vez por dispositivo, sem exigir teclado")
	_press(7, JOY_BUTTON_DPAD_DOWN)
	_press(4, JOY_BUTTON_START)
	_check(_starts.is_empty(), "time vazio não pode começar")
	_press(7, JOY_BUTTON_DPAD_UP)
	var first: Dictionary = setup._players[4].duplicate()
	var second: Dictionary = setup._players[7].duplicate()
	_press(7, JOY_BUTTON_DPAD_RIGHT)
	_press(7, JOY_BUTTON_Y)
	_check(setup._players[4] == first, "controle 7 não mudou o primeiro jogador")
	_check(setup._players[7].boost != second.boost, "troca individual de propulsor")
	if setup._skins.size() > 1:
		_check(setup._players[7].skin != second.skin, "troca individual de carro")
	_press(7, JOY_BUTTON_START)
	_check(_starts.size() == 1, "Start inicia com dois controles")
	_check(_starts[0][0][0].device == 4 and _starts[0][0][1].device == 7, "preserva a ordem das telas")
	for button in [JOY_BUTTON_X, JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_LEFT_SHOULDER]:
		_press(4, button)
		_check(setup._rules == 3 and setup._map_id == "porto", "atalhos não alteram modo ou mapa")
	_check(_starts[0][1] == "porto" and _starts[0][2] == 3, "mantém a configuração escolhida antes de entrar")
	setup.connected.erase(4)
	setup._connection_changed(4, false)
	_check(setup._players.keys() == [7] and setup._start_button.disabled, "controle desconectado sai")
	_key(KEY_SPACE)
	_key(KEY_ENTER)
	_check(_starts.size() == 2 and _starts[1][0][1].device == -1, "um teclado e um controle")
	_check(_starts[0][0][0].device == 4, "os dados emitidos são independentes da tela")
	_press(7, JOY_BUTTON_B)
	_check(setup._players.keys() == [-1], "B remove só o próprio controle")
	setup._leave(-1)
	setup.connected = [0, 1, 2, 3, 4, 5]
	setup._connection_changed(0, true)
	for id in 6:
		await process_frame
		await process_frame
		_click(setup._devices.get_child(id + 1))
	_key(KEY_SPACE)
	_check(setup._players.size() == 6 and not setup._players.has(-1), "até seis dispositivos")
	var edit: LineEdit = setup._cards[0].name
	_click(edit)
	_check(edit.has_focus(), "editar o nome com o mouse")
	edit.text = "Isa"
	edit.text_changed.emit(edit.text)
	_click(setup._cards[0].boost)
	_check(not edit.has_focus(), "outro clique devolve os atalhos ao teclado")
	_press(0, JOY_BUTTON_DPAD_UP)
	_check(setup._team_size(0) == 3 and setup._team_size(1) == 3, "limite de três por time")
	setup._balance()
	_press(0, JOY_BUTTON_START)
	_check(_starts.size() == 3 and _starts[2][0].size() == 6 and _starts[2][1] == "porto" and _starts[2][2] == 3, "3x3 no Porto")
	_check(_starts[2][0][0].name == "Isa", "nome editado segue com o controle")
	for p in _starts[2][0]:
		_check(p.has_all(["device", "name", "team", "skin", "boost"]) and p.name != "", "dados de cada jogador")
	await process_frame
	await process_frame
	var area := Rect2((root.get_visible_rect().size - Vector2(1600, 900)) / 2, Vector2(1600, 900)).grow(1)
	for c: Control in setup.find_children("*", "Control", true, false):
		if c.is_visible_in_tree() and (c is Label or c is BaseButton or c is LineEdit or c is PanelContainer):
			_check(area.encloses(c.get_global_rect()), "limites da tela: " + str(c.get_path()))
	setup.connected.erase(1)
	_key(KEY_ENTER)
	_check(_starts.size() == 3 and not setup._players.has(1), "reconfere os dispositivos antes de começar")
	_key(KEY_ESCAPE)
	await process_frame
	_check(_closed and not is_instance_valid(setup), "Esc sinaliza e fecha")
	var kart = mock.new()
	kart._rules = 4
	kart._map_id = "lider"
	kart._laps = 7
	kart.connected = [2, 3, 5, 7, 9, 11]
	root.add_child(kart)
	kart.start_requested.connect(func(players, id, rules): _starts.append([players, id, rules]))
	_press(2, JOY_BUTTON_A)
	_check(kart._players.is_empty(), "A também não entra no kart")
	_key(KEY_SPACE)
	_key(KEY_ENTER)
	_check(kart._start_button.disabled and _starts.size() == 3, "kart precisa de dois pilotos")
	_press(2, JOY_BUTTON_START)
	_check(not kart._start_button.disabled and _starts.size() == 3, "o segundo piloto entra sem iniciar")
	var skin: String = kart._players[2].skin
	_press(2, JOY_BUTTON_DPAD_RIGHT)
	if kart._skins.size() > 1:
		_check(kart._players[2].skin != skin, "piloto escolhe seu carro")
	_press(2, JOY_BUTTON_START)
	_check(_starts.size() == 4 and _starts[3][0].size() == 2, "Start novamente inicia a corrida")
	for id in [3, 5, 7, 9, 11]:
		_press(id, JOY_BUTTON_START)
	_check(kart._players.keys() == [-1, 2, 3, 5, 7, 9], "até seis pilotos, sem iniciar ao tentar entrar com o sétimo")
	_key(KEY_UP)
	_press(2, JOY_BUTTON_DPAD_DOWN)
	_check(kart._players[-1].team == 0 and kart._players[2].team == 1, "sem troca de equipe no kart")
	_press(2, JOY_BUTTON_B)
	_press(11, JOY_BUTTON_START)
	_key(KEY_ENTER)
	_check(_starts.size() == 5 and _starts[4][1] == "lider" and _starts[4][2] == 4, "Enter inicia seis pilotos no Circuito Líder")
	for i in 6:
		var pilot: Dictionary = _starts[4][0][i]
		_check(pilot.device == [-1, 3, 5, 7, 9, 11][i] and pilot.team == i % 2, "ordem e cores após saída")
	await process_frame
	await process_frame
	var texts := []
	for control: Control in kart.find_children("*", "Control", true, false):
		if control.is_visible_in_tree() and (control is Label or control is BaseButton or control is LineEdit or control is PanelContainer):
			_check(area.encloses(control.get_global_rect()), "limites da corrida: " + str(control.get_path()))
			if control is Label or control is BaseButton:
				texts.append(control.text)
	_check("Circuito Líder" in texts and "Corrida de Kart" in texts, "mostra pista e modo")
	_check("7 voltas" in texts, "mostra as voltas escolhidas")
	var net = root.get_node("Net")
	_check(net.start_local(_starts[4][0], "lider", 4, kart._laps) and net.kart_laps == 7, "seis jogadores com sete voltas")
	_check(net.start_local(_starts[4][0], "waluigi", 4, 5) and net.map == "waluigi" and net.kart_laps == 5, "seis jogadores na pista de terra")
	net.leave()
	_check(not " ".join(texts).to_lower().contains("time"), "corrida sem times na interface")
	kart.free()
	back.free()
	print("local_setup_test: %d/%d" % [_checks - _failed, _checks])
	quit(1 if _failed else 0)
