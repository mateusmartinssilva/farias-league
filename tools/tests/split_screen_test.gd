extends SceneTree
## Integração com a cena real, sem depender de controles físicos.
## godot --headless --path . --script res://tools/tests/split_screen_test.gd

var checks := 0
var failures := 0
var net: Node
var match_scene: PackedScene


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, note: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FALHA ", note)


func _button(id: int, code: JoyButton, down := true) -> void:
	var e := InputEventJoypadButton.new()
	e.device = id
	e.button_index = code
	e.pressed = down
	Input.parse_input_event(e)


func _gas(id: int, power: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = id
	e.axis = JOY_AXIS_TRIGGER_RIGHT
	e.axis_value = power
	Input.parse_input_event(e)


func _run() -> void:
	physics_interpolation = false
	Input.use_accumulated_input = false
	net = root.get_node("Net")
	var settings := root.get_node("Settings")
	settings.reset_camera()
	match_scene = load("res://scenes/game.tscn")
	for count in [2, 3, 4, 5, 6]:
		_test_match(count)
		await process_frame
		_check(not root.disable_3d, "a tela principal foi reativada")
	net.start_offline()
	var solo = match_scene.instantiate()
	root.add_child(solo)
	_check(not solo.split and solo.sim.cars.size() == 2 and solo.camera.current, "treino após tela dividida")
	solo.free()
	net.leave()
	await create_timer(.18).timeout
	print("split_screen_test: ", checks - failures, "/", checks)
	quit(1 if failures else 0)


func _test_match(count: int) -> void:
	var roster := []
	for i in count:
		var id := (i + 1) * 2 if i > 0 or count == 2 else -1
		roster.append({"device": id, "skin": "octane.glb", "boost": 0, "name": "Pessoa%d" % i, "team": i % 2})
	var rule: int = net.Rules.MIXED if count == 4 else (net.Rules.TWISTED_METAL if count == 6 else net.Rules.TEAMS)
	var map := "porto" if count == 6 else ("district13" if count == 4 else "farias")
	_check(not net.start_local([roster[0],roster[0]], map, rule), "vaga duplicada")
	_check(net.start_local(roster, map, rule), "configuração aceita")
	var g = match_scene.instantiate()
	root.add_child(g)
	var split = g.split
	_check(g.sim.local_multiplayer and not g.bots and root.disable_3d, "ambiente local")
	_check(split.cameras.size() == count and g.sim.cars.size() == count, "um carro e uma visão por pessoa")
	_check(split.combat_huds.size() == (count if g.sim.twisted_metal else 0), "HUD individual")
	if g.sim.twisted_metal:
		_check(g.combat_view.rigs.size() == count and split.combat_huds[1].rigs.is_empty(), "armas sem duplicar")
	var used := 0.0
	for i in count:
		var cam = split.cameras[i]
		var view = split.views[i]
		_check(cam.target == g.car_nodes[i] and cam.device == roster[i].device, "carro correto")
		_check(view.world_3d == root.world_3d and view.get_camera_3d() == cam, "mundo compartilhado")
		_check(view.size.x > 1 and view.size.y > 1, "resolução positiva")
		var rect: Rect2 = split.tiles[i].get_rect()
		used += rect.get_area()
		_check(Rect2(Vector2.ZERO, split.size).encloses(rect), "câmera dentro da janela")
		for j in i:
			_check(not rect.intersects(split.tiles[j].get_rect()), "sem sobreposição")
	_check(used > split.size.x * split.size.y * .84, "uso da área de jogo")
	g.sim.state = MatchSim.State.PLAYING
	g.sim.events.clear()
	var old: bool = split.cameras[0].ball_cam
	_button(4, JOY_BUTTON_Y)
	_button(4, JOY_BUTTON_Y, false)
	_check(split.cameras[0].ball_cam == old and split.cameras[1].ball_cam == (not old and not g.sim.battle_only), "Y individual")
	var basis: Basis = g.car_nodes[1].global_basis
	_button(4, JOY_BUTTON_RIGHT_STICK)
	for c in split.cameras:
		c._process(.016)
	var rear: Vector3 = -split.cameras[1].global_basis.z
	_check(rear.dot(basis.z) > .85 and basis == g.car_nodes[1].global_basis, "R3 olha para trás sem virar o carro")
	_check((-split.cameras[0].global_basis.z).dot(g.car_nodes[0].global_basis.z) < 0, "outro jogador olha para frente")
	_button(4, JOY_BUTTON_RIGHT_STICK, false)
	_gas(4, 1)
	for i in 95:
		g._physics_process(RL.DT)
	_gas(4, 0)
	_button(4, JOY_BUTTON_BACK)
	g._update_scoreboard()
	_check(g.scoreboard.visible, "placar com o segundo controle")
	_button(4, JOY_BUTTON_BACK, false)
	g._update_scoreboard()
	_check(not g.scoreboard.visible, "fecha o placar")
	_check(g.sim.cars[1].vel.length() > 2 and g.sim.cars[0].vel.length() < 1, "RT só dirige o veículo certo")
	if g.sim.twisted_metal:
		_button(4, JOY_BUTTON_DPAD_UP)
		g._physics_process(RL.DT)
		_button(4, JOY_BUTTON_DPAD_UP, false)
		_check(g.sim.combat.slots[1].reload > 0 and g.sim.combat.slots[0].reload == 0, "bazuca individual")
		g.sim.combat.slots[1].shield = 0
	g.sim._demolish(1,0)
	g._handle_events()
	_check(split.cameras[1].target == g.car_nodes[0] and not g.death_replay.active, "câmera da vítima")
	g.sim.cars[1].demo_respawn_timer = 0
	g._physics_process(RL.DT)
	_check(split.cameras[1].target == g.car_nodes[1], "respawn restaura câmera")
	_button(4, JOY_BUTTON_START)
	_button(4, JOY_BUTTON_START, false)
	_check(g.paused and g._resume.has_focus(), "Start abre o menu da partida")
	_button(4, JOY_BUTTON_A)
	_button(4, JOY_BUTTON_A, false)
	_check(not g.paused, "A confirma Continuar")
	_button(14, JOY_BUTTON_START)
	_button(14, JOY_BUTTON_START, false)
	_check(not g.paused, "controle fora da partida")
	var connected := []
	for player: Dictionary in roster:
		if player.device != 4:
			connected.append(player.device)
	split.check_devices(connected)
	var tick: int = g.sim.tick
	g._set_paused(false)
	g._physics_process(RL.DT)
	_check(g.paused and g.sim.tick == tick and g._resume.disabled, "pausa com controle ausente")
	split._connection(4, true)
	_check(g.paused and not g._resume.disabled, "reconectou no mesmo dispositivo")
	split._connection(4, false)
	_button(13, JOY_BUTTON_A)
	_button(13, JOY_BUTTON_A, false)
	_check(split.cameras[1].device == 13 and split.missing.is_empty() and g.paused, "troca sem perder o jogo")
	_button(13, JOY_BUTTON_START)
	_button(13, JOY_BUTTON_START, false)
	_check(not g.paused, "retomada com Start")
	if g.replay:
		var r = g.replay
		g.sim.state = MatchSim.State.GOAL
		r.on_goal({"scorer":1, "team":1, "speed":10.0, "assist":-1})
		r.record() # o gol fica registrado antes da transição
		r._start = r._total - 92
		r._end = r._total - 1
		r._start_playback()
		g._process(.016)
		_check(not root.disable_3d and not split.visible and r._cam.current, "replay de gol compartilhado")
		_button(13, JOY_BUTTON_A)
		_button(13, JOY_BUTTON_A, false)
		_check(g._skip_voted and g.sim.events[-1].skip, "novo controle pula o replay")
		r.on_kickoff()
		g._process(.016)
		_check(root.disable_3d and split.visible and split.cameras[0].target == g.car_nodes[0], "volta às divisões")
	g.sim.state = MatchSim.State.GAME_OVER
	g.scoreboard.show_final(0)
	g.scoreboard._buttons.get_child(0).grab_focus()
	_button(13, JOY_BUTTON_A)
	_button(13, JOY_BUTTON_A, false)
	_check(not g.scoreboard.visible and g.sim.cars.size() == count and split.cameras[1].device == 13, "revanche")
	g.free()
	net.leave()
	_check(net.local_players.is_empty(), "limpeza ao sair")
