extends SceneTree
## Modo "Quem toma gol sai": sorteio, troca depois do gol, gol do jogador (e não do time),
## vitória com 5 gols, gol contra e jogador que sai no meio da partida.
##   godot --headless --path . --script res://tools/tests/winner_stays_test.gd

var _fails := 0


func _initialize() -> void:
	_draw()
	_full_match()
	_own_goal()
	_leavers()
	_snapshot()
	print("winner_stays_test: ", "OK" if _fails == 0 else "%d FALHAS" % _fails)
	quit(1 if _fails > 0 else 0)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		print("FALHA: ", what)


func _new_sim(seed_value: int) -> MatchSim:
	var sim := MatchSim.new()
	sim.winner_stays = true
	sim.rng.seed = seed_value
	for i in 3:
		sim.add_car(i % 2, "J%d" % i)
	sim.goal_pause = 0.1
	sim.restart_match()
	return sim


func _run_until(sim: MatchSim, state: MatchSim.State) -> void:
	for k in 2000:
		if sim.state == state:
			return
		sim.step([])
	_check(false, "a partida não chegou ao estado %d" % state)


## Põe a bola dentro do gol: ponto de quem joga por `team`. `touch` é o último carro que tocou nela.
func _goal(sim: MatchSim, team: int, touch := -1) -> Dictionary:
	_run_until(sim, MatchSim.State.PLAYING)
	sim.events.clear()
	sim.last_touch = touch
	sim.ball.pos = Vector3(0, 2, (RL.GOAL_SCORE_Z + RL.BALL_RADIUS + 0.3) * (-1.0 if team == 0 else 1.0))
	sim.ball.vel = Vector3.ZERO
	sim.step([])
	for e in sim.events:
		if e["type"] == "goal":
			return e
	_check(false, "não saiu gol")
	return {}


## Dois em campo, um de cada cor, e o de fora sem participar.
func _check_field(sim: MatchSim, what: String) -> void:
	var a := sim.active_car(0)
	var b := sim.active_car(1)
	_check(a >= 0 and b >= 0 and a != b and sim.bench not in [a, b], what + ": um de cada cor em campo")
	_check(sim.cars[sim.bench].is_demoed and sim.cars[sim.bench].pos.y < -10.0, what + ": quem está de fora não fica no campo")
	_check(not sim.cars[a].is_demoed and not sim.cars[b].is_demoed, what + ": quem joga está no campo")
	for team in 2:
		_check(sim.score[team] == sim.stats[sim.active_car(team)][MatchSim.Stat.GOALS], what + ": o placar mostra os gols de quem está em campo")


func _draw() -> void:
	var benched := [0, 0, 0]
	for s in 3000:
		benched[_new_sim(s * 7919).bench] += 1
	for n in benched:
		_check(n > 850 and n < 1150, "sorteio equilibrado (%s)" % [benched])
	# "Jogar de novo" sorteia outra vez
	var sim := _new_sim(1)
	var seen := {}
	for k in 50:
		sim.restart_match()
		_check_field(sim, "sorteio")
		seen[sim.bench] = true
	_check(seen.size() == 3, "jogar de novo sorteia de novo")


func _full_match() -> void:
	for s in 30:
		var sim := _new_sim(s)
		var goals := [0, 0, 0]
		while true:
			_check_field(sim, "partida")
			var team := randi() % 2
			var scorer := sim.active_car(team)
			var loser := sim.active_car(1 - team)
			var out := sim.bench
			goals[scorer] += 1
			var e := _goal(sim, team, scorer)
			_check(e["scorer"] == scorer and e["goals"] == goals[scorer], "o gol é de quem marcou")
			if goals[scorer] == MatchSim.STAYS_GOALS:
				_check(not e.has("out"), "no gol da vitória ninguém troca")
				_run_until(sim, MatchSim.State.GAME_OVER)
				_check(sim.active_car(sim.winner) == scorer, "ganha quem fez 5 gols")
				break
			_check(sim.winner < 0, "ninguém ganha antes de 5 gols")
			_check(e["out"] == loser and e["in"] == out, "o aviso do gol diz quem sai e quem entra")
			_run_until(sim, MatchSim.State.COUNTDOWN)
			_check(sim.bench == loser and sim.active_car(team) == scorer and sim.active_car(1 - team) == out,
				"quem tomou o gol sai, quem marcou continua na mesma cor")
			for i in 3:
				_check(sim.stats[i][MatchSim.Stat.GOALS] == goals[i], "os gols acompanham o jogador")
		sim.restart_match()
		_check(sim.score[0] == 0 and sim.score[1] == 0 and sim.stats[0][0] + sim.stats[1][0] + sim.stats[2][0] == 0, "jogar de novo zera os gols")
	# Sem tempo limite: 6 minutos parados não acabam a partida
	var idle := _new_sim(5)
	_run_until(idle, MatchSim.State.PLAYING)
	idle.ball_active = false
	for k in 360 * 120:
		idle.step([])
	_check(idle.state == MatchSim.State.PLAYING and idle.clock > 359.0, "não acaba por tempo")


func _own_goal() -> void:
	for touch_team in [-1, 1]:
		var sim := _new_sim(9)
		var scorer := sim.active_car(0)
		var loser := sim.active_car(1)
		var e := _goal(sim, 0, loser if touch_team == 1 else -1)
		_check(e["scorer"] == scorer and sim.stats[scorer][MatchSim.Stat.GOALS] == 1, "gol contra vale para o adversário")
		_check(sim.stats[scorer][MatchSim.Stat.SHOTS] == 0, "gol contra não conta como chute")
		_run_until(sim, MatchSim.State.COUNTDOWN)
		_check(sim.bench == loser, "quem fez gol contra sai")


func _leavers() -> void:
	# Quem joga sai da partida: o de fora entra na hora
	var sim := _new_sim(3)
	_run_until(sim, MatchSim.State.PLAYING)
	var gone := sim.active_car(0)
	var other := sim.active_car(1)
	var waiting := sim.bench
	sim.player_left(gone)
	_check(sim.bench == gone and sim.active_car(0) == waiting and sim.active_car(1) == other, "o de fora entra no lugar de quem saiu")
	_check_field(sim, "depois da saída")
	var e := _goal(sim, 1)
	_check(not e.has("out"), "com dois jogadores não tem troca")
	_run_until(sim, MatchSim.State.COUNTDOWN)
	_check(sim.bench == gone, "quem saiu não volta")
	for k in 30:
		sim.restart_match()
		_check(sim.bench == gone, "quem saiu não é sorteado")
	# O de fora sai: os outros dois continuam sem troca
	sim = _new_sim(4)
	var out := sim.bench
	sim.player_left(out)
	_goal(sim, 0)
	_run_until(sim, MatchSim.State.COUNTDOWN)
	_check(sim.bench == out, "o de fora saiu e a partida segue 1x1")
	# Quem marcou sai durante a comemoração: jogam quem tomou o gol e quem estava de fora
	sim = _new_sim(6)
	var scorer := sim.active_car(0)
	var loser := sim.active_car(1)
	_goal(sim, 0)
	sim.player_left(scorer)
	_run_until(sim, MatchSim.State.COUNTDOWN)
	_check(sim.bench == scorer and sim.active_car(1) == loser, "quem marcou saiu durante o replay")


func _snapshot() -> void:
	var host := _new_sim(11)
	_goal(host, 0)
	_run_until(host, MatchSim.State.COUNTDOWN)
	var buf := StreamPeerBuffer.new()
	host.write_snapshot(buf)
	buf.seek(0)
	var client := _new_sim(11)
	client.read_snapshot(buf)
	_check(client.bench == host.bench and client.car_team == host.car_team and client.score == host.score, "o cliente recebe a troca")
	_check(client.cars[client.bench].is_demoed, "o cliente esconde quem está de fora")
	_check(buf.get_position() == buf.get_size(), "snapshot lido inteiro")
