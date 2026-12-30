extends SceneTree
## godot --headless --path . --script res://tools/tests/combat_test.gd
## Exercita a simulação a 120 Hz, inclusive os pacotes que o cliente recebe.

var checks := 0
var failures := 0


func _initialize() -> void:
	_controls()
	_gun()
	_bomb()
	_respawn()
	_simultaneous()
	_score()
	_network()
	_bots()
	print("combat_test: ", checks - failures, "/", checks)
	quit(0 if failures == 0 else 1)


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FALHA: ", label)


func _place(sim: MatchSim, i: int, x: float, z: float) -> void:
	sim.cars[i].reset(Transform3D(Basis.IDENTITY, Vector3(x, RL.CAR_SPAWN_REST_Z, z)))


func _duel(armed := true) -> MatchSim:
	var sim := MatchSim.new()
	sim.twisted_metal = armed
	sim.add_car(0, "Azul", "mario_kart")
	sim.add_car(1, "Laranja", "octane")
	sim.restart_match()
	sim.events.clear()
	sim.state = MatchSim.State.PLAYING
	# Corredor paralelo à bola, a dez metros do adversário.
	_place(sim, 0, 8, 5)
	_place(sim, 1, 8, -5)
	return sim


func _fire(gun: bool, bazooka: bool) -> CarControls:
	var c := CarControls.new()
	c.gun = gun
	c.bazooka = bazooka
	return c


func _controls() -> void:
	for mask in 4:
		var c := _fire(mask & 1 != 0, mask & 2 != 0)
		c.jump = true
		c.boost = true
		c.handbrake = true
		c.steer = -1
		for other in [c.copy(), c.quantized()]:
			_check(other.gun == c.gun and other.bazooka == c.bazooka and other.jump
					and other.boost and other.handbrake and other.steer == -1, "controles %d" % mask)


func _gun() -> void:
	var sim := _duel()
	_place(sim, sim.add_car(0), 8, 1)
	_place(sim, sim.add_car(1), 8, -9)
	var slots := sim.combat.slots
	var fire := [_fire(true, false)]
	_check(slots[0].hp == 100 and slots[1].hp == 100, "vida inicial")
	sim.step(fire)
	_check(slots[0].hit and slots[1].hp == 92, "primeiro inimigo perde 8")
	_check(slots[2].hp == 100 and slots[3].hp == 100, "preserva aliado e inimigo atrás do alvo")
	for i in CombatSim.GUN_INTERVAL - 1:
		sim.step(fire)
	_check(slots[1].hp == 92 and slots[0].gun_wait == 1, "cadência ao segurar")
	sim.step(fire)
	_check(slots[1].hp == 84, "segundo disparo no intervalo certo")

	sim = _duel()
	_place(sim, 1, 20, -5)
	sim.step([_fire(true, true)])
	_check(not sim.combat.slots[0].hit and sim.combat.slots[1].hp == 100, "tiro fora da mira")
	for i in CombatSim.BOMB_TICKS:
		sim.step([])
	_check(sim.combat.slots[0].flight == 0 and sim.combat.slots[1].hp == 100, "bomba erra e expira")


func _bomb() -> void:
	var sim := _duel()
	_place(sim, sim.add_car(1), 9.5, -5)
	_place(sim, sim.add_car(0), 6.5, -5)
	_place(sim, sim.add_car(1), 12, -5)
	var slots := sim.combat.slots
	var s := slots[0]
	var fire := [_fire(false, true)]
	sim.step(fire)
	var start := sim.cars[0].pos + sim.cars[0].basis * (s.launcher + CombatSim.LAUNCHER_TIP)
	_check(s.flight > 0 and s.bomb.is_equal_approx(start), "bomba sai da bazuca")
	sim.step(fire)
	_check(s.bomb.z < start.z and slots[1].hp == 100, "viagem antes do impacto")
	for i in CombatSim.RELOAD - 2:
		sim.step(fire)
	_check(s.flight == 0 and s.reload == 1, "sem segundo lançamento durante recarga")
	_check(sim.events.filter(func(e): return e.type == "blast").size() == 1, "explosão única")
	_check(slots[1].hp == 40 and slots[2].hp > 40 and slots[2].hp < 100, "impacto e dano de área")
	_check(slots[3].hp == 100 and slots[4].hp == 100, "aliado próximo e oponente fora do raio")
	sim.step(fire)
	_check(s.flight > 0 and s.reload == CombatSim.RELOAD, "segundo lançamento")


func _respawn() -> void:
	var sim := _duel()
	var victim := sim.combat.slots[1]
	for i in 12 * CombatSim.GUN_INTERVAL + 1:
		sim.step([_fire(true, false)])
	_check(victim.hp == 0 and sim.cars[1].is_demoed, "demolição ao zerar a vida")
	_check(sim.stats[0][MatchSim.Stat.DEMOS] == 1 and sim.score == PackedInt32Array([0, 0]),
			"demolição conta na estatística, sem gol")
	sim.step([null, _fire(true, true)])
	_check(victim.gun_wait == 0 and victim.flight == 0, "carro demolido não dispara")
	for i in ceili(RL.DEMO_RESPAWN_TIME / RL.DT) + 1:
		if not sim.cars[1].is_demoed:
			break
		sim.step([])
	_check(not sim.cars[1].is_demoed and victim.hp == 100 and victim.shield > 0, "retorno protegido")
	_place(sim, 1, 8, -5)
	sim.step([_fire(true, true)])
	for i in CombatSim.SHIELD:
		sim.step([])
	_check(victim.hp == 100 and victim.shield == 0, "proteção contra as duas armas expira")
	sim.step([_fire(true, false)])
	_check(victim.hp == 92, "volta a receber dano")


func _simultaneous() -> void:
	var sim := _duel()
	sim.cars[1].basis = Basis(Vector3.UP, PI)
	for s in sim.combat.slots:
		s.hp = CombatSim.GUN_DAMAGE
	sim.step([_fire(true, false), _fire(true, false)])
	_check(sim.cars[0].is_demoed and sim.cars[1].is_demoed, "acertos fatais no mesmo tick")
	_check(sim.stats[0][MatchSim.Stat.DEMOS] == 1 and sim.stats[1][MatchSim.Stat.DEMOS] == 1,
			"cada atacante recebe uma demolição")


func _score() -> void:
	var sim := _duel()
	var fire := [_fire(true, true)]
	var s := sim.combat.slots[0]
	sim.state = MatchSim.State.COUNTDOWN
	sim.step(fire)
	_check(s.gun_wait == 0 and s.reload == 0, "armas desativadas na contagem")
	sim.state = MatchSim.State.PLAYING
	sim.step(fire)
	sim.last_touch = 0
	sim.ball.pos = Vector3(0, 2, -RL.GOAL_SCORE_Z - RL.BALL_RADIUS - .1)
	sim.step([])
	_check(sim.state == MatchSim.State.GOAL and sim.score[0] == 1
			and sim.stats[0][MatchSim.Stat.GOALS] == 1, "gol e artilheiro no combate")
	sim.state_timer = RL.DT
	sim.step(fire)
	_check(sim.state == MatchSim.State.COUNTDOWN and sim.score[0] == 1, "nova saída preserva placar")
	_check(sim.combat.slots[1].hp == 100 and s.gun_wait == 0 and s.reload == 0
			and s.flight == 0 and not s.hit, "saída restaura vida e limpa disparos")
	sim.restart_match()
	_check(sim.score[0] == 0 and sim.points[0] == 0, "reinício limpa placar")


func _network() -> void:
	for armed in [true, false]:
		var host := _duel(armed)
		var client := _duel(armed)
		if armed:
			host.combat.slots[0].shield = 30
		host.step([_fire(true, true)])
		var buf := StreamPeerBuffer.new()
		host.write_snapshot(buf)
		buf.seek(0)
		client.read_snapshot(buf)
		_check(buf.get_available_bytes() == 0 and host.tick == client.tick, "snapshot completo")
		if not armed:
			_check(host.combat == null and client.combat == null and not host.cars[1].is_demoed,
					"futebol normal ignora armas")
			continue
		var src := host.combat.slots[0]
		var dst := client.combat.slots[0]
		_check(client.combat.slots[1].hp == 92 and dst.shield == src.shield, "vida e escudo na rede")
		_check(dst.hit and dst.gun_wait == src.gun_wait and dst.end.distance_to(src.end) < .01,
				"trajetória da metralhadora na rede")
		_check(dst.flight > 0 and dst.reload == src.reload and dst.bomb.distance_to(src.bomb) < .01,
				"bomba em voo na rede")
		host.start_kickoff()
		buf.clear()
		host.write_snapshot(buf)
		buf.seek(0)
		client.read_snapshot(buf)
		_check(dst.flight == 0 and dst.gun_wait == 0 and not dst.hit and dst.reload == 0
				and dst.shield == 0 and client.combat.slots[1].hp == 100
				and buf.get_available_bytes() == 0, "novo snapshot limpa os efeitos na saída")


func _bots() -> void:
	for armed in [true, false]:
		var sim := _duel(armed)
		var brain := BotBrain.new(sim, BotBrain.Level.HARD)
		brain.add_bot(0)
		var c := brain.controls(0)
		_check(c.gun == armed and c.bazooka == armed, "bot só usa armas no combate")
		if armed:
			sim.step([c])
			_check(sim.combat.slots[1].hp == 92 and sim.combat.slots[0].flight > 0, "bot dispara")
