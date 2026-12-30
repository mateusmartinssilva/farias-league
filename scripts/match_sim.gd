class_name MatchSim
extends RefCounted
## Simulação completa de uma partida (sem nada visual): carros, bola, pads, placar, relógio.
## Roda a 120 Hz. No multiplayer só o host roda esta simulação oficial.

enum State { COUNTDOWN, PLAYING, GOAL, GAME_OVER }

var cars: Array[CarPhysics] = []
var car_team := PackedInt32Array()
var car_name := PackedStringArray()
var car_extra_impulse_tick := PackedInt64Array()
var car_bump_other := PackedInt32Array()

var ball := BallPhysics.new()
var ball_active := true
var twisted_metal := false  # armas habilitadas no Misto e no Twisted Metal
var port := false
var marsh := false
var battle_only := false  # sem bola, com placar de eliminações
var deaths := PackedInt32Array()
var combat: CombatSim

var pad_pos := PackedVector3Array()
var pad_big: Array[bool] = []
var pad_timer := PackedFloat64Array()

var score := PackedInt32Array([0, 0])
var clock := RL.MATCH_LENGTH
var overtime := false
var waiting_ball_ground := false
var state := State.COUNTDOWN
var state_timer := RL.KICKOFF_COUNTDOWN
var winner := -1
var tick := 0
var last_touch := -1
var events: Array = []   # {"type": ...} gerados neste tick; quem desenha consome e limpa
var rng := RandomNumberGenerator.new()
var training_mode := false  # sem relógio (usado no modo treino)
var local_multiplayer := false  # humanos compartilhando o mesmo PC
var goal_pause := RL.GOAL_PAUSE   # pausa depois do gol (o jogo aumenta para caber o replay)

# Modo "Quem toma gol sai" (3 jogadores): 1x1 com um de fora. O gol é do jogador, não do time:
# `score` mostra os gols de quem está em campo em cada cor. Ganha quem chegar a STAYS_GOALS.
const STAYS_GOALS := 5
var winner_stays := false
var bench := -1                   # carro que está de fora (-1 = ninguém)
var _next_out := -1               # quem sai no próximo kickoff
var _gone := {}                   # carro -> true: o jogador saiu da partida

# Estatísticas e pontos de cada jogador (como no placar do RL)
enum Stat { GOALS, ASSISTS, SAVES, EPIC_SAVES, SHOTS, DEMOS }
const STAT_COUNT := 6
const POINTS := {"goal": 100, "assist": 25, "save": 50, "epic_save": 100, "shot": 25, "demo": 10}
const ASSIST_WINDOW := 5.0        # s: toque do companheiro antes do gol que vale assistência
const EPIC_SAVE_TIME := 0.45      # s: bola chegaria no gol em menos que isso = grande defesa
var stats: Array = []             # por carro: PackedInt32Array(STAT_COUNT)
var points := PackedInt32Array()
var _team_touches := [[], []]     # por time: [[carro, tick], ...] desde o último toque do adversário
var _last_shot_car := -1

func _init() -> void:
	rng.seed = 12345
	for p in RL.PADS_BIG:
		pad_pos.append(RL.rl_to_godot_xy(p))
		pad_big.append(true)
		pad_timer.append(0.0)
	for p in RL.PADS_SMALL:
		pad_pos.append(RL.rl_to_godot_xy(p))
		pad_big.append(false)
		pad_timer.append(0.0)


## A configuração faz parte da seleção da sala e não de cada snapshot.
## Host, cliente e bots montam os mesmos pads na mesma ordem.
func use_port() -> void:
	assert(cars.is_empty())
	port = true
	twisted_metal = true
	battle_only = true
	pad_pos.clear()
	pad_big.clear()
	pad_timer.clear()
	for big in [true, false]:
		for spot: Vector2 in (PortLayout.BIG if big else PortLayout.SMALL):
			for sign_side in [1.0, -1.0]:
				pad_pos.append(Vector3(spot.x, 0, spot.y) * sign_side)
				pad_big.append(big)
				pad_timer.append(0.0)


func add_car(team: int, player_name: String = "", skin: String = "") -> int:
	if twisted_metal:
		if combat == null:
			combat = CombatSim.new()
		combat.add_car(skin)
	var c := CarPhysics.new()
	c.port = port
	c.marsh = marsh
	cars.append(c)
	car_team.append(team)
	car_name.append(player_name)
	car_extra_impulse_tick.append(-10)
	car_bump_other.append(-1)
	var s := PackedInt32Array()
	s.resize(STAT_COUNT)
	stats.append(s)
	points.append(0)
	deaths.append(0)
	return cars.size() - 1


func restart_match() -> void:
	score = PackedInt32Array([0, 0])
	clock = RL.MATCH_LENGTH
	overtime = false
	waiting_ball_ground = false
	winner = -1
	for i in stats.size():
		stats[i].fill(0)
		points[i] = 0
		deaths[i] = 0
	for i in pad_timer.size():
		pad_timer[i] = 0.0
	if winner_stays:
		clock = 0.0   # sem tempo limite: o relógio conta para cima
		_draw_first_pair()
	start_kickoff()


# ---------------------------------------------------------------- Modo "Quem toma gol sai"
## Sorteia os dois que começam (e a cor de cada um). O terceiro fica de fora.
func _draw_first_pair() -> void:
	var order := range(cars.size())
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = order[i]
		order[i] = order[j]
		order[j] = tmp
	# Quem já saiu da partida nunca é sorteado para começar
	order = order.filter(func(i): return not _gone.has(i)) + order.filter(func(i): return _gone.has(i))
	car_team[order[0]] = 0
	car_team[order[1]] = 1
	bench = order[2]
	_next_out = -1


## Carro que está em campo por esta cor (só no modo "Quem toma gol sai").
func active_car(team: int) -> int:
	for i in cars.size():
		if i != bench and car_team[i] == team:
			return i
	return -1


func _can_swap() -> bool:
	return bench >= 0 and not _gone.has(bench)


## Troca quem sai com quem está de fora. Quem entra fica com a cor de quem saiu.
func _swap_bench() -> void:
	if _next_out >= 0 and _can_swap():
		car_team[bench] = car_team[_next_out]
		bench = _next_out
	_next_out = -1
	for team in 2:
		score[team] = stats[active_car(team)][Stat.GOALS]


## O jogador saiu do jogo. Se estava em campo, quem está de fora entra no lugar dele.
func player_left(i: int) -> void:
	_gone[i] = true
	if twisted_metal:
		cars[i].is_demoed = true
		cars[i].pos = Vector3(0, -50.0 - i * 5.0, 0)
		combat.slots[i].flight = 0
	# Uma equipe inteira pode sair, inclusive na morte súbita.
	if battle_only and state != State.GAME_OVER:
		for j in cars.size():
			if car_team[j] == car_team[i] and not _gone.has(j):
				return
		_finish_battle(1 - car_team[i])
		return
	if not winner_stays or i == bench or not _can_swap():
		return
	_next_out = i
	if state == State.PLAYING or state == State.COUNTDOWN:
		start_kickoff()


func start_kickoff() -> void:
	if twisted_metal:
		combat.reset()
	if winner_stays:
		_swap_bench()
	ball.reset()
	ball_active = not battle_only
	last_touch = -1
	_team_touches = [[], []]
	_last_shot_car = -1
	state = State.COUNTDOWN
	state_timer = RL.KICKOFF_COUNTDOWN
	var order := [0, 1, 2, 3, 4]
	# Embaralha as posições (mesma escolha para os dois times, espelhada, como no RL)
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = order[i]
		order[i] = order[j]
		order[j] = tmp
	var count := [0, 0]
	for i in cars.size():
		if i == bench or (twisted_metal and _gone.has(i)):
			# De fora: fica guardado embaixo da arena, como um carro demolido que não volta
			cars[i].reset(Transform3D(Basis.IDENTITY, Vector3(0.0, -50.0 - i * 5.0, 0.0)), 0.0)
			cars[i].is_demoed = true
			continue
		var team := car_team[i]
		var spot: int = order[count[team] % 5]
		count[team] += 1
		var start := PortLayout.spawn(PortLayout.START[spot], team == 1) if port else RL.spawn_transform(spot, team == 1)
		cars[i].reset(start, RL.BOOST_SPAWN_AMOUNT)
		car_bump_other[i] = -1
	events.append({"type": "kickoff"})


# ---------------------------------------------------------------- Tick
func step(controls: Array, dt: float = RL.DT) -> void:
	tick += 1
	_update_state(dt)
	if local_multiplayer and state == State.GAME_OVER:
		# Nenhum controle ou contato pode modificar o placar após o apito.
		return

	var frozen := state == State.COUNTDOWN
	var idle := CarControls.new()
	for i in cars.size():
		var car := cars[i]
		if i == bench or (twisted_metal and _gone.has(i)):
			continue
		if car.is_demoed:
			car.demo_respawn_timer -= dt
			if car.demo_respawn_timer <= 0.0:
				_respawn_after_demo(i)
			continue
		var c: CarControls = idle if (frozen or i >= controls.size() or controls[i] == null) else controls[i]
		car.step(c, dt)
		if car.car_contact_cooldown > 0.0:
			car.car_contact_cooldown = maxf(car.car_contact_cooldown - dt, 0.0)

	# Carro x carro
	for a in cars.size():
		for b in range(a + 1, cars.size()):
			if not cars[a].is_demoed and not cars[b].is_demoed:
				_car_car(a, b)

	# Bola
	if ball_active and not battle_only:
		ball.integrate_velocity(dt)
		ball.collide_world()
		if ball.last_impact > 2.5:
			events.append({"type": "bounce", "pos": ball.pos, "strength": ball.last_impact})
		for i in cars.size():
			if not cars[i].is_demoed:
				_car_ball(i)
		ball.clamp_and_integrate_position(dt)
		_check_goal()

	if twisted_metal and state == State.PLAYING:
		combat.step(self, controls, dt)
	if battle_only and state == State.PLAYING:
		_update_battle_clock(dt)
	_update_pads(dt)


## Fecha o placar só depois de resolver todas as colisões e disparos do tick.
## Duas eliminações simultâneas podem manter o empate na prorrogação.
func _update_battle_clock(dt: float) -> void:
	if overtime:
		clock += dt
	else:
		clock = maxf(0.0, clock - dt)
		if clock > 0.000001:
			return
		clock = 0.0
	if score[0] != score[1]:
		_finish_battle(0 if score[0] > score[1] else 1)
	elif not overtime:
		overtime = true
		events.append({"type": "overtime"})


func _finish_battle(team: int) -> void:
	winner = team
	state = State.GAME_OVER
	state_timer = RL.GAME_OVER_PAUSE
	events.append({"type": "game_over", "winner": winner})


func _update_state(dt: float) -> void:
	match state:
		State.COUNTDOWN:
			state_timer -= dt
			if state_timer <= 0.0:
				state = State.PLAYING
				events.append({"type": "go"})
		State.GOAL:
			state_timer -= dt
			if state_timer <= 0.0:
				if winner >= 0:
					state = State.GAME_OVER
					state_timer = RL.GAME_OVER_PAUSE
					events.append({"type": "game_over", "winner": winner})
				else:
					start_kickoff()
		State.GAME_OVER:
			state_timer -= dt
		State.PLAYING:
			if training_mode or battle_only:
				return
			if winner_stays:
				clock += dt
				return
			if overtime:
				clock += dt
			elif not waiting_ball_ground:
				clock -= dt
				if clock <= 0.0:
					clock = 0.0
					waiting_ball_ground = true
			# Com o tempo zerado, o jogo acaba quando a bola toca o chão
			if waiting_ball_ground and ball.touching_ground:
				waiting_ball_ground = false
				if score[0] == score[1]:
					overtime = true
					clock = 0.0
					events.append({"type": "overtime"})
					start_kickoff()
				else:
					winner = 0 if score[0] > score[1] else 1
					state = State.GAME_OVER
					state_timer = RL.GAME_OVER_PAUSE
					events.append({"type": "game_over", "winner": winner})


func _check_goal() -> void:
	if battle_only or (state != State.PLAYING and state != State.COUNTDOWN):
		return
	var limit := RL.GOAL_SCORE_Z + RL.BALL_RADIUS
	var team := -1
	if ball.pos.z > limit:
		team = 1   # bola no gol azul: ponto do laranja
	elif ball.pos.z < -limit:
		team = 0
	if team < 0:
		return
	score[team] += 1
	var scorer := last_touch if (last_touch >= 0 and car_team[last_touch] == team) else -1
	var touched := scorer >= 0
	if winner_stays:
		scorer = active_car(team)   # é 1x1: até gol contra vale para o adversário
	var assister := -1
	if scorer >= 0:
		_award(scorer, Stat.GOALS, "goal")
		if touched and _last_shot_car != scorer:
			_award(scorer, Stat.SHOTS, "shot")   # todo gol também conta como chute
		# assistência: o companheiro que tocou antes, há pouco tempo, sem o adversário no meio
		var touches: Array = _team_touches[team]
		for k in range(touches.size() - 1, -1, -1):
			var c: int = touches[k][0]
			if c != scorer and tick - int(touches[k][1]) <= int(ASSIST_WINDOW / RL.DT):
				assister = c
				_award(c, Stat.ASSISTS, "assist")
				break
	var goal := {"type": "goal", "team": team, "scorer": scorer, "assist": assister, "pos": ball.pos, "speed": ball.vel.length()}
	if winner_stays:
		goal["goals"] = stats[scorer][Stat.GOALS]
		if stats[scorer][Stat.GOALS] >= STAYS_GOALS:
			winner = team
		elif _can_swap():
			_next_out = active_car(1 - team)
			goal["out"] = _next_out
			goal["in"] = bench
	events.append(goal)
	_goal_blast(ball.pos)
	ball_active = false
	state = State.GOAL
	state_timer = goal_pause
	if overtime:
		winner = team
	elif waiting_ball_ground:
		waiting_ball_ground = false
		if score[0] != score[1]:
			winner = 0 if score[0] > score[1] else 1
		else:
			overtime = true
			clock = 0.0
			events.append({"type": "overtime"})


## Explosão do gol: empurra os carros perto da bola para longe e para o alto.
func _goal_blast(center: Vector3) -> void:
	for c in cars:
		if c.is_demoed:
			continue
		var d := c.pos - center
		var dist := d.length()
		if dist > RL.GOAL_BLAST_RADIUS:
			continue
		var k := 1.0 - dist / RL.GOAL_BLAST_RADIUS
		var dir := d / dist if dist > 0.1 else Vector3(0, 0, 1)
		dir = (dir + Vector3.UP * RL.GOAL_BLAST_UP).normalized()
		c.vel += dir * RL.GOAL_BLAST_SPEED * pow(k, 1.5)
		c.ang_vel += Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * 4.0 * k


# ---------------------------------------------------------------- Carro x bola
func _car_ball(i: int) -> void:
	var car := cars[i]
	var r := RL.BALL_RADIUS
	var h := RL.HITBOX_SIZE * 0.5
	var rel_l := (ball.pos - car.pos) * car.basis - RL.HITBOX_OFFSET
	if absf(rel_l.x) > h.x + r or absf(rel_l.y) > h.y + r or absf(rel_l.z) > h.z + r:
		return
	var pre_vel := ball.vel
	var q := rel_l.clamp(-h, h)
	var diff := rel_l - q
	var d := diff.length()
	var n_l: Vector3
	if d < 1e-6:
		# Centro da bola dentro da caixa: sai pela face mais próxima
		var pen := h - rel_l.abs()
		if pen.x <= pen.y and pen.x <= pen.z:
			n_l = Vector3(signf(rel_l.x) if rel_l.x != 0.0 else 1.0, 0, 0)
			q.x = h.x * n_l.x
			d = -pen.x
		elif pen.y <= pen.z:
			n_l = Vector3(0, signf(rel_l.y) if rel_l.y != 0.0 else 1.0, 0)
			q.y = h.y * n_l.y
			d = -pen.y
		else:
			n_l = Vector3(0, 0, signf(rel_l.z) if rel_l.z != 0.0 else 1.0)
			q.z = h.z * n_l.z
			d = -pen.z
	else:
		n_l = diff / d
	if d >= r:
		return

	var p := car.pos + car.basis * (q + RL.HITBOX_OFFSET)
	var n := car.basis * n_l  # do carro para a bola

	# Impulso extra da Psyonix (com as velocidades antes do contato)
	var extra := Vector3.ZERO
	if tick > car_extra_impulse_tick[i] + 1:
		car_extra_impulse_tick[i] = tick
		var rel_pos := ball.pos - car.pos
		var rel_vel := ball.vel - car.vel
		var rel_speed := minf(rel_vel.length(), RL.BALL_CAR_EXTRA_IMPULSE_MAXDELTAVEL)
		if rel_speed > 0.0:
			var hit_dir := Vector3(rel_pos.x, rel_pos.y * RL.BALL_CAR_EXTRA_IMPULSE_Z_SCALE, rel_pos.z).normalized()
			var fwd := car.forward()
			var adj := fwd * hit_dir.dot(fwd) * (1.0 - RL.BALL_CAR_EXTRA_IMPULSE_FORWARD_SCALE)
			hit_dir = (hit_dir - adj).normalized()
			extra = hit_dir * rel_speed * RL.curve(RL.BALL_CAR_EXTRA_IMPULSE_CURVE, rel_speed)

	# Contato (restituição 0, atrito 2.0)
	var rb := p - ball.pos
	var rc := p - car.pos
	var v_rel := (ball.vel + ball.ang_vel.cross(rb)) - (car.vel + car.ang_vel.cross(rc))
	var vn := v_rel.dot(n)
	var strength := absf(vn)
	if vn < 0.0:
		var k := _ball_denom(rb, n) + car._impulse_denom(rc, n)
		var jn := -(1.0 + RL.CARBALL_RESTITUTION) * vn / k
		ball.apply_impulse(n * jn, rb)
		car.apply_impulse(-n * jn, rc)
		v_rel = (ball.vel + ball.ang_vel.cross(rb)) - (car.vel + car.ang_vel.cross(rc))
		var vt := v_rel - n * v_rel.dot(n)
		var vtl := vt.length()
		if vtl > 1e-4:
			var t := vt / vtl
			var kt := _ball_denom(rb, t) + car._impulse_denom(rc, t)
			var jt := minf(vtl / kt, RL.CARBALL_FRICTION * jn)
			ball.apply_impulse(-t * jt, rb)
			car.apply_impulse(t * jt, rc)
	ball.vel += extra

	# Separa (a bola é 6x mais leve, então ela anda quase tudo)
	var pen_depth := r - d
	ball.pos += n * pen_depth * (6.0 / 7.0)
	car.pos -= n * pen_depth * (1.0 / 7.0)
	last_touch = i
	if strength > 1.0 or extra.length() > 1.0:
		events.append({"type": "ball_hit", "car": i, "strength": strength + extra.length(), "pos": ball.pos})
		# Defesa: a bola ia entrar no gol do time deste carro e não vai mais
		var own_side := 1.0 if car_team[i] == 0 else -1.0
		var into_own := _time_to_goal(ball.pos, pre_vel, own_side)
		if pre_vel.z * own_side > 5.0 and into_own >= 0.0 and _time_to_goal(ball.pos, ball.vel, own_side) < 0.0:
			var epic := into_own < EPIC_SAVE_TIME
			_award(i, Stat.SAVES, "save" if not epic else "epic_save")
			if epic:
				stats[i][Stat.EPIC_SAVES] += 1
			events.append({"type": "save", "car": i, "epic": epic})
		# chute a gol: depois do toque a bola vai entrar no gol adversário (e antes não ia)
		if _time_to_goal(ball.pos, ball.vel, -own_side) >= 0.0 and _time_to_goal(ball.pos, pre_vel, -own_side) < 0.0:
			_award(i, Stat.SHOTS, "shot")
			_last_shot_car = i
			events.append({"type": "shot", "car": i})
		elif _last_shot_car != i:
			_last_shot_car = -1
	_register_touch(i)


func _award(i: int, stat: int, kind: String) -> void:
	stats[i][stat] += 1
	points[i] += POINTS[kind]


func _register_touch(i: int) -> void:
	var team := car_team[i]
	_team_touches[1 - team] = []
	var list: Array = _team_touches[team]
	if list.size() > 0 and list[list.size() - 1][0] == i:
		list[list.size() - 1][1] = tick
	else:
		list.append([i, tick])
		if list.size() > 4:
			list.pop_front()


## Previsão simples (gravidade e quique no chão) para saber se a bola entra no gol do lado dado.
func _heading_into_goal(p: Vector3, v: Vector3, side: float) -> bool:
	return _time_to_goal(p, v, side) >= 0.0


## Em quantos segundos a bola entra no gol do lado dado (-1 = não entra nos próximos 2,5 s).
func _time_to_goal(p: Vector3, v: Vector3, side: float) -> float:
	var dt := 1.0 / 30.0
	for k in 75:
		v.y += RL.GRAVITY * dt
		p += v * dt
		if p.y < RL.BALL_RADIUS and v.y < 0.0:
			p.y = RL.BALL_RADIUS
			v.y = -v.y * RL.BALL_RESTITUTION
		if absf(p.x) > RL.ARENA_HALF_X or p.y > RL.ARENA_HEIGHT:
			return -1.0
		if p.z * side >= RL.GOAL_SCORE_Z:
			return (k + 1) * dt if (absf(p.x) < RL.GOAL_HALF_WIDTH and p.y < RL.GOAL_HEIGHT) else -1.0
	return -1.0


func _ball_denom(rel: Vector3, n: Vector3) -> float:
	var rn := rel.cross(n)
	return ball.inv_mass + rn.length_squared() * ball.inv_inertia


# ---------------------------------------------------------------- Carro x carro (bump e demolição)
func _car_car(a: int, b: int) -> void:
	var A := cars[a]
	var B := cars[b]
	if A.pos.distance_squared_to(B.pos) > 3.0 * 3.0:
		return
	var h := RL.HITBOX_SIZE * 0.5
	var pts := PackedVector3Array()
	var nrm := PackedVector3Array()   # normal de B para A
	var dep := PackedFloat64Array()
	_points_inside(A, B, h, pts, nrm, dep, 1.0)
	var count_a := pts.size()   # [0, count_a) são pontos de A; o resto são de B
	_points_inside(B, A, h, pts, nrm, dep, -1.0)
	if pts.is_empty():
		return

	var deepest := 0
	for k in dep.size():
		if dep[k] > dep[deepest]:
			deepest = k
	var cp := pts[deepest]
	var n := nrm[deepest]

	# Quem bateu de frente? (ponto de contato à frente de BUMP_MIN_FORWARD_DIST)
	var bumps := []
	for pair in [[a, b], [b, a]]:
		var att: int = pair[0]
		var vic: int = pair[1]
		var X := cars[att]
		var Y := cars[vic]
		if X.car_contact_cooldown > 0.0 and car_bump_other[att] == vic:
			continue
		# Algum ponto de contato, levado até a superfície do atacante, está na frente dele?
		var front_hit := false
		for k in pts.size():
			var own := (k < count_a) == (att == a)
			var sp := pts[k]
			if not own:
				# ponto do outro carro dentro do atacante: leva até a face do atacante
				var out_of_attacker := nrm[k] if att == b else -nrm[k]
				sp = sp + out_of_attacker * dep[k]
			var local := (sp - X.pos) * X.basis
			if -local.z >= RL.BUMP_MIN_FORWARD_DIST:
				front_hit = true
				break
		if not front_hit:
			continue
		var dir_to := (Y.pos - X.pos).normalized()
		if X.is_supersonic and car_team[att] != car_team[vic]:
			bumps.append([att, vic, null])
		else:
			var speed_towards := X.vel.dot(dir_to)
			var away := Y.vel.dot(dir_to)
			if speed_towards > away:
				var up_dir := Y.basis.y if Y.is_on_ground else Vector3.UP
				var curve := RL.BUMP_VEL_GROUND_CURVE if Y.is_on_ground else RL.BUMP_VEL_AIR_CURVE
				var imp := X.vel.normalized() * RL.curve(curve, speed_towards) \
					+ up_dir * RL.curve(RL.BUMP_UPWARD_VEL_CURVE, speed_towards)
				bumps.append([att, vic, imp])
		X.car_contact_cooldown = RL.BUMP_COOLDOWN_TIME
		car_bump_other[att] = vic

	# Resolve o contato
	for it in 3:
		for k in pts.size():
			var p := pts[k]
			var nn := nrm[k]
			var ra := p - A.pos
			var rb := p - B.pos
			var v_rel := (A.vel + A.ang_vel.cross(ra)) - (B.vel + B.ang_vel.cross(rb))
			var vn := v_rel.dot(nn)
			if vn >= 0.0:
				continue
			var e := RL.CARCAR_RESTITUTION if it == 0 else 0.0
			var kk := A._impulse_denom(ra, nn) + B._impulse_denom(rb, nn)
			var jn := -(1.0 + e) * vn / kk
			A.apply_impulse(nn * jn, ra)
			B.apply_impulse(-nn * jn, rb)
			v_rel = (A.vel + A.ang_vel.cross(ra)) - (B.vel + B.ang_vel.cross(rb))
			var vt := v_rel - nn * v_rel.dot(nn)
			var vtl := vt.length()
			if vtl > 1e-4:
				var t := vt / vtl
				var kt := A._impulse_denom(ra, t) + B._impulse_denom(rb, t)
				var jt := minf(vtl / kt, RL.CARCAR_FRICTION * jn)
				A.apply_impulse(-t * jt, ra)
				B.apply_impulse(t * jt, rb)
	A.pos += n * dep[deepest] * 0.5
	B.pos -= n * dep[deepest] * 0.5

	for bmp in bumps:
		if bmp[2] == null:
			_demolish(bmp[1], bmp[0])
		else:
			cars[bmp[1]].vel += bmp[2]
			events.append({"type": "bump", "attacker": bmp[0], "victim": bmp[1]})


## Pontos da hitbox de P que estão dentro da hitbox de Q. sign=1: normal de Q para P.
func _points_inside(P: CarPhysics, Q: CarPhysics, h: Vector3, pts: PackedVector3Array,
		nrm: PackedVector3Array, dep: PackedFloat64Array, sign: float) -> void:
	for lp in P._hit_points:
		var wp := P.pos + P.basis * lp
		var lq := (wp - Q.pos) * Q.basis - RL.HITBOX_OFFSET
		var pen := h - lq.abs()
		if pen.x <= 0.0 or pen.y <= 0.0 or pen.z <= 0.0:
			continue
		var n_l: Vector3
		var depth: float
		if pen.x <= pen.y and pen.x <= pen.z:
			n_l = Vector3(signf(lq.x) if lq.x != 0.0 else 1.0, 0, 0)
			depth = pen.x
		elif pen.y <= pen.z:
			n_l = Vector3(0, signf(lq.y) if lq.y != 0.0 else 1.0, 0)
			depth = pen.y
		else:
			n_l = Vector3(0, 0, signf(lq.z) if lq.z != 0.0 else 1.0)
			depth = pen.z
		pts.append(wp)
		nrm.append(Q.basis * n_l * sign)
		dep.append(depth)


func _demolish(victim: int, attacker: int, cause := "collision", impact := Vector3.ZERO) -> void:
	var v := cars[victim]
	if battle_only and (state != State.PLAYING or v.is_demoed):
		return
	if twisted_metal:
		if combat.slots[victim].shield > 0 or car_team[victim] == car_team[attacker]:
			return
		combat.slots[victim].hp = 0
	# A câmera precisa do ponto de impacto antes que o carro seja retirado do campo.
	events.append({"type": "demo", "attacker": attacker, "victim": victim, "pos": v.pos,
		"cause": cause, "tick": tick, "impact": v.pos if cause == "collision" else impact})
	if car_team[attacker] != car_team[victim]:
		_award(attacker, Stat.DEMOS, "demo")
		if battle_only:
			score[car_team[attacker]] += 1
			deaths[victim] += 1
	v.is_demoed = true
	v.demo_respawn_timer = RL.DEMO_RESPAWN_TIME
	v.vel = Vector3.ZERO
	v.ang_vel = Vector3.ZERO
	v.pos = Vector3(0.0, -50.0 - victim * 5.0, 0.0)


func _respawn_after_demo(i: int) -> void:
	if twisted_metal:
		combat.respawn(i)
	var team := car_team[i]
	var t: Transform3D
	if port:
		# Evita reaparecer em cima de outro carro ou num tiroteio.
		var best := -1.0
		var offset := rng.randi_range(0, PortLayout.RETURN.size() - 1)
		for j in PortLayout.RETURN.size():
			var v: Vector2 = PortLayout.RETURN[(j + offset) % PortLayout.RETURN.size()]
			var candidate := PortLayout.spawn(v, team == 1, RL.CAR_RESPAWN_Z)
			var gap := 32.0 * 32.0
			for other in cars:
				if not other.is_demoed:
					gap = minf(gap, other.pos.distance_squared_to(candidate.origin))
			if gap > best:
				best = gap
				t = candidate
	else:
		var spot: Vector2 = RL.RESPAWN_SPOTS[rng.randi_range(0, RL.RESPAWN_SPOTS.size() - 1)]
		if team == 1:
			spot = -spot
		var yaw := PI * 0.5 if team == 0 else -PI * 0.5
		t = Transform3D(Basis(Vector3.UP, yaw - PI * 0.5), Vector3(spot.x * RL.UU, RL.CAR_RESPAWN_Z, -spot.y * RL.UU))
	if local_multiplayer and not _free_respawn(t.origin):
		t = _local_alternative(team, t)
	cars[i].reset(t, RL.BOOST_SPAWN_AMOUNT)
	events.append({"type": "respawn", "car": i})


func _free_respawn(pos: Vector3) -> bool:
	const GAP_SQ := 2.0 * 2.0
	if ball_active and pos.distance_squared_to(ball.pos) < GAP_SQ:
		return false
	for other in cars:
		if not other.is_demoed and other.pos.distance_squared_to(pos) < GAP_SQ:
			return false
	return true


## O Porto já escolheu a vaga mais distante. No estádio, tente primeiro as
## outras vagas de retorno. Se todas estiverem ocupadas, use a própria largada.
func _local_alternative(team: int, spawn: Transform3D) -> Transform3D:
	var orange := team == 1
	if not port:
		for spot: Vector2 in RL.RESPAWN_SPOTS:
			var p := RL.rl_to_godot_xy(-spot if orange else spot)
			p.y = RL.CAR_RESPAWN_Z
			if _free_respawn(p):
				return Transform3D(spawn.basis, p)
	var starts := PortLayout.START.size() if port else RL.KICKOFF_SPAWNS.size()
	for k in starts:
		var t := PortLayout.spawn(PortLayout.START[k], orange) if port else RL.spawn_transform(k, orange)
		t.origin.y = RL.CAR_RESPAWN_Z
		if _free_respawn(t.origin):
			return t
	return spawn


# ---------------------------------------------------------------- Rede
func write_snapshot(buf: StreamPeerBuffer) -> void:
	buf.put_u32(tick)
	buf.put_u8(state)
	buf.put_float(state_timer)
	buf.put_float(clock)
	buf.put_u8((1 if overtime else 0) | (2 if waiting_ball_ground else 0) | (4 if ball_active else 0))
	buf.put_8(winner)
	buf.put_8(last_touch)
	# Na batalha o time pode ultrapassar 255 pontos. Não há bola a transmitir.
	if battle_only:
		buf.put_u16(score[0])
		buf.put_u16(score[1])
	else:
		buf.put_u8(score[0])
		buf.put_u8(score[1])
		var q := ball.basis.get_rotation_quaternion()
		for v in [ball.pos.x, ball.pos.y, ball.pos.z, ball.vel.x, ball.vel.y, ball.vel.z,
				ball.ang_vel.x, ball.ang_vel.y, ball.ang_vel.z, q.x, q.y, q.z, q.w]:
			buf.put_float(v)
	for k in pad_timer.size():
		buf.put_u8(int(ceil(pad_timer[k] * 20.0)))
	buf.put_u8(cars.size())
	for c in cars:
		c.write_state(buf)
	for i in cars.size():
		if battle_only:
			buf.put_u16(stats[i][Stat.DEMOS])
			buf.put_u16(deaths[i])
		else:
			for s in STAT_COUNT:
				buf.put_u8(mini(stats[i][s], 255))
		buf.put_u16(clampi(points[i], 0, 65535))
	if winner_stays:
		buf.put_8(bench)
		for team in car_team:
			buf.put_u8(team)
	if twisted_metal:
		combat.write_snapshot(buf)


func read_snapshot(buf: StreamPeerBuffer) -> void:
	tick = buf.get_u32()
	state = buf.get_u8() as State
	state_timer = buf.get_float()
	clock = buf.get_float()
	var fl := buf.get_u8()
	overtime = fl & 1 != 0
	waiting_ball_ground = fl & 2 != 0
	ball_active = fl & 4 != 0
	winner = buf.get_8()
	last_touch = buf.get_8()
	if battle_only:
		ball_active = false
		score[0] = buf.get_u16()
		score[1] = buf.get_u16()
	else:
		score[0] = buf.get_u8()
		score[1] = buf.get_u8()
		var f := []
		for i in 13:
			f.append(buf.get_float())
		ball.pos = Vector3(f[0], f[1], f[2])
		ball.vel = Vector3(f[3], f[4], f[5])
		ball.ang_vel = Vector3(f[6], f[7], f[8])
		ball.basis = Basis(Quaternion(f[9], f[10], f[11], f[12]).normalized())
	for k in pad_timer.size():
		pad_timer[k] = buf.get_u8() / 20.0
	var n := buf.get_u8()
	for i in n:
		if i < cars.size():
			cars[i].read_state(buf)
	for i in n:
		if battle_only:
			var eliminations := buf.get_u16()
			var losses := buf.get_u16()
			if i < stats.size():
				stats[i][Stat.DEMOS] = eliminations
				deaths[i] = losses
		else:
			for s in STAT_COUNT:
				var val := buf.get_u8()
				if i < stats.size():
					stats[i][s] = val
		var pts := buf.get_u16()
		if i < points.size():
			points[i] = pts
	if winner_stays:
		bench = buf.get_8()
		for i in n:
			car_team[i] = buf.get_u8()
	if twisted_metal:
		combat.read_snapshot(buf)


# ---------------------------------------------------------------- Pads de boost
func _update_pads(dt: float) -> void:
	for k in pad_pos.size():
		if pad_timer[k] > 0.0:
			pad_timer[k] = maxf(pad_timer[k] - dt, 0.0)
			continue
		var big: bool = pad_big[k]
		var rad := RL.PAD_CYL_RAD_BIG if big else RL.PAD_CYL_RAD_SMALL
		var pp := pad_pos[k]
		for i in cars.size():
			var c := cars[i]
			if c.is_demoed or c.boost >= RL.BOOST_MAX:
				continue
			var dx := c.pos.x - pp.x
			var dz := c.pos.z - pp.z
			if dx * dx + dz * dz < rad * rad and c.pos.y - pp.y < RL.PAD_CYL_HEIGHT:
				c.boost = minf(c.boost + (RL.PAD_AMOUNT_BIG if big else RL.PAD_AMOUNT_SMALL), RL.BOOST_MAX)
				pad_timer[k] = RL.PAD_COOLDOWN_BIG if big else RL.PAD_COOLDOWN_SMALL
				events.append({"type": "pad", "pad": k, "car": i})
				break
