extends SceneTree
## godot --headless --path . --script res://tools/tests/local_match_test.gd

enum Mode { TIMES, MISTO, TM, PORTO }

var checks := 0
var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		print("FALHA: ", label)


func _run() -> void:
	for mode in Mode.values():
		for blue in range(1, 4):
			for orange in range(1, 4):
				_lineup(mode, blue, orange)
		_return_together(mode)
		_occupied_return(mode)
		if mode in [Mode.TIMES, Mode.MISTO]:
			_football(mode)
		if mode != Mode.TIMES:
			_crossfire(mode)
	print("local_match_test: ", checks - failed, "/", checks)
	quit(1 if failed else 0)


func _match(mode: int, blue := 3, orange := 3) -> MatchSim:
	var sim := MatchSim.new()
	sim.local_multiplayer = true
	sim.twisted_metal = mode != Mode.TIMES
	sim.battle_only = mode == Mode.TM
	if mode == Mode.PORTO:
		sim.use_port()
	# O primeiro controle pode ser laranja. Os colegas nem sempre são consecutivos.
	for i in maxi(blue, orange):
		for team in [1, 0]:
			if i < (orange if team == 1 else blue):
				sim.add_car(team, "J%d" % (sim.cars.size() + 1))
	sim.restart_match()
	return sim


func _separated(sim: MatchSim) -> bool:
	for i in sim.cars.size():
		var p := sim.cars[i].pos
		if sim.cars[i].is_demoed or not ArenaSDF.inside_flat_area(p, 1, sim.port):
			return false
		if sim.port and PortLayout.nearby(p) >= 0:
			return false
		for j in i:
			if p.distance_to(sim.cars[j].pos) < 1.9:
				return false
	return true


func _lineup(mode: int, blue: int, orange: int) -> void:
	var sim := _match(mode, blue, orange)
	var label := "%s %dx%d" % [Mode.keys()[mode], blue, orange]
	_check(sim.cars.size() == blue + orange and sim.car_team.count(0) == blue
			and sim.car_team.count(1) == orange, label + " times")
	_check(sim.ball_active == (mode < Mode.TM) and sim.port == (mode == Mode.PORTO), label + " mapa")
	_check((sim.combat == null if mode == Mode.TIMES else sim.combat.slots.size() == blue + orange),
			label + " armas")
	for k in 10:
		sim.start_kickoff()
		_check(_separated(sim), label + " largada")
	var controls := []
	for i in sim.cars.size():
		var input := CarControls.new()
		input.throttle = (i + 1) / 6.0
		controls.append(input)
	sim.step(controls)
	_check(sim.cars.all(func(c): return c.last_controls.throttle == 0), label + " contagem")
	sim.state_timer = RL.DT
	sim.step(controls)
	for i in controls.size():
		_check(sim.cars[i].last_controls.throttle == controls[i].throttle, label + " controle %d" % i)
	# Uma equipe menor também pode vencer, sem depender do índice do primeiro controle.
	var winner := 1 if orange <= blue else 0
	var scorer := sim.car_team.rfind(winner)
	sim.clock = RL.DT
	if sim.battle_only:
		sim._demolish(sim.car_team.find(1 - winner), scorer)
		sim.step([])
	else:
		sim.last_touch = scorer
		sim.ball.touching_ground = false
		sim.ball.pos.z = (RL.GOAL_SCORE_Z + RL.BALL_RADIUS + .1) * (1 if winner else -1)
		sim.step([])
		sim.state_timer = RL.DT
		sim.step([])
	_check(sim.winner == winner and sim.state == MatchSim.State.GAME_OVER and sim.points[scorer] > 0,
			label + " resultado")


func _return_together(mode: int) -> void:
	var sim := _match(mode)
	sim.state = MatchSim.State.PLAYING
	# Os três colegas somem e voltam juntos. O retorno deve respeitar a mesma equipe.
	for victim in [1, 3, 5]:
		sim._demolish(victim, 0)
	_check(sim.score[1] == (3 if sim.battle_only else 0), "regra de pontuação")
	for tick in ceili(RL.DEMO_RESPAWN_TIME / RL.DT) - 1:
		sim.step([])
	_check(sim.cars[5].is_demoed and sim.cars[5].pos.y < 0, "aguarda o tempo de retorno")
	for tick in 2:
		sim.step([])
	_check(_separated(sim), "retorno simultâneo sem sobreposição")
	_check(sim.events.filter(func(e): return e.type == "respawn").size() == 3, "um retorno por carro")
	for victim in [1, 3, 5]:
		_check(sim.cars[victim].pos.z > 0, "retorno no lado azul")
		if sim.twisted_metal:
			var slot := sim.combat.slots[victim]
			_check(slot.hp == CombatSim.HP and slot.shield > 0, "retorno protegido")


func _occupied_return(mode: int) -> void:
	var sim := _match(mode)
	sim.state = MatchSim.State.PLAYING
	sim._demolish(0, 5)
	var spots := PortLayout.RETURN if sim.port else RL.RESPAWN_SPOTS
	for i in spots.size():
		var p := PortLayout.spawn(spots[i], true).origin if sim.port else RL.rl_to_godot_xy(-spots[i])
		p.y = RL.CAR_SPAWN_REST_Z
		sim.cars[i + 1].reset(Transform3D(Basis.IDENTITY, p))
	sim.cars[0].demo_respawn_timer = RL.DT
	sim.step([])
	_check(_separated(sim) and sim.cars[0].pos.z < 0, "vagas laranja ocupadas " + Mode.keys()[mode])


func _football(mode: int) -> void:
	var sim := _match(mode)
	sim.state = MatchSim.State.PLAYING
	sim.clock = RL.DT
	sim.ball.touching_ground = true
	sim.step([])
	_check(sim.overtime and sim.state == MatchSim.State.COUNTDOWN, "empate leva a nova saída")
	sim.state_timer = RL.DT
	sim.step([])
	sim._register_touch(1)
	sim._register_touch(3)
	sim._register_touch(5)
	sim.last_touch = 5
	sim.ball.reset(Vector3(0, 2, -RL.GOAL_SCORE_Z - RL.BALL_RADIUS - .1))
	sim.step([])
	_check(sim.state == MatchSim.State.GOAL and sim.score == PackedInt32Array([1, 0]), "gol azul")
	_check(sim.stats[5][MatchSim.Stat.GOALS] == 1 and sim.stats[3][MatchSim.Stat.ASSISTS] == 1
			and sim.stats[1][MatchSim.Stat.ASSISTS] == 0, "sexto jogador e última assistência")
	sim.state_timer = RL.DT
	sim.step([])
	_final(sim, 0)
	sim.restart_match()
	_check(sim.cars.size() == 6 and sim.points.count(0) == 6 and sim.winner < 0 and not sim.overtime,
			"revanche sem resíduos")


func _crossfire(mode: int) -> void:
	var sim := _match(mode)
	sim.state = MatchSim.State.PLAYING
	var fire := CarControls.new()
	fire.gun = true
	for i in 6:
		var team := sim.car_team[i]
		var pos := Vector3(-5 + floori(i / 2.0) * 5, RL.CAR_SPAWN_REST_Z, 5 - 10 * team)
		sim.cars[i].reset(Transform3D(Basis(Vector3.UP, PI * team), pos))
		sim.combat.slots[i].hp = CombatSim.GUN_DAMAGE
	if sim.battle_only:
		sim.clock = RL.DT
	# Três duelos em corredores paralelos. O segundo jogador é o único sobrevivente.
	sim.step([null, fire, fire, fire, fire, fire])
	_check(sim.events.filter(func(e): return e.type == "demo").size() == 5, "cinco eliminações")
	_check(sim.cars[0].is_demoed and not sim.cars[1].is_demoed and sim.stats[5][MatchSim.Stat.DEMOS] == 1,
			"cada tiro atribuído ao jogador certo")
	if sim.battle_only:
		_check(sim.score == PackedInt32Array([3, 2]) and sim.deaths.count(1) == 5, "placar após todos os tiros")
		_final(sim, 0)
	else:
		_check(sim.score == PackedInt32Array([0, 0]) and sim.ball_active, "eliminação no Misto não é gol")


func _final(sim: MatchSim, team: int) -> void:
	_check(sim.state == MatchSim.State.GAME_OVER and sim.winner == team, "vencedor")
	var points := sim.points.duplicate()
	var pos := sim.cars[1].pos
	var drive := CarControls.new()
	drive.throttle = 1
	sim.step([null, drive])
	_check(sim.points == points and sim.cars[1].pos == pos, "resultado encerrado")
	# Car e o tema do placar usam autoloads, carregados após a inicialização.
	var board = load("res://scripts/scoreboard.gd").new()
	board.sim = sim
	board.on_menu = func(): pass
	board.on_again = func(): pass
	root.add_child(board)
	board.show_final(sim.winner)
	_check(board.final_mode and board._buttons.get_child_count() == 2, "revanche e saída")
	_check(board._tables.get_child_count() == 2 and "AZUL" in board._title.text, "tabelas e título")
	for side in 2:
		var table := board._tables.get_child(side).get_child(0) as GridContainer
		_check(table.get_child_count() == 4 * table.columns, "três linhas de jogadores")
		var names := []
		for row in range(1, 4):
			names.append(table.get_child(row * table.columns).text)
		for i in sim.cars.size():
			if sim.car_team[i] == side:
				_check(sim.car_name[i] in " ".join(names), "jogador no time correto")
	if not sim.battle_only:
		_check("MVP: J6" in board._sub.text, "MVP do time vencedor")
	board.free()
