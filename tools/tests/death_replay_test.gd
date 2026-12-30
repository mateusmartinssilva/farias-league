extends SceneTree
## godot --headless --path . --script res://tools/tests/death_replay_test.gd
## Teste de integração sem janela nem conexão de rede.

var checks := 0
var failures := 0
var game
var sim
var death
var net


func _initialize() -> void:
	_run.call_deferred()


func _check(value: bool, what: String) -> void:
	checks += 1
	if not value:
		failures += 1
		print("FALHA: ", what)


func _setup(rule: int) -> void:
	net.start_bots({"per_team": 1, "rules": rule})
	game = load("res://scenes/game.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	game.bots = null
	sim = game.sim
	death = game.death_replay
	game._handle_events()
	sim.state = MatchSim.State.PLAYING
	for i in 2:
		sim.cars[i].reset(Transform3D(Basis(Vector3.UP, PI * (1 - i)), Vector3(6, .17, -7 + i * 14)), 60)
	game.camera.snap()
	for i in 220:
		game._physics_process(RL.DT)


func _key(down: bool, repeat := false) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_F
	event.pressed = down
	event.echo = repeat
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _fire(bomb: bool) -> void:
	var weapon := CarControls.new()
	weapon.bazooka = bomb
	weapon.gun = not bomb
	sim.combat.slots[0].hp = 8
	for i in 65:
		sim.step([null, weapon])
		game._sync_visuals()
		game._handle_events()
		if death.active:
			break
	_check(death.active and not death.playing, "morte local inicia a espera")
	_check(death._attacker == 1 and death._cause == ("bazooka" if bomb else "gun"), "autor e arma do último dano")
	for i in 46:
		game._physics_process(RL.DT)
	_check(death.playing and not game._hud.visible and root.get_camera_3d() == death._cam, "câmera do atacante")
	_check(game.car_nodes[0].physics == sim.cars[0] and sim.cars[0].pos.y < -40 and game.car_nodes[0].position.y > 0, "replay separado da simulação")


func _run() -> void:
	if DisplayServer.get_name() != "headless":
		printerr("Use --headless")
		quit(2)
		return
	physics_interpolation = false
	net = root.get_node("Net")
	net.local_skin = "bmw_m3_gtr.glb"
	net.local_map = "district13"
	_setup(3)
	_key(true)
	_check(game._read_local().gun, "F dispara com o carro vivo")
	_fire(false)
	_key(true, true)
	_check(death.playing and not game._read_local().gun, "F já segurado e repetição não pulam")
	_key(false)
	game.paused = true
	var elapsed: float = death._elapsed
	_key(true)
	game._physics_process(RL.DT)
	_check(death.playing and is_equal_approx(death._elapsed, elapsed), "pausa offline interrompe o replay e ignora F")
	_key(false)
	game.paused = false
	var remaining: float = sim.cars[0].demo_respawn_timer
	_key(true)
	_key(false)
	_check(not death.active and game._hud.visible and root.get_camera_3d() == game.camera, "novo F volta ao vivo")
	_check(sim.cars[0].is_demoed and sim.cars[0].demo_respawn_timer == remaining, "pular não antecipa a volta")
	for i in 318:
		game._physics_process(RL.DT)
	_check(not sim.cars[0].is_demoed and game.camera.is_processing() and sim.score[1] == 1, "volta em três segundos")
	_key(true)
	_check(game._read_local().gun, "F volta a disparar")
	_key(false)
	game.free()

	_setup(3)
	_fire(true)
	var rocket := false
	var exploded := false
	for i in 320:
		game._physics_process(RL.DT)
		if death.playing:
			rocket = rocket or death.weapons[1].flight > 0
			exploded = exploded or death._detonated
	_check(rocket and exploded, "reprodução da bomba e da explosão")
	_check(not death.active and not sim.cars[0].is_demoed and sim.combat.slots[0].hp == 100, "fim automático com vida restaurada")
	_check(game.car_nodes[0].visible and game.camera.is_processing() and game.camera.current, "câmera ao vivo restaurada")
	_check(sim.score[1] == 1 and sim.deaths[0] == 1 and sim.clock < 296, "relógio e pontuação não retrocedem")
	game.free()

	_setup(2)
	_fire(false)
	var last: Array = game.replay._frames[(game.replay._total - 1) % game.replay._frames.size()]
	_check(last[3][0][0].y < -40.0 and last[3][0][5] & 4 != 0, "replay do gol gravou o carro ao vivo")
	sim.ball.pos.z = -55.
	game._physics_process(RL.DT)
	_check(not death.active and game._hud.visible and sim.state == MatchSim.State.GOAL and game.replay._wait > 0, "gol tem prioridade no Misto")
	_key(true)
	_key(false)
	_check(not game._skip_voted and game.replay._wait > 0, "F não vota no replay do gol")
	game.free()

	_setup(0)
	sim._demolish(1, 0)
	game._handle_events()
	_check(not death.active, "eliminação de adversário não troca a câmera")
	sim._respawn_after_demo(1)
	game._handle_events()
	sim._demolish(0, 1)
	game._handle_events()
	for i in 36:
		game._physics_process(RL.DT)
	_check(death.playing and death._cause == "collision" and death.weapons.is_empty(), "demolição por colisão sem armas")
	sim.start_kickoff()
	game._physics_process(RL.DT)
	_check(not death.active and game.camera.current, "novo kickoff interrompe o replay")
	game.free()

	_setup(3)
	var e := {"type":"demo", "attacker":1, "victim":0, "pos":sim.cars[0].pos}
	game.on_events([e])
	game._handle_events()
	for i in 8:
		game._physics_process(RL.DT)
	_check(death.active and death._cause == "", "evento antes do estado, inclusive com host anterior")
	sim.cars[0].is_demoed = true
	sim.cars[0].demo_respawn_timer = 2.9
	for i in 36:
		game._physics_process(RL.DT)
	_check(death.playing, "evento e estado em momentos diferentes")
	sim.state = MatchSim.State.GAME_OVER
	game._physics_process(RL.DT)
	_check(not death.active and game.camera.current, "fim da partida interrompe a câmera")
	game.free()
	net.leave()
	await create_timer(.55).timeout
	print("death_replay_test: ", checks - failures, "/", checks)
	quit(0 if failures == 0 else 1)
