class_name GoalReplay
extends Node
## Replay do gol, como no RL: depois do gol espera um pouco, passa uma cortina, mostra os
## últimos segundos antes do gol (câmera de bola atrás de quem marcou, câmera lenta no chute),
## e passa a cortina de novo para todo mundo voltar às posições do kickoff.
## Grava o que está na tela (funciona igual no offline, no host e no cliente).

const KEEP := 120 * 8            # guarda os últimos 8 s
const DELAY := 1.8               # depois do gol, antes da cortina
const PRE := 4.5                 # segundos mostrados antes do gol
const POST := 2.0                # segundos depois do gol (gravados durante a espera)
const SLOW_FROM := 0.9           # câmera lenta de 0,9 s antes do gol...
const SLOW_TO := 0.25            # ... até 0,25 s depois
const SLOW := 0.45               # velocidade da câmera lenta
const WIPE := 0.32               # duração de cada metade da cortina
## Tempo total que o gol ocupa com o replay (a partida espera isso antes do kickoff)
const TOTAL := DELAY + WIPE * 2.0 + PRE + POST + (SLOW_FROM + SLOW_TO) * (1.0 / SLOW - 1.0) + 0.5

var game: Node                    # a cena do jogo (game.gd)
var playing := false

var _frames: Array = []
var _total := 0                   # quantos quadros já foram gravados (índice absoluto)
var _count := 0
var _wait := -1.0
var _busy := false                # cortina passando
var _skip_wanted := false         # pediram para pular enquanto a cortina de abertura passava
var _kickoff_came := false        # o kickoff chegou antes de o replay começar
var _goal_abs := 0
var _start := 0.0
var _end := 0.0
var _pos := 0.0
var _boom_done := false
var _goal_info := {}
var _saved_phys: Array = []
var _saved_target: Car
var _saved_ball_cam := true
var _scorer := -1
var _touch_abs := 0.0            # quadro do chute de quem marcou
var _cam: Camera3D               # câmera do replay
var _cam_pos := Vector3.ZERO
var _cam_look := Vector3.ZERO
var _cam_fov := 70.0
var _cam_snap := true
var _cam_car_prev := Vector3.ZERO
var _demo_prev: Array = []          # carro estava destruído no quadro anterior do replay

var _layer: CanvasLayer
var _banner: Control
var _dot: Label
var _hint: Label
var _wipe: ColorRect
var _wipe_label: Label
var _blink := 0.0


func _ready() -> void:
	_frames.resize(KEEP)
	_cam = Camera3D.new()
	_cam.top_level = true
	_cam.far = 400.0
	add_child(_cam)
	_build_ui()


# ---------------------------------------------------------------- Gravação
func record() -> void:
	if playing or _busy:
		return
	var cars := []
	for n in game.car_nodes:
		var c: CarPhysics = n.physics
		# Na câmera de morte, a malha mostra o passado e a física continua ao vivo.
		var xf: Transform3D = n.global_transform
		if game.death_replay != null and game.death_replay.playing:
			xf = c.get_transform()
			if Net.mode == Net.Mode.CLIENT and n == game.car_nodes[game.local_index]:
				xf.origin += game._visual_offset
		var flags := (1 if c.is_boosting else 0) | (2 if c.is_supersonic else 0) | (4 if c.is_demoed else 0) \
			| (8 if c.is_on_ground else 0) | (16 if c.has_jumped else 0) | (32 if c.has_double_jumped else 0) \
			| (64 if c.has_flipped else 0)
		cars.append([xf.origin, xf.basis.get_rotation_quaternion(), c.vel, c.w_spin.duplicate(), c.w_steer[0],
			flags, c.last_controls.throttle])
	var b: Node3D = game.ball_node
	_frames[_total % KEEP] = [b.global_transform.origin, b.global_transform.basis.get_rotation_quaternion(), b.visible, cars]
	_total += 1
	_count = mini(_count + 1, KEEP)


func clear() -> void:
	_count = 0


# ---------------------------------------------------------------- Eventos da partida
func on_goal(e: Dictionary) -> void:
	_goal_abs = _total
	_goal_info = e
	_wait = DELAY
	_skip_wanted = false
	_kickoff_came = false


## Placar do telão da arena: durante o replay, o de antes do gol (o gol ainda não aconteceu).
## O placar no topo da tela não usa isto: mostra sempre o da partida.
func shown_score(score: PackedInt32Array) -> Array:
	var s := [score[0], score[1]]
	if playing and _goal_info.has("team") and _pos < float(_goal_abs):
		var team: int = _goal_info["team"]
		s[team] = maxi(s[team] - 1, 0)
	return s


func on_kickoff() -> void:
	_wait = -1.0
	_kickoff_came = true
	if playing:
		_stop_playback()
	clear()


## Pula o replay (os votos são contados em game.gd).
func skip() -> void:
	if _wait > 0.0:
		# este PC ainda não tinha começado o replay
		_wait = -1.0
		_kickoff_soon()
	elif _busy:
		_skip_wanted = true
	elif playing:
		_finish()


## Offline e host: o kickoff vem logo depois do replay.
func _kickoff_soon() -> void:
	if Net.mode != Net.Mode.CLIENT and game.sim.state == MatchSim.State.GOAL:
		game.sim.state_timer = minf(game.sim.state_timer, 0.2)


## Texto embaixo de "REPLAY": como pular e quantos já votaram.
func set_vote_hint(votes: int, need: int, voted: bool) -> void:
	if game.sim.local_multiplayer:
		_hint.text = "A ou botão direito para pular"
	elif need <= 1:
		_hint.text = "Botão direito para pular"
	elif voted:
		_hint.text = "Você votou para pular  ·  %d de %d votos" % [votes, need]
	else:
		_hint.text = "Botão direito para pular  ·  %d de %d votos" % [votes, need]


## Chamado a cada tick de física, antes de desenhar.
func physics_tick(dt: float) -> void:
	if _wait > 0.0:
		_wait -= dt
		if _wait <= 0.0:
			_begin()
		return
	if not playing or _busy:
		return
	var rel := (_pos - _touch_abs) / 120.0
	_pos += SLOW if (rel > -0.4 and rel < 0.75) else 1.0
	if not _boom_done and _pos >= _goal_abs:
		_boom_done = true
		var team: int = _goal_info.get("team", 0)
		var p: Vector3 = _frame_ball_pos(_goal_abs)
		Effects.explosion(game, p, Car.TEAM_COLORS[team], 1.6)
		Sfx.play_at(game, "explosion", p, -2.0)
		game.camera.shake(0.5)
	if _pos >= _end:
		_pos = _end
		_finish()
	_apply_cars(_pos)


## Chamado depois de desenhar: a bola do replay por cima da bola da partida, ou grava o quadro.
func after_sync() -> void:
	if playing:
		var f = _frame(_pos)
		var a: Array = f[0]
		var b: Array = f[1]
		var t: float = f[2]
		var bn: Node3D = game.ball_node
		bn.global_transform = Transform3D(Basis((a[1] as Quaternion).slerp(b[1], t)), (a[0] as Vector3).lerp(b[0], t))
		bn.visible = b[2]
	else:
		record()


# ---------------------------------------------------------------- Reprodução
func _begin() -> void:
	var first := _total - _count
	var start := maxi(_goal_abs - int(PRE * 120.0), first)
	var end := mini(_goal_abs + int(POST * 120.0), _total - 1)
	if end - start < 90 or _goal_abs <= first:
		# pouca coisa gravada (gol logo no começo): sem replay, kickoff logo
		if Net.mode != Net.Mode.CLIENT and game.sim.state == MatchSim.State.GOAL:
			game.sim.state_timer = minf(game.sim.state_timer, 1.2)
		return
	_start = start
	_end = end
	_busy = true
	await _cover()
	if not _kickoff_came:
		_start_playback()
	await _reveal()
	_busy = false
	if _skip_wanted and playing:
		_finish()


func _finish() -> void:
	_busy = true
	await _cover()
	_stop_playback()
	_kickoff_soon()
	await _reveal()
	_busy = false


func _start_playback() -> void:
	playing = true
	_pos = _start
	_boom_done = false
	_demo_prev.clear()
	_saved_phys.clear()
	for n in game.car_nodes:
		_saved_phys.append(n.physics)
		n.physics = CarPhysics.new()
	_apply_cars(_pos)
	# câmera de bola atrás de quem marcou (ou de quem tocou por último)
	_saved_target = game.camera.target
	_saved_ball_cam = game.camera.ball_cam
	var who: int = _goal_info.get("scorer", -1)
	if who < 0:
		who = game.sim.last_touch
	if who >= 0 and who < game.car_nodes.size():
		game.camera.target = game.car_nodes[who]
	game.camera.ball_cam = true
	_scorer = who if who >= 0 and who < game.car_nodes.size() else -1
	_touch_abs = _find_touch()
	_cam_snap = true
	_cam.make_current()
	for n in game.car_nodes:
		n.sync_from_physics()
		n.reset_physics_interpolation()
	after_sync()
	game.ball_node.reset_physics_interpolation()
	game.ball_trail.clear()
	game.camera.snap()
	game._center_timer = 0.0
	_banner.visible = true


func _stop_playback() -> void:
	if not playing:
		return
	playing = false
	for i in game.car_nodes.size():
		if i < _saved_phys.size():
			game.car_nodes[i].physics = _saved_phys[i]
	if _saved_target != null:
		game.camera.target = _saved_target
	game.camera.ball_cam = _saved_ball_cam
	for n in game.car_nodes:
		n.sync_from_physics()
		n.reset_physics_interpolation()
	game.ball_node.reset_physics_interpolation()
	game.ball_trail.clear()
	game.camera.snap()
	game.camera.make_current()
	_banner.visible = false
	clear()


## Último quadro antes do gol em que quem marcou estava encostado na bola (o chute).
func _find_touch() -> float:
	if _scorer < 0:
		return _goal_abs - 60.0
	var k := _goal_abs
	while k >= int(_start):
		var f: Array = _frames[k % KEEP]
		var c: Array = f[3][_scorer]
		if (c[0] as Vector3).distance_to(f[0]) < RL.BALL_RADIUS + 2.2:
			return float(k)
		k -= 1
	return _goal_abs - 60.0


# ---------------------------------------------------------------- Câmera do replay
## Antes do chute: câmera de lado e atrás de quem marcou, enquadrando carro e bola.
## Depois do chute: segue a bola e fecha o zoom até ela entrar no gol.
func _update_cam(delta: float) -> void:
	var f := _frame(_pos)
	var t: float = f[2]
	var ball: Vector3 = (f[0][0] as Vector3).lerp(f[1][0], t)
	var after := _pos > _touch_abs + 6.0
	var want_pos: Vector3
	var want_look: Vector3
	var want_fov := 70.0
	if _scorer >= 0 and not after:
		var a: Array = f[0][3][_scorer]
		var b: Array = f[1][3][_scorer]
		var car := (a[0] as Vector3).lerp(b[0], t)
		var to_ball := Vector3(ball.x - car.x, 0.0, ball.z - car.z)
		var d := to_ball.length()
		var dir := to_ball / d if d > 0.1 else Vector3.FORWARD
		var side := dir.cross(Vector3.UP)
		if side.dot(Vector3(-car.x, 0.0, 0.0)) < 0.0:
			side = -side   # fica do lado de dentro do campo
		if car.distance_to(_cam_car_prev) > 4.0:
			_cam_snap = true   # o carro foi teletransportado (kickoff, respawn): corta a câmera
		_cam_car_prev = car
		# perto da bola enquadra os dois; longe, foca no carro
		var mix := clampf(1.0 - (d - 4.0) / 16.0, 0.12, 0.5)
		want_pos = car - dir * 6.0 + side * 3.5 + Vector3.UP * 2.2
		want_look = car + (ball - car).normalized() * minf(d * mix, 2.5) + Vector3.UP * 0.4
		want_fov = 60.0
	elif _pos >= _goal_abs:
		# depois da explosão: abre bem a câmera mostrando o gol todo
		var since_goal := (_pos - _goal_abs) / 120.0
		var gz := -RL.GOAL_SCORE_Z if int(_goal_info.get("team", 0)) == 0 else RL.GOAL_SCORE_Z
		var out := -signf(gz)
		var pull := clampf(since_goal / 0.6, 0.0, 1.0)
		want_pos = Vector3(ball.x * 0.3, lerpf(4.0, 9.0, pull), gz + out * lerpf(14.0, 30.0, pull))
		want_look = Vector3(0.0, 2.5, gz)
		want_fov = 75.0
	else:
		# segue a bola por trás, cada vez mais perto (zoom)
		var since := (_pos - _touch_abs) / 120.0
		var goal_z := -RL.GOAL_SCORE_Z if int(_goal_info.get("team", 0)) == 0 else RL.GOAL_SCORE_Z
		var dir := Vector3(-ball.x * 0.2, 0.0, goal_z - ball.z).normalized()
		var side := dir.cross(Vector3.UP)
		want_pos = ball - dir * 10.0 + side * 3.0 + Vector3.UP * 3.0
		want_look = ball
		want_fov = lerpf(62.0, 38.0, clampf(since / 1.6, 0.0, 1.0))
	want_pos.x = clampf(want_pos.x, -RL.ARENA_HALF_X + 1.5, RL.ARENA_HALF_X - 1.5)
	want_pos.z = clampf(want_pos.z, -RL.ARENA_HALF_Z + 1.5, RL.ARENA_HALF_Z - 1.5)
	want_pos.y = clampf(want_pos.y, 0.8, RL.ARENA_HEIGHT - 1.5)
	if _cam_snap:
		_cam_snap = false
		_cam_pos = want_pos
		_cam_look = want_look
		_cam_fov = want_fov
	else:
		_cam_pos = _cam_pos.lerp(want_pos, 1.0 - exp(-delta * 4.0))
		_cam_look = _cam_look.lerp(want_look, 1.0 - exp(-delta * 7.0))
		var fov_rate := 5.0 if want_fov > _cam_fov else 2.5   # abrir o zoom é mais rápido
		_cam_fov = lerpf(_cam_fov, want_fov, 1.0 - exp(-delta * fov_rate))
	_cam.fov = _cam_fov
	if _cam_pos.distance_to(_cam_look) > 0.1:
		_cam.look_at_from_position(_cam_pos, _cam_look, Vector3.UP)


func _frame(pos: float) -> Array:
	var i0 := clampi(int(floor(pos)), _total - _count, _total - 1)
	var i1 := mini(i0 + 1, _total - 1)
	return [_frames[i0 % KEEP], _frames[i1 % KEEP], clampf(pos - floor(pos), 0.0, 1.0)]


func _frame_ball_pos(abs_index: int) -> Vector3:
	var f: Array = _frames[clampi(abs_index, _total - _count, _total - 1) % KEEP]
	return f[0]


func _apply_cars(pos: float) -> void:
	var f := _frame(pos)
	var fa: Array = f[0][3]
	var fb: Array = f[1][3]
	var t: float = f[2]
	for i in mini(game.car_nodes.size(), fa.size()):
		var a: Array = fa[i]
		var b: Array = fb[i]
		var d: CarPhysics = game.car_nodes[i].physics
		d.pos = (a[0] as Vector3).lerp(b[0], t)
		d.basis = Basis((a[1] as Quaternion).slerp(b[1], t))
		d.vel = (a[2] as Vector3).lerp(b[2], t)
		d.w_spin = b[3]
		d.w_steer[0] = b[4]
		d.w_steer[1] = b[4]
		var fl: int = b[5]
		d.is_boosting = fl & 1 != 0
		d.is_supersonic = fl & 2 != 0
		d.is_demoed = fl & 4 != 0
		if _demo_prev.size() <= i:
			_demo_prev.append(d.is_demoed)
		elif d.is_demoed and not _demo_prev[i]:
			# carro destruído no replay: mesma explosão do jogo, onde ele estava
			var team: int = game.sim.car_team[i] if i < game.sim.car_team.size() else 0
			Effects.car_explosion(game, (a[0] as Vector3), Car.TEAM_COLORS[team])
			Sfx.play_at(game, "explosion", (a[0] as Vector3), -7.0, 1.25)
		if _demo_prev.size() > i:
			_demo_prev[i] = d.is_demoed
		d.is_on_ground = fl & 8 != 0
		d.has_jumped = fl & 16 != 0
		d.has_double_jumped = fl & 32 != 0
		d.has_flipped = fl & 64 != 0
		d.last_controls.throttle = b[6]


# ---------------------------------------------------------------- Tela
func _process(delta: float) -> void:
	if playing:
		_update_cam(delta)
	if _banner.visible:
		_blink += delta
		_dot.modulate.a = 1.0 if fmod(_blink, 1.0) < 0.6 else 0.15


func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 8
	add_child(_layer)
	_banner = VBoxContainer.new()
	_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_banner.offset_left = -300
	_banner.offset_right = 300
	_banner.offset_top = 70 if Net.rules == Net.Rules.TEAMS else 104   # o placar desse modo é mais alto
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.visible = false
	_layer.add_child(_banner)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	_banner.add_child(row)
	_dot = _label("●", 40, Color(1.0, 0.15, 0.15))
	row.add_child(_dot)
	row.add_child(_label("REPLAY", 46, Color.WHITE))
	_hint = _label("", 24, Color(1, 1, 1, 0.9))
	_banner.add_child(_hint)

	_wipe = ColorRect.new()
	_wipe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wipe.visible = false
	_layer.add_child(_wipe)
	_wipe_label = _label("FARIAS LEAGUE", 96, Color.WHITE)
	_wipe_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_wipe_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_wipe.add_child(_wipe_label)


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", maxi(4, size / 6))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Cortina entrando pela esquerda até cobrir a tela.
func _cover() -> void:
	var vs := get_viewport().get_visible_rect().size
	var team: int = _goal_info.get("team", 0)
	_wipe.color = (Car.TEAM_COLORS[team] as Color).darkened(0.35)
	_wipe.size = vs
	_wipe.position = Vector2(-vs.x, 0)
	_wipe.visible = true
	var tw := create_tween()
	tw.tween_property(_wipe, "position:x", 0.0, WIPE).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await tw.finished
	await get_tree().create_timer(0.08).timeout


## Cortina saindo pela direita.
func _reveal() -> void:
	var vs := get_viewport().get_visible_rect().size
	var tw := create_tween()
	tw.tween_property(_wipe, "position:x", vs.x, WIPE).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	await tw.finished
	_wipe.visible = false
