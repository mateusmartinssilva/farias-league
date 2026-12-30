extends Node3D
## Cena do jogo: desenha a MatchSim (arena, carros, bola, pads), câmera, HUD e efeitos.
##
## Offline (treino, bots e tela dividida): uma simulação por partida.
## Host: roda a simulação oficial com os inputs de todos e manda o estado aos clientes.
## Cliente: manda os inputs, prevê o próprio carro e a bola, e interpola os outros carros.

const ARENA_SCENE := preload("res://assets/models/arena.glb")
const ARENA_SHADER := preload("res://assets/shaders/arena.gdshader")
const GLASS_SHADER := preload("res://assets/shaders/arena_glass.gdshader")
const INTERP_TICKS := 7.0          # atraso de interpolação dos outros carros (~58 ms)
const SNAPSHOT_EVERY := 2          # host manda estado a cada 2 ticks (60 Hz)
const MAX_INPUT_QUEUE := 6

const SplitScreen := preload("res://scripts/split_screen.gd")
var split: SplitScreen
var _resume: Button
var _lost_label: Label
var _settings_panel: SettingsPanel
var _settings_button: Button
var sim := MatchSim.new()
var combat_view: CombatView
var bots: BotBrain = null        # partida offline com bots
var replay: GoalReplay
var death_replay: DeathReplay
var _hud: Control
var _live_fx: Node3D
var scoreboard: Scoreboard
var local_index := 0
var _watch := -1              # carro que a câmera segue quando este jogador está de fora
var car_nodes: Array[Car] = []
var camera: GameCamera
var ball_node: Node3D
var _ball_hitbox: MeshInstance3D
var _pad_groups: Array[MultiMesh] = []
var _pad_active := PackedByteArray()
var paused := false
var _skip_voted := false    # este jogador já votou para pular o replay
var _skip_count := 0        # votos até agora (o host conta e avisa os clientes)
var _force_boost := false   # teste do replay: acelera com boost
var _autodrive := "--drive" in OS.get_cmdline_user_args()   # só para testes automáticos

# Host
var _peer_car := {}           # peer id -> índice do carro
var _input_queue := {}        # índice do carro -> Array[CarControls]
var _last_input := {}         # índice do carro -> CarControls
var _last_seq := {}           # índice do carro -> último seq recebido
var _acked_seq := {}          # índice do carro -> seq do último input usado
var _skip_voters := {}        # peer id -> true: quem votou para pular o replay deste gol

# Cliente
var _pred := CarPhysics.new()
var _display: Array[CarPhysics] = []
var _seq := 0
var _history := []            # [[seq, CarControls], ...]
var _snaps := []              # buffer para interpolação
var _render_tick := -1.0
var _latest_tick := 0
var _visual_offset := Vector3.ZERO
var _got_snapshot := false
var _pending_ack := -1
var _last_snapshot_ms := -1
var _max_snapshot_gap_ms := 0
var _last_frame_us := 0
var _max_frame_ms := 0.0
var _sample_start_ms := 0
var _last_window_frame_ms := 0
var _last_window_gap_ms := 0
var _gpu_peak_ms := 0.0
var _last_gpu_peak_ms := 0.0
# Bola prevista no cliente (como no RL): anda no mesmo "tempo" do próprio carro previsto, para o
# toque acontecer onde a bola aparece na tela. Antes a bola era desenhada ~60-80 ms no passado
# (interpolada) enquanto o carro estava no presente, e a batida parecia sair antes de encostar.
var _psim := MatchSim.new()      # mini simulação: próprio carro previsto, os outros extrapolados e a bola
var _pball: BallPhysics
var _ball_offset := Vector3.ZERO
var _corr_n := 0      # estatística de correções da predição (F3)
var _corr_sum := 0.0
var _corr_max := 0.0

# HUD
var hud_debug: Label
var hud_score_blue: Label
var hud_score_orange: Label
var hud_clock: Label
var hud_objective: Label
var hud_center: Label
var hud_sub: Label
var hud_boost: Label
var hud_boost_bar: ProgressBar
var hud_feed: Label
var hud_names: Array[Label] = []   # modo "Quem toma gol sai": quem joga em cada cor
var hud_bench: Label                # ... quem está de fora
var hud_watch: Label                # ... e o aviso para quem está assistindo
var pause_panel: Control
var _feed_lines: Array[String] = []
var _feed_timer := 0.0
var _center_timer := 0.0
var _debug_visible := false
var ball_trail: BallTrail
var _last_hit_sound := 0
var _last_beep := -1
var _crowd: AudioStreamPlayer
var _music: AudioStreamPlayer
var stadium: Stadium
var _env: Environment
var _sun: DirectionalLight3D
const Turf := preload("res://scripts/turf.gd")
var _turf: Turf
var _arena_mat: ShaderMaterial
var _glass_mat: ShaderMaterial
var _lit_ball_pos := Vector3.INF
var _lit_car_pos := Vector3.INF
var _crowd_level := 0.0
var _goal_excite := 0.0


func _ready() -> void:
	Settings.stop_menu_music()
	Sfx.prepare_match()
	Effects.prepare()
	sim.twisted_metal = Net.has_weapons(Net.rules)
	sim.battle_only = Net.rules == Net.Rules.TWISTED_METAL
	Net.map = Maps.valid(Net.map, sim.battle_only)
	if Net.map == Maps.MARSH and Net.rules != Net.Rules.TEAMS:
		Net.map = Maps.FARIAS
	if Net.map == Maps.PORT:
		sim.use_port()
	sim.marsh = Net.map == Maps.MARSH
	_psim.marsh = sim.marsh
	_build_environment()
	_build_arena()
	_apply_quality()
	Settings.quality_changed.connect(_apply_quality)
	if not sim.battle_only:
		_build_goal_frames()
		_build_ball()
	_build_arena_details()
	_build_pads()
	if sim.marsh:
		add_child(preload("res://scripts/marsh_spray.gd").new())
	if Net.mode == Net.Mode.OFFLINE:
		_setup_offline()
	else:
		_setup_online()
	if sim.local_multiplayer:
		split = SplitScreen.new()
		add_child(split)
		split.setup(sim, car_nodes, ball_node, Net.local_players)
		camera = split.cameras[0]
		split.devices_changed.connect(_devices_changed)
	else:
		camera = GameCamera.new()
		camera.target = car_nodes[local_index]
		camera.ball = ball_node
		add_child(camera)
		if sim.battle_only:
			camera.ball_cam = false
			camera.set_process_unhandled_input(false)
		camera.make_current()
	_build_hud()
	_live_fx = Node3D.new()
	add_child(_live_fx)
	death_replay = DeathReplay.new()
	death_replay.game = self
	add_child(death_replay)
	_build_pause_menu()
	if Maps.is_industrial(Net.map):
		_start_district_audio()
	else:
		_start_crowd()
	if not sim.battle_only:
		replay = GoalReplay.new()
		replay.game = self
		add_child(replay)
	var sb_layer := CanvasLayer.new()
	sb_layer.layer = 6
	add_child(sb_layer)
	scoreboard = Scoreboard.new()
	scoreboard.sim = sim
	scoreboard.local_index = -1 if split else local_index
	scoreboard.on_menu = _quit_to_menu
	if Net.mode != Net.Mode.CLIENT:
		scoreboard.on_again = _play_again
	sb_layer.add_child(scoreboard)
	scoreboard.hide_board()
	sim.goal_pause = maxf(RL.GOAL_PAUSE, GoalReplay.TOTAL)
	_capture_mouse()
	sim.restart_match()
	if Net.mode == Net.Mode.CLIENT:
		_pred.copy_state_from(sim.cars[local_index])
	_sync_visuals()
	Net.host_left.connect(_on_host_left)
	# Entre confirmar a escalação e carregar a arena um controle pode cair.
	if split and get_tree().current_scene == self:
		split.check_devices(Input.get_connected_joypads())
	var args := OS.get_cmdline_user_args()
	if args.size() >= 2 and args[0] == "--stadiumshot":
		_stadium_shots(args[1])
	elif args.size() >= 2 and args[0] == "--endshot":
		_end_shots(args[1])
	elif args.size() >= 2 and args[0] == "--demoshot":
		_demo_shots(args[1])
	elif args.size() >= 2 and args[0] == "--boostshot":
		_boost_shots(args[1])
	elif args.size() >= 2 and args[0] == "--botgame":
		_bot_test_shots(args[1])
	elif args.size() >= 2 and args[0] == "--screenshots":
		_take_test_screenshots(args[1])
	elif args.size() >= 2 and args[0] == "--ballfit":
		_ballfit_shots(args[1])
	elif args.size() >= 4 and args[2] == "--shot":
		_timed_screenshot(args[3], float(args[4]) if args.size() >= 5 else 6.0)


func _setup_offline() -> void:
	var me: Dictionary = Net.players.get(1, {"name": Net.local_name, "skin": Net.local_skin, "boost": Net.local_boost})
	local_index = 0
	if not Net.local_players.is_empty():
		sim.local_multiplayer = true
		for p: Dictionary in Net.local_players:
			_add_car(p.team, p.name, p.skin, p.boost)
		return
	if Net.bot_match.is_empty():
		# Treino: você (azul) e um carro laranja parado para testar bumps e demolições
		_add_car(0, me["name"], me["skin"], me["boost"])
		_add_car(1, "Boneco", SkinLoader.DEFAULT_SKIN)
		return
	# Partida contra bots: você + bots parceiros contra bots adversários
	var per_team: int = Net.bot_match.get("per_team", 1)
	var my_team: int = Net.bot_match.get("team", 0)
	bots = BotBrain.new(sim, Net.bot_match.get("level", BotBrain.Level.MEDIUM))
	var skins := SkinLoader.list_skins()
	var names := BotBrain.NAMES.duplicate()
	names.shuffle()
	_add_car(my_team, me["name"], me["skin"], me["boost"])
	var order := []
	for k in per_team - 1:
		order.append(my_team)
	for k in per_team:
		order.append(1 - my_team)
	for team in order:
		var skin: String = skins[randi() % skins.size()] if skins.size() > 0 else SkinLoader.DEFAULT_SKIN
		var idx := _add_car(team, "Bot " + str(names.pop_back()), skin)
		bots.add_bot(idx)


func _setup_online() -> void:
	Net.game = self
	sim.rng.seed = Net.match_seed
	sim.winner_stays = Net.rules == Net.Rules.WINNER_STAYS
	var ids := Net.players.keys()
	ids.sort_custom(func(a, b): return Net.players[a]["car"] < Net.players[b]["car"])
	local_index = Net.players[Net.my_id()]["car"]
	for id in ids:
		var p: Dictionary = Net.players[id]
		var idx := _add_car(p["team"], p["name"], p["skin"], p.get("boost", Car.Boost.FIRE))
		_peer_car[id] = idx
		_input_queue[idx] = []
		_last_input[idx] = CarControls.new()
		_last_seq[idx] = 0
		_acked_seq[idx] = 0
	if Net.mode == Net.Mode.CLIENT:
		# Os carros dos outros são desenhados a partir de cópias interpoladas
		for i in sim.cars.size():
			var d := CarPhysics.new()
			_display.append(d)
			car_nodes[i].physics = _pred if i == local_index else d
		for i in sim.cars.size():
			_psim.add_car(sim.car_team[i])
		_psim.cars[local_index] = _pred
		_psim.state = MatchSim.State.PLAYING
		_pball = _psim.ball


func _add_car(team: int, player_name: String, skin: String, boost := Car.Boost.FIRE) -> int:
	var idx := sim.add_car(team, player_name, skin)
	var node := Car.new()
	node.physics = sim.cars[idx]
	node.team = team
	node.player_name = player_name
	node.skin_file = skin
	node.boost_style = boost
	node.show_name = idx != local_index and not sim.local_multiplayer
	node.is_local = idx == local_index
	node.name = "Car%d" % idx
	add_child(node)
	car_nodes.append(node)
	return idx


# ---------------------------------------------------------------- Loop
func _physics_process(_delta: float) -> void:
	if split and paused:
		return
	match Net.mode:
		Net.Mode.OFFLINE:
			if not paused:
				var controls := []
				for i in sim.cars.size():
					if split:
						controls.append(GameInput.read_controls(sim.twisted_metal, split.cameras[i].device).quantized())
					elif i == local_index:
						controls.append(_read_local())
					elif bots != null and bots.is_bot(i):
						controls.append(bots.controls(i))
					else:
						controls.append(CarControls.new())
				sim.step(controls, RL.DT)
		Net.Mode.HOST:
			_host_tick()
		Net.Mode.CLIENT:
			_client_tick()
	death_replay.advance(0.0 if paused and Net.mode == Net.Mode.OFFLINE else RL.DT)
	if replay:
		replay.physics_tick(RL.DT)
	_sync_visuals()
	if replay:
		replay.after_sync()
		if death_replay.playing:
			death_replay.show_ball()
	_handle_events()


func _read_local() -> CarControls:
	if paused or (death_replay != null and death_replay.active):
		return CarControls.new()
	if _force_boost:
		var fb := CarControls.new()
		fb.throttle = 1.0
		fb.boost = true
		return fb
	if _autodrive:
		var a := CarControls.new()
		a.throttle = 1.0
		a.steer = 0.35
		a.boost = sim.tick % 240 < 60
		a.jump = sim.tick % 360 < 10
		return a
	return GameInput.read_controls(sim.twisted_metal).quantized()


func _host_tick() -> void:
	var controls := []
	for i in sim.cars.size():
		if i == local_index:
			controls.append(_read_local())
			continue
		var q: Array = _input_queue[i]
		if q.size() > 0:
			var item: Array = q.pop_front()
			_acked_seq[i] = item[0]
			_last_input[i] = item[1]
		controls.append(_last_input[i])
	sim.step(controls, RL.DT)
	if sim.events.size() > 0:
		Net.send_events(sim.events.duplicate(true))
	if sim.tick % SNAPSHOT_EVERY == 0:
		var buf := StreamPeerBuffer.new()
		buf.put_u8(sim.cars.size())
		for i in sim.cars.size():
			buf.put_u32(_acked_seq.get(i, 0))
		sim.write_snapshot(buf)
		Net.send_snapshot(buf.data_array)


func on_remote_inputs(peer_id: int, data: PackedByteArray) -> void:
	if not _peer_car.has(peer_id):
		return
	var idx: int = _peer_car[peer_id]
	var buf := StreamPeerBuffer.new()
	buf.data_array = data
	var latest := buf.get_u32()
	var count := buf.get_u8()
	var q: Array = _input_queue[idx]
	for k in count:
		var seq := latest - (count - 1 - k)
		var c := CarControls.read(buf)
		if seq > _last_seq[idx]:
			_last_seq[idx] = seq
			q.append([seq, c])
	while q.size() > MAX_INPUT_QUEUE:
		var item: Array = q.pop_front()
		_acked_seq[idx] = item[0]
		_last_input[idx] = item[1]


func on_peer_left(peer_id: int) -> void:
	if _peer_car.has(peer_id):
		var idx: int = _peer_car[peer_id]
		_input_queue[idx] = []
		_last_input[idx] = CarControls.new()
		_feed("%s saiu da partida" % sim.car_name[idx])
		sim.player_left(idx)
		if sim.battle_only and Net.combat_problem(Net.rules, true) != "":
			scoreboard.on_again = Callable()
			if scoreboard.final_mode:
				scoreboard.show_final(sim.winner)
	# Quem saiu não conta mais: os votos que já existem podem ter virado maioria
	_skip_voters.erase(peer_id)
	if _skip_voters.size() > 0:
		_count_skip_votes()


func on_command(peer_id: int, cmd: String) -> void:
	if cmd == "skip_replay":
		_add_skip_vote(peer_id)


# ---------------------------------------------------------------- Votação para pular o replay
## Votos necessários: mais da metade dos jogadores de verdade (bots não votam).
func _skip_needed() -> int:
	return Net.players.size() / 2 + 1


func _vote_skip() -> void:
	if _skip_voted:
		return
	_skip_voted = true
	if Net.mode == Net.Mode.CLIENT:
		Net.send_host_command("skip_replay")
	else:
		_add_skip_vote(1)


## Host e offline: guarda o voto. Voto que chega depois do kickoff não vale.
func _add_skip_vote(peer_id: int) -> void:
	if sim.state != MatchSim.State.GOAL or not Net.players.has(peer_id) or _skip_voters.has(peer_id):
		return
	_skip_voters[peer_id] = true
	_count_skip_votes()


func _count_skip_votes() -> void:
	if sim.state != MatchSim.State.GOAL:
		return
	var votes := _skip_voters.size()
	sim.events.append({"type": "skip_votes", "votes": votes, "skip": votes >= _skip_needed()})


func _client_tick() -> void:
	if _pending_ack >= 0:
		_reconcile()
	# 1. lê e manda o input (com os 3 anteriores, para aguentar pacote perdido)
	_seq += 1
	var c := _read_local()
	_history.append([_seq, c])
	if _history.size() > 240:
		_history.pop_front()
	var buf := StreamPeerBuffer.new()
	var n := mini(4, _history.size())
	buf.put_u32(_seq)
	buf.put_u8(n)
	for k in range(_history.size() - n, _history.size()):
		(_history[k][1] as CarControls).write(buf)
	Net.send_inputs(buf.data_array)

	# 2. prevê o próprio carro
	if _got_snapshot and not _pred.is_demoed:
		_pred.step(c if sim.state != MatchSim.State.COUNTDOWN else CarControls.new(), RL.DT)
	_visual_offset *= 0.85
	if _got_snapshot:
		_predict_ball_tick()
	_ball_offset *= 0.85

	# 3. interpola os outros
	if _render_tick >= 0.0:
		_render_tick += 1.0
		var target := _latest_tick - INTERP_TICKS
		var err := target - _render_tick
		if absf(err) > 30.0:
			_render_tick = target
		else:
			_render_tick += err * 0.05
		_interpolate()


func on_snapshot(data: PackedByteArray) -> void:
	# O contador vem logo após os acks. Não sobrescreva a simulação com
	# um pacote antigo, mesmo que ele chegue junto de outros no mesmo quadro.
	if data.is_empty() or data[0] != sim.cars.size():
		return
	var tick_offset := 1 + 4 * data[0]
	if data.size() < tick_offset + 4 or (_got_snapshot and data.decode_u32(tick_offset) <= _latest_tick):
		return
	var now := Time.get_ticks_msec()
	if _last_snapshot_ms >= 0:
		_max_snapshot_gap_ms = maxi(_max_snapshot_gap_ms, now - _last_snapshot_ms)
	_last_snapshot_ms = now
	var buf := StreamPeerBuffer.new()
	buf.data_array = data
	buf.seek(tick_offset)
	sim.read_snapshot(buf)
	_latest_tick = sim.tick
	_got_snapshot = true

	if sim.winner_stays:
		_psim.car_team = sim.car_team.duplicate()

	# Guarda para interpolação
	var entry := {"tick": sim.tick, "cars": []}
	for i in sim.cars.size():
		if i == local_index:
			entry["cars"].append(null)
			continue
		var car := sim.cars[i]
		entry["cars"].append({"pos": car.pos, "rot": car.basis.get_rotation_quaternion(), "boosting": car.is_boosting,
			"ss": car.is_supersonic, "demo": car.is_demoed, "steer": car.w_steer[0], "spin": car.w_spin.duplicate(),
			"ground": car.is_on_ground, "vel": car.vel, "boost": car.boost,
			"thr": car.last_controls.throttle, "hb": car.last_controls.handbrake, "hj": car.has_jumped, "hdj": car.has_double_jumped, "hf": car.has_flipped})
	_snaps.append(entry)
	while _snaps.size() > 40:
		_snaps.pop_front()
	if _render_tick < 0.0:
		_render_tick = sim.tick - INTERP_TICKS

	# Guarde todos os quadros para a interpolação, mas só refaça os inputs
	# pendentes sobre o estado mais recente, antes do próximo tick local.
	_pending_ack = data.decode_u32(1 + 4 * local_index)


func _reconcile() -> void:
	var ack := _pending_ack
	_pending_ack = -1
	var old_pos := _pred.pos + _visual_offset
	var old_ball := _pball.pos + _ball_offset
	var first_snapshot := _corr_n == 0
	_pred.copy_state_from(sim.cars[local_index])
	_pball.pos = sim.ball.pos
	_pball.vel = sim.ball.vel
	_pball.ang_vel = sim.ball.ang_vel
	_pball.basis = sim.ball.basis
	for i in _psim.cars.size():
		if i != local_index:
			# A previsão da bola só usa o corpo e a velocidade dos adversários.
			var src := sim.cars[i]
			var dst := _psim.cars[i]
			dst.pos = src.pos
			dst.basis = src.basis
			dst.vel = src.vel
			dst.ang_vel = src.ang_vel
			dst.is_demoed = src.is_demoed
	while _history.size() > 0 and _history[0][0] <= ack:
		_history.pop_front()
	var frozen := sim.state == MatchSim.State.COUNTDOWN
	for item in _history:
		if not _pred.is_demoed:
			_pred.step(CarControls.new() if frozen else item[1], RL.DT)
		_predict_ball_tick()
	var ball_jump := old_ball - _pball.pos
	_ball_offset = ball_jump if (ball_jump.length() < 3.0 and not first_snapshot) else Vector3.ZERO
	var jump := old_pos - _pred.pos
	_corr_n += 1
	_corr_sum += jump.length()
	_corr_max = maxf(_corr_max, jump.length())
	_visual_offset = jump if jump.length() < 2.5 else Vector3.ZERO


## Um tick da bola prevista: mesma física do host (gravidade, arena e toques). Os outros carros
## seguem em linha reta a partir do último estado do host; se eles fizerem algo diferente, o
## snapshot corrige e a diferença é suavizada em _ball_offset.
func _predict_ball_tick() -> void:
	if not sim.ball_active:
		_pball.pos = sim.ball.pos
		_pball.vel = Vector3.ZERO
		return
	_psim.tick += 1
	_pball.integrate_velocity(RL.DT)
	_pball.collide_world()
	for i in _psim.cars.size():
		var c := _psim.cars[i]
		if c.is_demoed:
			continue
		if i != local_index:
			c.pos += c.vel * RL.DT
		_psim._car_ball(i)
	_pball.clamp_and_integrate_position(RL.DT)
	_psim.events.clear()


func _interpolate() -> void:
	if _snaps.is_empty():
		return
	var end := _snaps.size() - 1
	while end > 0 and _snaps[end - 1]["tick"] >= _render_tick:
		end -= 1
	var b: Dictionary = _snaps[end]
	var a: Dictionary = _snaps[end - 1] if end > 0 and _render_tick <= b["tick"] else b
	var span: float = b["tick"] - a["tick"]
	var t := 0.0 if span <= 0.0 else clampf((_render_tick - a["tick"]) / span, 0.0, 1.0)
	for i in _display.size():
		if i == local_index:
			continue
		var ca: Dictionary = a["cars"][i]
		var cb: Dictionary = b["cars"][i]
		var d := _display[i]
		d.pos = (ca["pos"] as Vector3).lerp(cb["pos"], t)
		d.basis = Basis((ca["rot"] as Quaternion).slerp(cb["rot"], t))
		d.vel = (ca["vel"] as Vector3).lerp(cb["vel"], t)
		d.is_boosting = cb["boosting"]
		d.is_supersonic = cb["ss"]
		d.is_demoed = cb["demo"]
		d.is_on_ground = cb["ground"]
		d.boost = cb["boost"]
		d.w_steer[0] = cb["steer"]
		d.w_steer[1] = cb["steer"]
		d.w_spin = cb["spin"]
		d.has_jumped = cb["hj"]
		d.last_controls.throttle = cb["thr"]
		d.last_controls.handbrake = cb["hb"]
		d.has_double_jumped = cb["hdj"]
		d.has_flipped = cb["hf"]


func on_events(events: Array) -> void:
	sim.events.append_array(events)


# ---------------------------------------------------------------- Modo "Quem toma gol sai"
func _is_watching() -> bool:
	return sim.bench == local_index


## Carro que esta tela acompanha: o meu ou, se estou de fora, um dos dois que estão jogando.
func _view_index() -> int:
	if not _is_watching():
		_watch = -1
		return local_index
	if _watch < 0 or _watch == sim.bench:
		_watch = sim.active_car(0)
	return _watch


func _watch_other() -> void:
	_watch = sim.active_car(1 - sim.car_team[_view_index()])


## Cores e câmera depois de uma troca. Durante o replay fica tudo como estava no gol.
func _update_stays_view() -> void:
	if not sim.winner_stays or replay.playing:
		return
	for i in car_nodes.size():
		car_nodes[i].set_team(sim.car_team[i])
	var node := car_nodes[_view_index()]
	if camera.target != node:
		camera.target = node
		camera.snap()


func _goal_text(e: Dictionary) -> String:
	var text := "%s marcou  ·  %d de %d gols" % [sim.car_name[e["scorer"]], e["goals"], MatchSim.STAYS_GOALS]
	if e.has("out"):
		text += "\nSai %s, entra %s" % [sim.car_name[e["out"]], sim.car_name[e["in"]]]
	return text


func _sync_visuals() -> void:
	_update_stays_view()
	if death_replay.playing:
		death_replay.draw_cars()
	else:
		for i in car_nodes.size():
			car_nodes[i].sync_from_physics()
		if Net.mode == Net.Mode.CLIENT:
			car_nodes[local_index].global_position += _visual_offset
	if ball_node:
		if Net.mode == Net.Mode.CLIENT:
			ball_node.global_transform = Transform3D(_pball.basis, _pball.pos + _ball_offset)
		else:
			ball_node.global_transform = Transform3D(sim.ball.basis, sim.ball.pos)
		ball_node.visible = sim.ball_active
		ball_trail.color = Color(1, 1, 1) if sim.last_touch < 0 else Car.TEAM_COLORS[sim.car_team[sim.last_touch]].lightened(0.35)
	if not split and not death_replay.playing:
		death_replay.record()
	_sync_pads()
	if combat_view != null:
		if death_replay.playing:
			combat_view.sync(false, death_replay.weapons)
		else:
			combat_view.sync(replay != null and replay.playing)


func _handle_events() -> void:
	for e in sim.events:
		if not split:
			death_replay.on_event(e)
		match e["type"]:
			"goal":
				var team: int = e["team"]
				_skip_voters.clear()
				_skip_voted = false
				_skip_count = 0
				replay.on_goal(e)
				Effects.explosion(self, e["pos"], Car.TEAM_COLORS[team], 1.6)
				Sfx.play_at(self, "explosion", e["pos"], -9.0)
				Sfx.play_ui(self, "goal_horn", 3.0)
				_crowd_cheer()
				if split:
					for cam in split.cameras:
						cam.shake(.6)
				else:
					camera.shake(0.6)
				var who := ""
				if e["scorer"] >= 0:
					who = sim.car_name[e["scorer"]]
				var sub := ("%s marcou" % who) if who != "" else ("Gol do time %s" % _team_name(team))
				if int(e.get("assist", -1)) >= 0:
					sub += "  ·  assistência de %s" % sim.car_name[e["assist"]]
				if sim.winner_stays:
					sub = _goal_text(e)
				_show_center("GOL!", sub, RL.GOAL_PAUSE)
				_feed("%s fez gol (%d km/h)  +100" % [who if who != "" else _team_name(team), int(e["speed"] * 3.6)])
				if int(e.get("assist", -1)) >= 0:
					_feed("%s deu assistência  +25" % sim.car_name[e["assist"]])
			"blast":
				Effects.explosion(_live_fx, e["pos"], Color("ff993e"), .48)
				Sfx.play_at(self, "explosion", e["pos"], -10.0, 1.42)
			"demo":
				Effects.car_explosion(_live_fx, e["pos"], Car.TEAM_COLORS[sim.car_team[e["victim"]]])
				Sfx.play_at(self, "explosion", e["pos"], -7.0, 1.25)
				if split:
					split.on_demo(e["victim"], e["attacker"])
					for cam in split.cameras:
						if (e["pos"] as Vector3).distance_to(cam.global_position) < 15.0:
							cam.shake(.35)
				elif (e["pos"] as Vector3).distance_to(camera.global_position) < 15.0:
					camera.shake(0.35)
				if sim.battle_only:
					_feed("%s eliminou %s   +1 %s" % [sim.car_name[e["attacker"]], sim.car_name[e["victim"]], _team_name(sim.car_team[e["attacker"]])])
					_crowd_level = 1.0
				else:
					_feed("%s DEMOLIU %s  +10" % [sim.car_name[e["attacker"]], sim.car_name[e["victim"]]])
			"skip_votes":
				_skip_count = e["votes"]
				if e["skip"]:
					replay.skip()
			"kickoff":
				if replay:
					replay.on_kickoff()
				_update_stays_view()
				if split:
					split.kickoff()
				else:
					camera.snap()
				for n in car_nodes:
					n.reset_physics_interpolation()
				if ball_node:
					ball_node.reset_physics_interpolation()
					ball_trail.clear()
				_visual_offset = Vector3.ZERO
				_ball_offset = Vector3.ZERO
				_last_beep = -1
			"go":
				_show_center("VAI!", "", 0.8)
			"overtime":
				if sim.battle_only:
					_show_center("MORTE SÚBITA", "Quem abrir vantagem vence", 1.4)
				else:
					_show_center("PRORROGAÇÃO", "Gol de ouro", 3.0)
				Sfx.play_ui(self, "whistle", -6.0)
			"game_over":
				var w: int = e["winner"]
				Sfx.play_ui(self, "whistle", -4.0)
				var champion := "do time " + _team_name(w) if not sim.winner_stays else "de " + sim.car_name[sim.active_car(w)]
				_show_center("FIM DE JOGO", "Vitória " + champion, 2.5)
				_show_final_later(w)
			"ball_hit":
				var now := Time.get_ticks_msec()
				if now - _last_hit_sound > 80:
					_last_hit_sound = now
					var s: float = e["strength"]
					Sfx.play_at(self, "ball_hit", e.get("pos", sim.ball.pos), lerpf(-20.0, 0.0, clampf(s / 25.0, 0.0, 1.0)), randf_range(0.95, 1.05))
			"bounce":
				var s2: float = e["strength"]
				Sfx.play_at(self, "bounce", e["pos"], lerpf(-22.0, -2.0, clampf(s2 / 20.0, 0.0, 1.0)), randf_range(0.93, 1.07))
			"bump":
				Sfx.play_at(self, "bump", car_nodes[e["victim"]].global_position, 0.0, randf_range(0.9, 1.1))
			"pad":
				var big: bool = sim.pad_big[e["pad"]]
				var vol := -2.0 if split or e["car"] == _view_index() else -12.0
				Sfx.play_at(self, "pad_big" if big else "pad_small", sim.pad_pos[e["pad"]], vol)
			"save":
				if e.get("epic", false):
					Sfx.play_ui(self, "what_a_save", -2.0, 1.0, 0.85)
					_show_center("QUE DEFESA!", sim.car_name[e["car"]], 1.6)
					_feed("%s fez uma GRANDE DEFESA!  +100" % sim.car_name[e["car"]])
				else:
					_feed("%s defendeu  +50" % sim.car_name[e["car"]])
			"shot":
				_feed("%s chutou a gol  +25" % sim.car_name[e["car"]])
			"respawn":
				if split:
					split.restore_player(e["car"])
				car_nodes[e["car"]].reset_physics_interpolation()
	sim.events.clear()


func _input(event: InputEvent) -> void:
	if split:
		_split_input(event)
		return
	# Um novo toque em F/L3 pula só nesta tela. Segurar a metralhadora não pula.
	if death_replay and death_replay.active and not paused and event.is_action_pressed("gun"):
		death_replay.skip()
		get_viewport().set_input_as_handled()


func _split_input(event: InputEvent) -> void:
	var pad := event is InputEventJoypadButton or event is InputEventJoypadMotion
	var device := event.device if pad else GameInput.KEYBOARD
	var i := split.device_index(device)
	var claim := event.is_action_pressed("jump") if pad else event.is_action_pressed("ball_cam")
	if paused and i < 0 and claim and not is_instance_valid(_settings_panel):
		if split.claim_device(device):
			get_viewport().set_input_as_handled()
			return
	if pad and i < 0:
		get_viewport().set_input_as_handled()
		return
	if is_instance_valid(_settings_panel) or scoreboard.final_mode:
		return
	if event.is_action_pressed("pause"):
		_set_paused(not paused)
		get_viewport().set_input_as_handled()
	elif not paused and i >= 0:
		if replay and replay.playing:
			if event.is_action_pressed("jump"):
				_vote_skip()
		elif not sim.cars[i].is_demoed:
			split.cameras[i].handle_local_input(event)
		if pad:
			get_viewport().set_input_as_handled()


func _devices_changed() -> void:
	var names := PackedStringArray()
	for i: int in split.missing:
		names.append("J%d" % (i + 1))
	_lost_label.visible = not names.is_empty()
	_resume.disabled = _lost_label.visible
	if _lost_label.visible:
		_lost_label.text = "Controle desconectado (%s)\nReconecte ou aperte A em outro controle livre." % ", ".join(names)
		if split.device_index(GameInput.KEYBOARD) < 0:
			_lost_label.text += "\nEspaço para assumir com o teclado."
		if not scoreboard.final_mode:
			_set_paused(true)
	elif paused:
		_resume.grab_focus()


func _capture_mouse() -> void:
	GameInput.capture_on_click = not split or split.device_index(GameInput.KEYBOARD) >= 0
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if GameInput.capture_on_click else Input.MOUSE_MODE_HIDDEN


func _unhandled_input(event: InputEvent) -> void:
	if not split and event.is_action_pressed("pause"):
		_set_paused(not paused)
	elif not split and event.is_action_pressed("reset_car") and Net.mode != Net.Mode.CLIENT:
		if sim.state == MatchSim.State.GAME_OVER:
			_play_again()
		elif Net.mode == Net.Mode.OFFLINE and bots == null:
			sim.start_kickoff()
	elif event.is_action_pressed("toggle_hitbox"):
		for n in car_nodes:
			n.toggle_hitbox()
		if _ball_hitbox:
			_ball_hitbox.visible = not _ball_hitbox.visible
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F3:
		_debug_visible = not _debug_visible
		hud_debug.visible = _debug_visible
		if combat_view:
			combat_view.show_radar = not _debug_visible
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), _debug_visible)
		_gpu_peak_ms = 0.0
		_last_gpu_peak_ms = 0.0


func _set_paused(p: bool) -> void:
	if not p and split and not split.missing.is_empty():
		return
	paused = p
	if _music != null:
		_music.volume_db = -14.0 if p else -6.0
	pause_panel.visible = p
	if p:
		GameInput.capture_on_click = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		if split and not is_instance_valid(_settings_panel):
			if _resume.disabled:
				_settings_button.grab_focus()
			else:
				_resume.grab_focus()
	else:
		_capture_mouse()


func _open_settings() -> void:
	_settings_panel = SettingsPanel.new()
	pause_panel.add_child(_settings_panel)
	if split:
		_settings_panel.closed.connect(func(): _set_paused.call_deferred(true))


func _build_pause_menu() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	pause_panel = Control.new()
	pause_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pause_panel.visible = false
	pause_panel.theme = UI.theme()
	layer.add_child(pause_panel)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pause_panel.add_child(dim)
	var box := UI.center_column(pause_panel, 380)
	box.add_child(UI.label("PAUSA" if Net.mode == Net.Mode.OFFLINE else "MENU", 44))
	if split:
		_lost_label = UI.label("", 19, Color("ffbb67"))
		_lost_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_lost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_lost_label.hide()
		box.add_child(_lost_label)
	_resume = UI.button("Continuar", func(): _set_paused(false))
	box.add_child(_resume)
	_settings_button = UI.button("Configurações", _open_settings)
	box.add_child(_settings_button)
	if Net.mode == Net.Mode.HOST:
		box.add_child(UI.button("Voltar todos ao lobby", func(): Net.back_to_lobby()))
	box.add_child(UI.button("Sair para o menu", _quit_to_menu))


## Fim de jogo: depois do apito, mostra o placar final com as estatísticas.
func _show_final_later(winner: int) -> void:
	await get_tree().create_timer(2.5).timeout
	if sim.state == MatchSim.State.GAME_OVER:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		if split:
			GameInput.capture_on_click = false
			paused = false
			pause_panel.hide()
		scoreboard.show_final(winner)
		if split:
			scoreboard._buttons.get_child(0).grab_focus()


func _play_again() -> void:
	if Net.mode == Net.Mode.CLIENT:
		return
	if sim.battle_only and Net.is_host() and Net.combat_problem(Net.rules, true) != "":
		return
	sim.restart_match()
	_feed_lines.clear()
	_feed_timer = 0.0
	_center_timer = 0.0
	scoreboard.hide_board()
	if split:
		split.kickoff()
		_set_paused(not split.missing.is_empty())


func _update_scoreboard() -> void:
	if scoreboard == null:
		return
	if scoreboard.final_mode:
		if sim.state != MatchSim.State.GAME_OVER:
			scoreboard.hide_board()   # o host começou outra partida
		return
	var back := split.scoreboard_pressed() if split else Input.is_joy_button_pressed(0, JOY_BUTTON_BACK)
	var want := not paused and (Input.is_physical_key_pressed(KEY_TAB) or back)
	if want and not scoreboard.visible:
		scoreboard.show_live()
	elif not want and scoreboard.visible:
		scoreboard.hide_board()


func _quit_to_menu() -> void:
	Net.leave()
	get_tree().change_scene_to_file("res://scenes/menu.tscn")


func _on_host_left() -> void:
	Net.set_meta("menu_message", "O host saiu da partida.")
	get_tree().change_scene_to_file("res://scenes/menu.tscn")


func _exit_tree() -> void:
	if _debug_visible:
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), false)
	Settings.quality_changed.disconnect(_apply_quality)
	Settings.restore_graphics()
	GameInput.capture_on_click = false
	if Net.game == self:
		Net.game = null



func _process(delta: float) -> void:
	camera.rear_allowed = not paused and not death_replay.active and not (replay and replay.playing)
	if split:
		split.update_views(paused, replay != null and replay.playing)
	elif death_replay.active or not camera.is_processing():
		GameInput.consume_mouse_look()
	_measure_performance()
	# Lido direto do Input (como o pulo do carro): assim o placar do TAB aberto não engole o clique
	if not split and replay and replay.playing and not paused and Input.is_action_just_pressed("jump"):
		_vote_skip()
	elif _is_watching() and not replay.playing and not paused and Input.is_action_just_pressed("jump"):
		_watch_other()
	_update_hud(delta)
	_update_crowd(delta)
	_update_wall_lights()
	if _turf and not paused:
		_turf.roll(car_nodes, delta)
	_update_scoreboard()


## O relógio real inclui travadas que o delta de simulação pode ocultar.
## Intervalo entre pacotes inclui a espera pela thread do jogo, não é o ping.
func _measure_performance() -> void:
	var now := Time.get_ticks_usec()
	if _last_frame_us > 0:
		var frame := (now - _last_frame_us) * 0.000001
		_max_frame_ms = maxf(_max_frame_ms, frame * 1000.0)
		if not paused and not (replay and replay.playing) and sim.state == MatchSim.State.PLAYING and get_window().has_focus():
			Settings.sample_match_frame(frame)
	_last_frame_us = now
	if _debug_visible:
		var gpu_ms := RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
		_gpu_peak_ms = maxf(_gpu_peak_ms, gpu_ms)
	var ms := Time.get_ticks_msec()
	if ms - _sample_start_ms >= 2000:
		_last_window_frame_ms = roundi(_max_frame_ms)
		_last_window_gap_ms = _max_snapshot_gap_ms
		_last_gpu_peak_ms = _gpu_peak_ms
		_gpu_peak_ms = 0.0
		_max_frame_ms = 0.0
		_max_snapshot_gap_ms = 0
		_sample_start_ms = ms


# ---------------------------------------------------------------- HUD
func _team_name(t: int) -> String:
	return "Azul" if t == 0 else "Laranja"


func _show_center(text: String, sub: String, seconds: float) -> void:
	hud_center.text = text
	hud_sub.text = sub
	_center_timer = seconds


func _feed(line: String) -> void:
	_feed_lines.append(line)
	if _feed_lines.size() > (1 if split else 4):
		_feed_lines.pop_front()
	hud_feed.text = "\n".join(_feed_lines)
	_feed_timer = 5.0


func _format_clock(t: float) -> String:
	var s := int(ceil(t)) if not sim.overtime else int(floor(t))
	return "%d:%02d" % [s / 60, s % 60]


func _update_hud(delta: float) -> void:
	var view := _view_index()
	var me: CarPhysics = _pred if Net.mode == Net.Mode.CLIENT and view == local_index else sim.cars[view]
	if sim.winner_stays:
		_update_stays_hud()
	if sim.battle_only:
		hud_objective.text = "MORTE SÚBITA" if sim.overtime else "ELIMINAÇÕES"
	hud_score_blue.text = str(sim.score[0])
	hud_score_orange.text = str(sim.score[1])
	hud_clock.text = ("+" if sim.overtime else "") + _format_clock(sim.clock)
	if stadium:
		var msg := "GOL!" if sim.state == MatchSim.State.GOAL and not (replay and replay.playing) else ("FIM" if sim.state == MatchSim.State.GAME_OVER else "")
		# Só o telão volta ao placar de antes do gol durante o replay
		var score: Array = replay.shown_score(sim.score) if replay else [sim.score[0], sim.score[1]]
		stadium.set_board(score[0], score[1], hud_clock.text, msg)
	if replay and replay.playing:
		replay.set_vote_hint(_skip_count, _skip_needed(), _skip_voted)
	if sim.state == MatchSim.State.COUNTDOWN:
		var n := int(ceil(sim.state_timer))
		hud_center.text = str(n)
		if _last_beep < 0:
			# O arquivo tem os 4 bipes (3, 2, 1, VAI) a cada 1 s, começando em 1 s
			_last_beep = n
			Sfx.play_ui(self, "countdown", 8.0, 1.0, clampf(1.0 + (RL.KICKOFF_COUNTDOWN - sim.state_timer) - 0.02, 0.0, 5.0))
		if sim.battle_only:
			hud_sub.text = "TWISTED METAL   ·   Vence a equipe com mais eliminações"
		else:
			hud_sub.text = "PRORROGAÇÃO — gol de ouro" if sim.overtime else ""
		if sim.winner_stays:
			hud_sub.text = "%s  x  %s" % [sim.car_name[sim.active_car(0)], sim.car_name[sim.active_car(1)]]
		_center_timer = delta + 0.05
	_center_timer -= delta
	hud_center.visible = _center_timer > 0.0
	hud_sub.visible = hud_center.visible
	hud_boost.text = str(int(me.boost))
	hud_boost_bar.value = me.boost
	_feed_timer -= delta
	hud_feed.visible = _feed_timer > 0.0
	if _debug_visible:
		var speed := me.vel.length()
		var info := "Velocidade: %d uu/s (%d km/h)%s\nRodas no chão: %d  Pulou: %s  Flip: %s\n%s   FPS: %d   Câmera: %s\nQualidade: %s   Resolução 3D: %d%%\nPior quadro (2 s): %d ms" % [
			int(speed / RL.UU), int(speed * 3.6), "  SUPERSÔNICO" if me.is_supersonic else "",
			me.num_wheels_contact, me.has_jumped, me.has_flipped,
			("Eliminações: %d" % sim.stats[local_index][MatchSim.Stat.DEMOS]) if sim.battle_only else ("Bola: %d uu/s" % int(sim.ball.vel.length() / RL.UU)), Engine.get_frames_per_second(),
			"Ball cam" if camera.ball_cam else "Car cam", Quality.NAMES[Quality.level],
			roundi(get_viewport().scaling_3d_scale * 100.0), _last_window_frame_ms]
		if _last_gpu_peak_ms > 0.0:
			info += "   Pico da GPU: %.1f ms" % _last_gpu_peak_ms
		if Net.mode == Net.Mode.CLIENT and _last_snapshot_ms >= 0:
			info += "\nMaior intervalo entre pacotes (2 s): %d ms" % maxi(_last_window_gap_ms, Time.get_ticks_msec() - _last_snapshot_ms)
		hud_debug.text = info


func _update_stays_hud() -> void:
	for team in 2:
		hud_names[team].text = sim.car_name[sim.active_car(team)]
	hud_bench.text = "De fora:  %s   %d" % [sim.car_name[sim.bench], sim.stats[sim.bench][MatchSim.Stat.GOALS]]
	hud_watch.visible = _is_watching() and sim.state in [MatchSim.State.COUNTDOWN, MatchSim.State.PLAYING]
	if hud_watch.visible:
		hud_watch.text = "ASSISTINDO %s\nVocê entra depois do próximo gol  ·  Botão direito troca de carro" % sim.car_name[_view_index()].to_upper()


func _make_label(size: int, color: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", maxi(4, size / 6))
	return l


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	_hud = root
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	if split and sim.twisted_metal:
		combat_view = split.build_combat(self)
	elif sim.twisted_metal:
		combat_view = CombatView.new()
		root.add_child(combat_view)
		combat_view.setup(self, sim, car_nodes, local_index, camera)

	# Placar
	var board := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.55)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	board.add_theme_stylebox_override("panel", sb)
	board.set_anchors_preset(Control.PRESET_CENTER_TOP)
	board.position = Vector2(-150, 10)
	board.custom_minimum_size = Vector2(300, 0)
	root.add_child(board)
	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 18)
	board.add_child(hb)
	var blue := _make_label(38, Car.TEAM_COLORS[0].lightened(0.3))
	var orange := _make_label(38, Car.TEAM_COLORS[1].lightened(0.2))
	hud_clock = _make_label(34)
	hb.add_child(blue)
	hb.add_child(hud_clock)
	hb.add_child(orange)
	hud_score_blue = blue
	hud_score_orange = orange
	if sim.winner_stays:
		_build_stays_hud(root, board, hb)
	elif sim.battle_only:
		hud_objective = _make_label(17)
		hud_objective.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hud_objective.set_anchors_preset(Control.PRESET_CENTER_TOP)
		hud_objective.position = Vector2(-160, 76)
		hud_objective.custom_minimum_size = Vector2(320, 0)
		root.add_child(hud_objective)

	# Texto central (contagem, GOL!, fim)
	hud_center = _make_label(110)
	hud_center.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud_center.set_anchors_preset(Control.PRESET_CENTER)
	hud_center.position = Vector2(-400, -170)
	hud_center.custom_minimum_size = Vector2(800, 0)
	root.add_child(hud_center)
	hud_sub = _make_label(30)
	hud_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud_sub.set_anchors_preset(Control.PRESET_CENTER)
	hud_sub.position = Vector2(-500, -20)
	hud_sub.custom_minimum_size = Vector2(1000, 0)
	root.add_child(hud_sub)

	# Boost
	var boost_box := VBoxContainer.new()
	boost_box.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	boost_box.position = Vector2(-200, -140)
	boost_box.custom_minimum_size = Vector2(170, 0)
	root.add_child(boost_box)
	hud_boost = _make_label(64, Color(1.0, 0.75, 0.3))
	hud_boost.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	boost_box.add_child(hud_boost)
	hud_boost_bar = ProgressBar.new()
	hud_boost_bar.max_value = 100
	hud_boost_bar.show_percentage = false
	hud_boost_bar.custom_minimum_size = Vector2(170, 14)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(1.0, 0.6, 0.15)
	fill.set_corner_radius_all(6)
	hud_boost_bar.add_theme_stylebox_override("fill", fill)
	boost_box.add_child(hud_boost_bar)

	# Feed de eventos
	hud_feed = _make_label(22)
	hud_feed.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	hud_feed.position = Vector2(-520, 16)
	hud_feed.custom_minimum_size = Vector2(500, 0)
	hud_feed.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hud_feed.visible = false
	root.add_child(hud_feed)

	# Depuração e ajuda
	hud_debug = _make_label(16)
	hud_debug.position = Vector2(14, 10)
	hud_debug.visible = _debug_visible
	root.add_child(hud_debug)
	var help := _make_label(14, Color(1, 1, 1, 0.7))
	help.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	help.position = Vector2(14, -50)
	help.text = ("R: novo kickoff   " if Net.mode == Net.Mode.OFFLINE and bots == null else "") + "F1: hitbox   F3: dados de física   Esc: menu"
	root.add_child(help)
	if split:
		help.hide()
		boost_box.hide()
		board.position.y = 2
		hud_feed.add_theme_font_size_override("font_size", 19)
		hud_feed.clip_text = true
		if not hud_objective:
			hud_objective = _make_label(19)
			hud_objective.text = "MISTO" if sim.twisted_metal else "FUTEBOL"
			root.add_child(hud_objective)
		hud_objective.set_anchors_preset(Control.PRESET_TOP_LEFT)
		hud_objective.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		hud_objective.position = Vector2(20, 19)
		hud_center.add_theme_font_size_override("font_size", 74)
		hud_sub.add_theme_font_size_override("font_size", 23)
		hud_center.position.y = -88
		hud_sub.position.y = 12


## Placar do modo "Quem toma gol sai": o nome de quem joga ao lado dos gols dele, e embaixo quem está de fora.
func _build_stays_hud(root: Control, board: PanelContainer, row: HBoxContainer) -> void:
	board.custom_minimum_size.x = 780
	board.offset_left = -390
	board.offset_right = 390
	board.remove_child(row)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", -4)
	board.add_child(col)
	col.add_child(row)
	for team in 2:
		var l := _make_label(26, Car.TEAM_COLORS[team].lightened(0.45))
		l.custom_minimum_size.x = 260   # largura fixa: o relógio fica sempre no meio
		l.clip_text = true
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if team == 0 else HORIZONTAL_ALIGNMENT_LEFT
		row.add_child(l)
		hud_names.append(l)
	row.move_child(hud_names[0], 0)
	hud_bench = _make_label(18, Color(1, 1, 1, 0.8))
	hud_bench.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(hud_bench)
	hud_watch = _make_label(24)
	hud_watch.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud_watch.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hud_watch.position = Vector2(-450, -110)
	hud_watch.custom_minimum_size = Vector2(900, 0)
	root.add_child(hud_watch)


# ---------------------------------------------------------------- Construção do cenário
func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.015, 0.02, 0.035)
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.18, 0.32, 0.6)
	sky_mat.sky_horizon_color = Color(0.6, 0.7, 0.85)
	sky_mat.ground_horizon_color = Color(0.6, 0.7, 0.85)
	sky_mat.ground_bottom_color = Color(0.1, 0.1, 0.12)
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_intensity = 0.6
	Maps.apply_sky(Net.map, env)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	_env = env
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 30, 0)
	sun.light_energy = 1.2
	if Maps.is_industrial(Net.map):
		sun.light_color = Color("b7cdff")
		sun.light_energy = .85
		sun.rotation_degrees = Vector3(-39, -32, 0)
	else:
		Maps.light_pitch(Net.map, sun)
	add_child(sun)
	_sun = sun


## Aplica a qualidade gráfica ao cenário (ao montar e quando muda no menu de pausa).
func _apply_quality() -> void:
	if split:
		split.apply_quality()
	Quality.apply_environment(_env)
	Quality.apply_sun(_sun, 75.0 if Quality.level == Quality.HIGH else 120.0)
	Quality.apply_arena(_arena_mat, _glass_mat)
	if _turf:
		_turf.apply_quality()
	_lit_ball_pos = Vector3.INF
	_lit_car_pos = Vector3.INF


func _build_arena() -> void:
	var arena: Node3D = PortSurface.create() if sim.port else ARENA_SCENE.instantiate() as Node3D
	arena.name = "Arena"
	add_child(arena)
	var mat := ShaderMaterial.new()
	mat.shader = ARENA_SHADER
	mat.set_shader_parameter("half_x", RL.ARENA_HALF_X)
	mat.set_shader_parameter("half_z", RL.ARENA_HALF_Z)
	mat.set_shader_parameter("height", RL.ARENA_HEIGHT)
	var glass := ShaderMaterial.new()
	glass.shader = GLASS_SHADER
	glass.set_shader_parameter("half_z", PortLayout.HZ if sim.port else RL.ARENA_HALF_Z)
	glass.set_shader_parameter("height", RL.ARENA_HEIGHT)
	if Maps.is_industrial(Net.map):
		glass.set_shader_parameter("glass_bottom", 1.45)
	elif sim.marsh:
		glass.set_shader_parameter("glass_bottom", 1.05)
	_arena_mat = mat
	_glass_mat = glass
	Maps.apply_arena(Net.map, mat)
	if not Maps.is_industrial(Net.map):
		_turf = Turf.new()
		_turf.setup(mat, Net.map == Maps.CHAMPIONS, true, sim.marsh)
		add_child(_turf)
	stadium = Maps.create_stadium(Net.map)
	add_child(stadium)
	if sim.port:
		(arena as MeshInstance3D).material_override = mat
		return
	for mi in arena.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).material_override = mat
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_goal_frames() -> void:
	for side in [1.0, -1.0]:
		var color: Color = Car.TEAM_COLORS[0] if side > 0 else Car.TEAM_COLORS[1]
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = 1.5
		var z: float = side * (RL.ARENA_HALF_Z + 0.05)
		var t := 0.18
		var layer := GameCamera.BLUE_GOAL if side > 0.0 else GameCamera.ORANGE_GOAL
		for x in [-RL.GOAL_HALF_WIDTH - t * 0.5, RL.GOAL_HALF_WIDTH + t * 0.5]:
			_add_box(Vector3(t, RL.GOAL_HEIGHT, t), Vector3(x, RL.GOAL_HEIGHT * 0.5, z), m).layers = layer
		_add_box(Vector3(RL.GOAL_HALF_WIDTH * 2.0 + t * 2.0, t, t), Vector3(0, RL.GOAL_HEIGHT + t * 0.5, z), m).layers = layer


## Placas, letreiros e luminárias: dão referência de tamanho à arena.
func _build_arena_details() -> void:
	if sim.marsh or Maps.is_industrial(Net.map):
		return
	var hx := RL.ARENA_HALF_X
	var hz := RL.ARENA_HALF_Z
	# Letreiro no meio de cada parede lateral
	for side in [1.0, -1.0]:
		_add_sign("FARIAS LEAGUE", Vector3(side * (hx - 0.06), 8.5, 0.0), -90.0 * side, 0.007, Color(1, 1, 1))
	# Mantenha o nome na travessa, sem cobrir o placar eletrônico.
	_add_sign("AZUL", Vector3(0, 7.22, hz - 0.06), 180.0, .005, Car.TEAM_COLORS[0].lightened(.55))
	_add_sign("LARANJA", Vector3(0, 7.22, -hz + 0.06), 0.0, .005, Car.TEAM_COLORS[1].lightened(.48))
	# Placas de propaganda baixas nas paredes laterais (em cima da curva do chão)
	var board_mat := StandardMaterial3D.new()
	board_mat.albedo_color = Color(0.05, 0.06, 0.1)
	board_mat.emission_enabled = true
	board_mat.emission = Color(0.9, 0.9, 1.0)
	board_mat.emission_energy_multiplier = 0.06
	board_mat.roughness = 0.9
	# Como o vidro, a placa só aparece para quem olha de dentro da arena.
	var board := QuadMesh.new()
	board.size = Vector2(8.0, 1.1)
	board.material = board_mat
	for side in [1.0, -1.0]:
		for k in range(-3, 4):
			var z := k * 9.5
			var plate := MeshInstance3D.new()
			plate.mesh = board
			plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			plate.position = Vector3(side * (hx - 0.065), RL.ARENA_FILLET + 1.0, z)
			plate.rotation_degrees.y = -90.0 * side
			add_child(plate)
			_add_sign("FL", Vector3(side * (hx - 0.1), RL.ARENA_FILLET + 1.0, z), -90.0 * side, 0.006, Car.TEAM_COLORS[0 if z > 0 else 1].lightened(0.5))


func _add_sign(text: String, p: Vector3, yaw_deg: float, px: float, color: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = 256
	l.outline_size = 0
	l.pixel_size = px
	l.modulate = color
	l.shaded = false
	l.double_sided = false
	l.position = p
	l.rotation_degrees.y = yaw_deg
	add_child(l)


## Torcida: um fundo baixo em loop e uma explosão de comemoração no gol.
func _start_district_audio() -> void:
	for song in [false, true]:
		var player := AudioStreamPlayer.new()
		var path := "res://assets/maps/district/" + ("contramao.ogg" if song else "incendio.ogg")
		var stream := load(path) as AudioStreamOggVorbis
		if stream == null:
			player.free()
			continue
		stream.loop = true
		player.name = "Contramao" if song else "Incendio"
		player.stream = stream
		player.bus = "Music" if song else "Effects"
		player.volume_db = -6.0 if song else -11.0
		add_child(player)
		player.play()
		if song:
			_music = player


func _start_crowd() -> void:
	_crowd = AudioStreamPlayer.new()
	_crowd.stream = Sfx.get_stream("crowd")
	_crowd.bus = "Effects"
	_crowd.volume_db = -19.0
	add_child(_crowd)
	_crowd.play(randf_range(0.0, 10.0))


func _crowd_cheer() -> void:
	if Maps.is_industrial(Net.map):
		return
	if stadium:
		var tw0 := create_tween()
		tw0.tween_property(self, "_goal_excite", 1.0, 0.3)
		tw0.tween_interval(3.5)
		tw0.tween_property(self, "_goal_excite", 0.0, 2.5)
	var p := Sfx.play_ui(self, "crowd", -3.0, 1.0, 2.2)
	if p != null:
		var tw := create_tween()
		tw.tween_interval(3.5)
		tw.tween_property(p, "volume_db", -40.0, 2.0)
		tw.tween_callback(p.queue_free)


func _add_box(size: Vector3, p: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = p
	add_child(mi)
	return mi


## As bases nunca se movem. Agrupe as luzes por tamanho e estado, mantendo
## os tempos e as posições de cada turbo na simulação.
func _pad_batch(mesh: Mesh, mat: StandardMaterial3D, count: int) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = count
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(node)
	return batch


func _build_pads() -> void:
	var base := CylinderMesh.new()
	base.top_radius = 1.0
	base.bottom_radius = 1.0
	base.height = 0.04
	base.radial_segments = 24
	base.rings = 0
	var base_mat := StandardMaterial3D.new()
	base_mat.albedo_color = Color(0.15, 0.13, 0.1)
	var bases := _pad_batch(base, base_mat, sim.pad_pos.size())
	for k in sim.pad_pos.size():
		var r := 0.9 if sim.pad_big[k] else 0.55
		bases.set_instance_transform(k, Transform3D(Basis.from_scale(Vector3(r, 1, r)), sim.pad_pos[k] + Vector3.UP * 0.02))

	var small := CylinderMesh.new()
	small.top_radius = 0.35
	small.bottom_radius = 0.35
	small.height = 0.06
	small.radial_segments = 20
	small.rings = 0
	var large := SphereMesh.new()
	large.radius = 0.45
	large.height = 0.9
	large.radial_segments = 20
	large.rings = 10
	var off := StandardMaterial3D.new()
	off.albedo_color = Color(0.25, 0.22, 0.18)
	off.roughness = 0.8
	for big in [false, true]:
		var mesh: Mesh = large if big else small
		var count := sim.pad_big.count(big)
		var on := StandardMaterial3D.new()
		on.albedo_color = Color(1.0, 0.75, 0.2)
		on.emission_enabled = true
		on.emission = Color(1.0, 0.6, 0.1)
		on.emission_energy_multiplier = 2.5 if big else 1.5
		_pad_groups.append(_pad_batch(mesh, off, count))
		_pad_groups.append(_pad_batch(mesh, on, count))
	_pad_active.resize(sim.pad_pos.size())
	_pad_active.fill(255)
	_sync_pads()


func _sync_pads() -> void:
	var changed := false
	for k in _pad_active.size():
		var active := int(sim.pad_timer[k] <= 0.0)
		if _pad_active[k] != active:
			_pad_active[k] = active
			changed = true
	if not changed:
		return
	var counts := [0, 0, 0, 0]
	for k in _pad_active.size():
		var big := sim.pad_big[k]
		var group := (2 if big else 0) + _pad_active[k]
		var p := sim.pad_pos[k] + Vector3.UP * (0.75 if big else 0.06)
		_pad_groups[group].set_instance_transform(counts[group], Transform3D(Basis.IDENTITY, p))
		counts[group] += 1
	for group in _pad_groups.size():
		_pad_groups[group].visible_instance_count = counts[group]


func _build_ball() -> void:
	ball_node = Node3D.new()
	ball_node.name = "Ball"
	ball_node.add_child(BallLooks.create(Net.local_ball))
	# F1: esfera de colisão da bola (amarela, como a hitbox dos carros)
	_ball_hitbox = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = RL.BALL_RADIUS
	sm.height = RL.BALL_RADIUS * 2.0
	_ball_hitbox.mesh = sm
	var hm := StandardMaterial3D.new()
	hm.albedo_color = Color(1, 1, 0, 0.25)
	hm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hm.no_depth_test = true
	_ball_hitbox.material_override = hm
	_ball_hitbox.visible = false
	ball_node.add_child(_ball_hitbox)
	add_child(ball_node)
	ball_trail = BallTrail.new()
	ball_trail.ball = ball_node
	add_child(ball_trail)
	var marker := BallMarker.new()
	marker.ball = ball_node
	add_child(marker)


# ---------------------------------------------------------------- Testes automáticos
## Fotos do estádio de vários pontos (para conferir o visual).
func _stadium_shots(dir: String) -> void:
	await get_tree().create_timer(2.0).timeout
	var cam := Camera3D.new()
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cam.fov = 75
	cam.far = 400
	add_child(cam)
	cam.make_current()
	var views := [["stadium_center", Vector3(0, 6, 30), Vector3(0, 6, -40)],
		["stadium_corner", Vector3(30, 4, 40), Vector3(-10, 8, -20)],
		["stadium_goal", Vector3(0, 3, -35), Vector3(0, 10, 60)],
		["stadium_high", Vector3(0, 18, 45), Vector3(0, 2, -20)],
		["wall_ball", Vector3(28, 5, 6), Vector3(41, 9, -6)],
		["roof_ball", Vector3(10, 8, 16), Vector3(0, 20, 0)],
		["wall_car", Vector3(33, 9, 7), Vector3(41, 11, -6)]]
	for v in views:
		# Nas últimas a bola e o carro ficam perto da parede e do teto, para conferir os anéis de luz
		if v[0] == "wall_ball":
			sim.ball.reset(Vector3(38.5, 9, -6))
		elif v[0] == "roof_ball":
			sim.ball.reset(Vector3(0, 17.5, 0))
		elif v[0] == "wall_car":
			# carro andando na parede, para cima e para a frente
			var fwd := Vector3(0, 0.5, -1).normalized()
			var up := Vector3.LEFT
			var car: CarPhysics = sim.cars[local_index]
			car.reset(Transform3D(Basis(up.cross(-fwd), up, -fwd), Vector3(RL.ARENA_HALF_X - 0.4, 8, -2)))
			car.vel = fwd * 14.0
		cam.look_at_from_position(v[1], v[2], Vector3.UP)
		await get_tree().create_timer(0.3 if v[0].begins_with("wall") or v[0].begins_with("roof") else 0.5).timeout
		get_viewport().get_texture().get_image().save_png(dir.path_join(v[0] + ".png"))
		print(Net.map, " ", v[0], " triângulos=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
			" chamadas=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	print("FPS ", Engine.get_frames_per_second())
	get_tree().quit()


## Partida curta só de bots até o fim, fotografa o placar (TAB) e a tela final.
func _end_shots(dir: String) -> void:
	bots.add_bot(local_index)
	await get_tree().create_timer(4.0).timeout
	Engine.time_scale = 4.0
	sim.clock = 60.0
	await get_tree().create_timer(30.0 * 4.0).timeout   # ~30 s de jogo (tempo do jogo x4)
	Engine.time_scale = 1.0
	scoreboard.show_live()
	await get_tree().create_timer(0.4).timeout
	get_viewport().get_texture().get_image().save_png(dir.path_join("score_tab.png"))
	scoreboard.hide_board()
	sim.clock = 0.5
	Engine.time_scale = 4.0
	var t0 := Time.get_ticks_msec()
	while not scoreboard.final_mode and Time.get_ticks_msec() - t0 < 60000:
		await get_tree().process_frame
	Engine.time_scale = 1.0
	await get_tree().create_timer(0.6).timeout
	get_viewport().get_texture().get_image().save_png(dir.path_join("score_final.png"))
	print("FINAL points=", sim.points, " stats=", sim.stats)
	get_tree().quit()


## Demolição de verdade: eu acelero supersônico no Boneco parado na frente e fotografa a explosão.
func _demo_shots(dir: String) -> void:
	await get_tree().create_timer(3.4).timeout
	var me := sim.cars[local_index]
	me.reset(Transform3D(Basis.IDENTITY, Vector3(0, RL.CAR_SPAWN_REST_Z, 20.0)), 100.0)
	me.vel = Vector3(0, 0, -23.0)
	sim.cars[1].reset(Transform3D(Basis.IDENTITY, Vector3(0, RL.CAR_SPAWN_REST_Z, 12.0)), 0.0)
	_force_boost = true
	camera.ball_cam = false
	var t0 := Time.get_ticks_msec()
	while not sim.cars[1].is_demoed and Time.get_ticks_msec() - t0 < 3000:
		await get_tree().physics_frame
	print("demo=", sim.cars[1].is_demoed)
	_force_boost = false
	for k in [[0.08, "demo_a"], [0.3, "demo_b"], [0.8, "demo_c"]]:
		await get_tree().create_timer(k[0]).timeout
		get_viewport().get_texture().get_image().save_png(dir.path_join(k[1] + ".png"))
	get_tree().quit()


## Fotos de perto do boost (atrás, de lado e supersônico) para conferir o visual.
func _boost_shots(dir: String) -> void:
	await get_tree().create_timer(3.6).timeout
	_force_boost = true
	var cam := Camera3D.new()
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(cam)
	for k in [[0.35, "boost_behind", false], [0.5, "boost_side", true], [1.6, "boost_super_side", true]]:
		await get_tree().create_timer(k[0]).timeout
		var car: Node3D = car_nodes[local_index]
		if k[2]:
			var p := car.global_position + car.global_basis.x * 3.2 + car.global_basis.z * 1.2 + Vector3.UP * 0.9
			cam.look_at_from_position(p, car.global_position + car.global_basis.z * 1.3, Vector3.UP)
			cam.make_current()
		await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(dir.path_join(k[1] + ".png"))
		print("SHOT ", k[1], " speed=", sim.cars[local_index].vel.length())
	get_tree().quit()

func _bot_test_shots(dir: String) -> void:
	var shot := func(name: String) -> void:
		get_viewport().get_texture().get_image().save_png(dir.path_join(name + ".png"))
		print("SHOT ", name, " t=", sim.tick / 120.0, " state=", sim.state, " score=", sim.score, " replay=", replay != null and replay.playing, " me=", sim.cars[local_index].pos, " v=", sim.cars[local_index].vel)
	await get_tree().create_timer(4.1).timeout
	shot.call("bot_kickoff")
	await get_tree().create_timer(1.2).timeout
	shot.call("bot_play1")
	await get_tree().create_timer(5.0).timeout
	shot.call("bot_play2")
	if sim.battle_only:
		get_tree().quit()
		return
	# Força um gol do azul para ver o replay
	# meu carro vindo rápido e a bola parada na frente dele, rumo ao gol
	bots = null   # os outros ficam parados, longe da jogada
	for i in sim.cars.size():
		if i != local_index:
			sim.cars[i].reset(Transform3D(Basis.IDENTITY, Vector3(-30.0 + i * 6.0, RL.CAR_SPAWN_REST_Z, 30.0)), 0.0)
	var me := sim.cars[local_index]
	me.reset(Transform3D(Basis.IDENTITY, Vector3(-3.0, RL.CAR_SPAWN_REST_Z, -20.0)), 100.0)
	me.vel = Vector3(0.0, 0.0, -18.0)
	sim.ball.reset(Vector3(-3.0, RL.BALL_RADIUS, -30.0))
	_autodrive = false
	_force_boost = true
	var t0 := Time.get_ticks_msec()
	while sim.state != MatchSim.State.GOAL and Time.get_ticks_msec() - t0 < 4000:
		await get_tree().process_frame
	for k in [[0.4, "goal_boom"], [3.0, "replay_a"], [5.0, "replay_b"], [6.2, "replay_c"], [6.9, "replay_d"], [7.6, "replay_e"], [8.3, "replay_f"], [9.0, "replay_g"], [9.7, "replay_h"], [10.4, "replay_i"], [11.0, "replay_j"], [11.6, "replay_k"]]:
		var wait_s: float = k[0] - (Time.get_ticks_msec() - t0) / 1000.0
		await get_tree().create_timer(maxf(wait_s, 0.05)).timeout
		shot.call(k[1])
	while sim.state != MatchSim.State.COUNTDOWN and Time.get_ticks_msec() - t0 < 16000:
		await get_tree().process_frame
	await get_tree().create_timer(0.8).timeout
	shot.call("after_replay_kickoff")
	get_tree().quit()

func _timed_screenshot(path: String, secs: float) -> void:
	await get_tree().create_timer(secs).timeout
	_debug_visible = true
	hud_debug.visible = true
	await get_tree().create_timer(0.3).timeout
	get_viewport().get_texture().get_image().save_png(path)
	print("SHOT ", path, " mapa=", Net.map, " car=", car_nodes[local_index].global_position, " ball=", ball_node.global_position if ball_node else Vector3.ZERO, " tick=", sim.tick, " score=", sim.score, " corr_avg=", _corr_sum / maxf(1, _corr_n), " corr_max=", _corr_max, " snaps=", _corr_n)
	await get_tree().create_timer(0.5).timeout
	get_tree().quit()


func _take_test_screenshots(dir: String) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_debug_visible = true
	hud_debug.visible = true
	await get_tree().create_timer(1.5).timeout
	get_viewport().get_texture().get_image().save_png(dir.path_join("shot_kickoff.png"))
	await get_tree().create_timer(2.5).timeout
	# Bola no ar perto do carro, câmera de bola
	sim.ball.reset(Vector3(0, 4.0, 20.0))
	sim.ball.vel = Vector3(0, 3, 6)
	await get_tree().create_timer(1.0).timeout
	get_viewport().get_texture().get_image().save_png(dir.path_join("shot_ball.png"))
	sim.ball.reset(Vector3(3.0, 5.0, 37.0))
	sim.ball.vel = Vector3(0, 6.5, 0)
	camera.ball_cam = false
	await get_tree().create_timer(0.5).timeout
	get_viewport().get_texture().get_image().save_png(dir.path_join("shot_marker.png"))
	camera.ball_cam = true
	# Gol
	sim.ball.reset(Vector3(0, 1.0, -48.0))
	sim.ball.vel = Vector3(0, 0, -20)
	await get_tree().create_timer(0.6).timeout
	get_viewport().get_texture().get_image().save_png(dir.path_join("shot_goal.png"))
	get_tree().quit()

## Bola parada na frente do carro com a esfera de colisão (F1) ligada, para conferir o encaixe.
func _ballfit_shots(dir: String) -> void:
	await get_tree().create_timer(1.0).timeout
	_ball_hitbox.visible = true
	var car := sim.cars[local_index]
	sim.ball.reset(car.pos + car.forward() * 3.2 + Vector3(0, RL.BALL_REST_Z - car.pos.y, 0))
	sim.ball.ang_vel = Vector3(0, 0, 0)
	await get_tree().create_timer(1.5).timeout
	get_viewport().get_texture().get_image().save_png(dir.path_join("ballfit_hitbox.png"))
	_ball_hitbox.visible = false
	sim.ball.ang_vel = Vector3(4, 1, 2)
	await get_tree().create_timer(1.0).timeout
	get_viewport().get_texture().get_image().save_png(dir.path_join("ballfit_visual.png"))
	get_tree().quit()


## Anéis de luz no vidro e no teto perto da bola e do meu carro (é o que mostra onde a parede está).
func _update_wall_lights() -> void:
	var bp := ball_node.global_position if ball_node else Vector3(0, -100, 0)
	var cp := car_nodes[_view_index()].global_position
	if split and split.visible and not paused:
		var focuses := split.current_focuses()
		_arena_mat.set_shader_parameter("local_focus", focuses)
		_glass_mat.set_shader_parameter("local_focus", focuses)
		if sim.port:
			(stadium as PortStadium).set_local_focus(focuses)
	if sim.port:
		var focus: Vector3 = death_replay._focus if death_replay.playing else cp
		(stadium as PortStadium).set_focus(focus if focus.y >= -.1 else Vector3.INF)
	if bp != _lit_ball_pos:
		_lit_ball_pos = bp
		_arena_mat.set_shader_parameter("near_a", bp)
		if _arena_mat.next_pass != null:
			_glass_mat.set_shader_parameter("near_a", bp)
	if cp != _lit_car_pos:
		_lit_car_pos = cp
		_arena_mat.set_shader_parameter("near_b", cp)
		if _arena_mat.next_pass != null:
			_glass_mat.set_shader_parameter("near_b", cp)


## Torcida reage ao jogo: fica mais alta e mais agitada com a bola perto de um gol.
func _update_crowd(delta: float) -> void:
	if _crowd == null or sim == null:
		return
	var b := sim.ball.pos
	var near := clampf(1.0 - (RL.ARENA_HALF_Z - absf(b.z)) / 25.0, 0.0, 1.0)
	var fast := clampf(sim.ball.vel.length() / 30.0, 0.0, 1.0)
	var target := 0.0 if sim.battle_only else near * (0.5 + 0.5 * fast)
	_crowd_level = move_toward(_crowd_level, target, delta * (1.5 if target > _crowd_level else 0.5))
	_crowd.volume_db = lerpf(-19.0, -10.0, _crowd_level)
	if stadium:
		stadium.excite = maxf(_goal_excite, _crowd_level * 0.35)
