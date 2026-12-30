extends SceneTree
## godot --headless --path . --script res://tools/tests/battle_test.gd

var checks := 0
var failed := 0


func _initialize() -> void:
	_rules()
	_final_tick()
	_overtime()
	_network()
	_departures()
	print("battle_test: ", checks - failed, "/", checks)
	quit(0 if failed == 0 else 1)


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		print("FALHA: ", what)


func _arena(battle := true) -> MatchSim:
	var sim := MatchSim.new()
	sim.twisted_metal = true
	sim.battle_only = battle
	for team in [0, 1]:
		sim.add_car(team)
	sim.restart_match()
	sim.events.clear()
	return sim


func _duel(sim: MatchSim) -> void:
	sim.state = MatchSim.State.PLAYING
	for i in 2:
		sim.cars[i].reset(Transform3D(Basis(Vector3.UP, i * PI), Vector3(8, RL.CAR_SPAWN_REST_Z, 4 - 8 * i)))
		sim.combat.slots[i].hp = CombatSim.GUN_DAMAGE
		sim.combat.slots[i].shield = 0
		sim.combat.slots[i].gun_wait = 0


func _fire() -> CarControls:
	var c := CarControls.new()
	c.gun = true
	return c


func _rules() -> void:
	var sim := _arena()
	_check(not sim.ball_active and sim.clock == 300, "sem bola desde a contagem")
	sim.step([_fire(), _fire()])
	_check(sim.combat.slots[0].gun_wait == 0 and sim.clock == 300, "contagem protegida")
	_duel(sim)
	sim.ball.pos.z = RL.GOAL_SCORE_Z + RL.BALL_RADIUS + .2
	sim.ball.vel = Vector3(0, 0, 20)
	var pos := sim.ball.pos
	sim.step([])
	_check(sim.score == PackedInt32Array([0, 0]) and sim.state == MatchSim.State.PLAYING, "nunca marca gol")
	_check(sim.ball.pos == pos and sim.last_touch == -1, "bola fora da simulação")
	sim.step([_fire(), null])
	_check(sim.score == PackedInt32Array([1, 0]) and sim.deaths[1] == 1, "um ponto por eliminação")
	_check(sim.stats[0][MatchSim.Stat.DEMOS] == 1 and sim.stats[0][MatchSim.Stat.GOALS] == 0, "estatísticas de batalha")
	_check(sim.cars[1].is_demoed and sim.state == MatchSim.State.PLAYING, "a luta continua")
	sim._demolish(1, 0)
	_check(sim.score[0] == 1, "não soma a mesma eliminação duas vezes")
	for j in 365:
		sim.step([])
	_check(not sim.cars[1].is_demoed and sim.combat.slots[1].hp == 100, "reaparecimento")
	sim._demolish(1, 0)
	_check(sim.score[0] == 1 and sim.combat.slots[1].shield > 0, "proteção")
	sim.restart_match()
	_check(sim.deaths[1] == 0 and not sim.ball_active and sim.score[0] == 0, "revanche limpa")
	var mixed := _arena(false)
	_duel(mixed)
	mixed.step([_fire(), null])
	_check(mixed.cars[1].is_demoed and mixed.score[0] == 0 and mixed.ball_active, "Misto preservado")
	mixed.ball.pos.z = -RL.GOAL_SCORE_Z - RL.BALL_RADIUS - .2
	mixed.step([])
	_check(mixed.score[0] == 1 and mixed.state == MatchSim.State.GOAL, "gol no Misto")


func _final_tick() -> void:
	var sim := _arena()
	_duel(sim)
	sim.clock = RL.DT
	sim.ball.touching_ground = false
	sim.step([null, _fire()])
	_check(sim.winner == 1 and sim.score[1] == 1 and sim.clock == 0, "acerto no último instante")
	_check(sim.state == MatchSim.State.GAME_OVER and not sim.waiting_ball_ground, "fim sem depender da bola")
	sim._demolish(1, 0)
	sim.step([_fire(), _fire()])
	_check(sim.score[0] == 0 and sim.winner == 1, "placar final congelado")
	_check(sim.events.filter(func(e): return e.type == "game_over").size() == 1, "fim único")


func _overtime() -> void:
	var sim := _arena()
	_duel(sim)
	sim.clock = RL.DT
	sim.step([])
	_check(sim.overtime and sim.state == MatchSim.State.PLAYING and sim.clock == 0, "morte súbita")
	_check(sim.events.size() == 1 and sim.events[0].type == "overtime", "sem novo kickoff")
	sim.step([_fire(), _fire()])
	_check(sim.score == PackedInt32Array([1, 1]) and sim.winner == -1 and sim.clock > 0, "eliminação simultânea")
	_duel(sim)
	sim.step([_fire(), null])
	_check(sim.score[0] == 2 and sim.winner == 0 and sim.state == MatchSim.State.GAME_OVER, "desempate")
	sim.restart_match()
	_check(not sim.overtime and sim.winner == -1 and sim.clock == 300, "reinicia relógio")


func _network() -> void:
	var host := _arena()
	var other := _arena()
	_duel(host)
	host.score[0] = 310
	host.stats[0][MatchSim.Stat.DEMOS] = 310
	host.deaths[1] = 310
	host.clock = RL.DT
	host.step([_fire(), null])
	var packet := StreamPeerBuffer.new()
	host.write_snapshot(packet)
	packet.seek(0)
	other.read_snapshot(packet)
	_check(packet.get_available_bytes() == 0 and other.tick == host.tick, "leitura completa")
	_check(not other.ball_active and other.score[0] == 311 and other.deaths[1] == 311, "placar acima de 255")
	_check(other.stats[0][MatchSim.Stat.DEMOS] == 311 and other.winner == 0, "resultado no cliente")
	_check(other.combat.slots[1].hp == 0 and other.cars[1].is_demoed, "vida e demolição sincronizadas")


func _departures() -> void:
	var sim := _arena()
	sim.add_car(1)
	sim.restart_match()
	sim.player_left(1)
	_check(sim.winner == -1, "ainda há adversário")
	sim.player_left(2)
	_check(sim.winner == 0 and sim.state == MatchSim.State.GAME_OVER, "não espera um adversário que saiu")
	_check(sim.score[0] == 0 and sim.deaths[2] == 0, "saída não é eliminação")
