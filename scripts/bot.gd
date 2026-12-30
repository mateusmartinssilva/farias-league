class_name BotBrain
extends RefCounted
## Bots para jogar contra ou de parceiro (só no modo offline).
##
## Como pensam, no estilo dos bots do RL:
## - prevêem onde a bola vai estar nos próximos 3,5 s (mesma física da bola do jogo);
## - em cada time, quem chega primeiro na bola vai nela (pode ser você: aí o bot fica atrás);
## - quem vai na bola chega por trás dela e chuta para o gol adversário
##   (no próprio campo, chuta para longe do próprio gol);
## - os outros ficam entre a bola e o próprio gol, pegando boost grande quando estão sem.
## Nível: Fácil (sem boost, mais lento, demora a reagir), Médio (boost, flip no kickoff,
## pula em bola alta), Difícil (tudo isso e flip no chute).

enum Level { EASY, MEDIUM, HARD }
const NAMES := ["Zeca", "Tião", "Juca", "Bino", "Dudu", "Nando"]
const LEVEL_NAMES := ["Fácil", "Médio", "Difícil"]

# No combate puro os bots não devem eliminar à distância assim que o escudo cai.
const BATTLE_GUN_RANGE := [13.0, 22.0, 32.0]
const BATTLE_BOMB_RANGE := [6.0, 13.0, 19.0]
const CLEARANCE := 1.35
const FROM := 0
const TO := 1

const PRED_DT := 1.0 / 60.0
const PRED_STEPS := 210        # 3,5 s de previsão
const PRED_EVERY := 4          # recalcula a cada 4 ticks (30 vezes por segundo)

var sim: MatchSim
var level := Level.MEDIUM
var bots := {}                 # índice do carro -> estado do bot

var _path: Array = []          # [[t, pos], ...] previsão da bola
var _pred_tick := -1000
var _pred_ball := BallPhysics.new()
var _rank_tick := -1
var _ranks := {}
var _prev_attacker := {}
var _routes: AStar3D


func _init(s: MatchSim, lvl: int) -> void:
	sim = s
	level = lvl


func add_bot(index: int) -> void:
	bots[index] = {"flip_t": -1.0, "flip_yaw": 0.0, "flip_boost": false, "stuck": 0.0,
		"jump_t": 0.0, "target": Vector3.ZERO, "boost": false, "arrive": false, "think": 0}


func is_bot(index: int) -> bool:
	return bots.has(index)


# ---------------------------------------------------------------- Controles de um bot
func controls(i: int) -> CarControls:
	var c := CarControls.new()
	var car := sim.cars[i]
	var st: Dictionary = bots[i]
	if car.is_demoed or sim.state == MatchSim.State.GAME_OVER or (sim.battle_only and sim.state != MatchSim.State.PLAYING):
		if sim.battle_only:
			st["enemy"] = -1
			if sim.port:
				st["reverse"] = 0
			st["think"] = 0
			st["stuck"] = 0.0
		return c
	if sim.twisted_metal and sim.state == MatchSim.State.PLAYING:
		# Nos dois modos com armas, aproveita os alvos que cruzam a frente.
		var slot := sim.combat.slots[i]
		var firing := level == Level.HARD or (sim.tick + i * 43) % 180 < (60 if level == Level.EASY else 120)
		if firing and (slot.gun_wait == 0 or slot.reload == 0):
			var target := sim.combat.target(sim, i)
			if target >= 0:
				var d := car.pos.distance_to(sim.cars[target].pos)
				if sim.battle_only:
					c.gun = d < BATTLE_GUN_RANGE[level]
					c.bazooka = d < BATTLE_BOMB_RANGE[level]
				else:
					c.gun = true
					c.bazooka = d < (10.0 if level == Level.EASY else 22.0)
	if sim.battle_only:
		_battle_drive(i, st, c)
		return c
	_predict()

	# Flip em andamento
	if st["flip_t"] >= 0.0:
		_do_flip(car, st, c)
		return c
	# No ar: segura o pulo se ainda está subindo para a bola, e endireita o carro
	if not car.is_on_ground:
		if st["jump_t"] > 0.0:
			st["jump_t"] -= RL.DT
			c.jump = true
		_air_recover(car, c)
		c.throttle = 1.0
		return c
	st["jump_t"] = 0.0

	var team := sim.car_team[i]
	var rank := _rank(i)
	var ball := sim.ball.pos
	var kickoff := _is_kickoff()
	var dir_attack := -1.0 if team == 0 else 1.0   # azul ataca para -Z

	# Fácil reage devagar: só repensa o alvo a cada 0,2 s
	var rethink: bool = level != Level.EASY or sim.tick >= int(st["think"])
	if rethink:
		st["think"] = sim.tick + 14
		var target: Vector3
		var want_boost := false
		var arrive := false
		if kickoff:
			if rank == 0:
				target = ball
				want_boost = true
			else:
				target = _support_spot(team, rank, car)
				arrive = true
		elif rank == 0:
			var hit := _intercept(car, 2.3 if level == Level.HARD else 1.7)
			var p: Vector3 = hit[1]
			var shot := _shot_dir(team, p)
			var dist := _flat(car.pos, p)
			target = p - shot * (RL.BALL_RADIUS + 0.7 + clampf(dist * 0.35, 0.0, 3.2))
			# Do lado errado da bola (ela está entre mim e o meu gol): volta por fora
			if (car.pos.z - p.z) * dir_attack > 1.0:
				var side := signf(car.pos.x - p.x)
				if side == 0.0:
					side = 1.0
				target = Vector3(p.x + side * 3.5, 0.0, p.z - dir_attack * 5.0)
			var danger := (p.z - _own_goal(team).z) * dir_attack < 25.0   # bola perto do meu gol
			want_boost = dist > 9.0 or danger
			# sem boost e sem perigo: passa num boost grande que esteja no caminho
			if level != Level.EASY and car.boost < 25.0 and not danger and dist > 12.0:
				var pad := _pad_on_way(car, target)
				if pad >= 0:
					target = sim.pad_pos[pad]
		else:
			target = _support_spot(team, rank, car)
			arrive = true
			want_boost = _flat(car.pos, target) > 25.0
		target.x = clampf(target.x, -RL.ARENA_HALF_X + 1.2, RL.ARENA_HALF_X - 1.2)
		target.z = clampf(target.z, -RL.ARENA_HALF_Z + 1.0, RL.ARENA_HALF_Z - 1.0)
		st["target"] = target
		st["boost"] = want_boost
		st["arrive"] = arrive

	_drive(car, st, c, st["target"], st["boost"], st["arrive"], ball)

	# Kickoff: flip na bola (médio e difícil)
	var to_ball := ball - car.pos
	var bl := to_ball * car.basis
	var bd := Vector2(bl.x, bl.z).length()
	var ba := atan2(bl.x, -bl.z)
	var fwd_speed := car.vel.dot(car.forward())
	if rank == 0 and level != Level.EASY:
		if kickoff and bd < 7.5 and bd > 5.0 and fwd_speed > 11.0 and absf(ba) < 0.25:
			_start_flip(st, 0.0, true)
		elif not kickoff and level == Level.HARD and ball.y < 1.5 and bd < 3.0 and absf(ba) < 0.35 \
				and fwd_speed > 7.0 and _shot_dir(team, ball).dot(car.forward()) > 0.3:
			_start_flip(st, clampf(ba * 2.0, -1.0, 1.0), false)
		elif ball.y > 2.0 and ball.y < 4.6 and bd < ball.y * 1.5 + 0.5 and absf(ba) < 0.3:
			# bola alta na frente: pula para alcançar
			c.jump = true
			st["jump_t"] = 0.2
	return c


# ---------------------------------------------------------------- Combate sem bola
## Prioriza quem já está à frente e mantém o alvo para não oscilar entre dois
## carros em um cruzamento. Pode perseguir um protegido se ele for o último.
func _enemy(i: int, previous: int) -> int:
	var car := sim.cars[i]
	var best := -1
	var best_cost := INF
	for j in sim.cars.size():
		if sim.car_team[j] == sim.car_team[i] or sim.cars[j].is_demoed:
			continue
		var d := sim.cars[j].pos - car.pos
		var slot := sim.combat.slots[j]
		var cost := d.length() - 9.0 * car.forward().dot(d.normalized())
		if sim.port and PortLayout.blocked(car.pos, sim.cars[j].pos):
			cost += 18.0
		if slot.shield > 0:
			cost += 25.0
		if level == Level.HARD:
			cost += slot.hp * .07
		if previous == j:
			cost -= 5.0
		if cost < best_cost:
			best = j
			best_cost = cost
	return best


func _battle_drive(i: int, st: Dictionary, c: CarControls) -> void:
	var car := sim.cars[i]
	if not car.is_on_ground:
		_air_recover(car, c)
		c.throttle = 1.0
		return
	var enemy: int = st.get("enemy", -1)
	if sim.tick >= int(st["think"]) or (enemy >= 0 and sim.cars[enemy].is_demoed):
		enemy = _enemy(i, enemy)
		st["enemy"] = enemy
		st["think"] = sim.tick + (24 if level == Level.EASY else 8)
		var target := Vector3.ZERO
		if enemy >= 0:
			var foe := sim.cars[enemy]
			var lead := 0.0 if level == Level.EASY else minf(.20, car.pos.distance_to(foe.pos) * .012)
			target = foe.pos + foe.vel * lead
			# Desvia na passagem de frente em vez de ficar preso contra o para-choque.
			if level != Level.EASY and _flat(car.pos, foe.pos) < 8.0 and car.forward().dot(foe.forward()) < -.75:
				target += car.basis.x * 1.8
		# Entre reaparecimentos, volta ao centro passando por um boost.
		if level != Level.EASY and car.boost < 30.0 and (enemy < 0 or _flat(car.pos, target) > 22.0):
			var pad := _pad_on_way(car, target)
			if pad >= 0:
				target = sim.pad_pos[pad]
		if sim.port:
			target.x = clampf(target.x, -PortLayout.HX + 3.0, PortLayout.HX - 3.0)
			target.z = clampf(target.z, -PortLayout.HZ + 3.0, PortLayout.HZ - 3.0)
			var point := _waypoint(car, target)
			st["detour"] = _flat(point, target) > 1.0
			st["target"] = point
			var ahead := car.forward() * (2.5 + car.vel.length_squared() * .018)
			st["obstacle"] = PortLayout.blocked(car.pos, car.pos + ahead, .48)
		else:
			target.x = clampf(target.x, -RL.ARENA_HALF_X + 1.0, RL.ARENA_HALF_X - 1.0)
			target.z = clampf(target.z, -RL.ARENA_HALF_Z + 1.0, RL.ARENA_HALF_Z - 1.0)
			st["target"] = target
	var target: Vector3 = st["target"]
	var dist := _flat(car.pos, target)
	var ang := absf(_angle_to(car, target))
	_drive(car, st, c, target, enemy >= 0 and dist > 18.0, false, target)
	# Desliza para reenquadrar quem passou pela lateral, em vez de dar voltas largas.
	var speed := car.vel.dot(car.forward())
	if ang > .90 and speed > 6.0:
		c.handbrake = true
		if speed > 11.0:
			c.throttle = -.5
	elif enemy >= 0 and dist < 9.0 and speed > 8.0 and not car.is_supersonic:
		c.throttle = -.35
	if sim.port:
		_avoid_cargo(car, st, c, dist, speed)


# ---------------------------------------------------------------- Pátio de contêineres
## Grafo de visibilidade compartilhado por todos os bots da partida.
## Os vértices ficam além das quinas para permitir a curva em velocidade.
func _build_routes() -> void:
	_routes = AStar3D.new()
	for box: AABB in PortLayout.BOXES:
		var corner := box.grow(3.2)
		for x: float in [corner.position.x, corner.end.x]:
			for z: float in [corner.position.z, corner.end.z]:
				var id := _routes.get_point_count() + 2
				_link_point(id, Vector3(x, .4, z))


func _link_point(id: int, pos: Vector3) -> void:
	_routes.add_point(id, pos)
	for other in _routes.get_point_ids():
		if other < 2 or other == id:
			continue
		if not PortLayout.blocked(pos, _routes.get_point_position(other), CLEARANCE):
			_routes.connect_points(id, other)


## O carro pode encostar no obstáculo, e a previsão do alvo pode cair dentro dele.
## Para buscar uma rota, projete os dois no corredor livre mais próximo.
func _lane(pos: Vector3) -> Vector3:
	pos.y = .4
	for box: AABB in PortLayout.BOXES:
		var expanded := box.grow(CLEARANCE + .1)
		if expanded.has_point(pos):
			var delta := pos - box.get_center()
			var half := expanded.size * .5
			if half.x - absf(delta.x) < half.z - absf(delta.z):
				pos.x = expanded.end.x if delta.x >= 0 else expanded.position.x
			else:
				pos.z = expanded.end.z if delta.z >= 0 else expanded.position.z
			break
	return pos


func _waypoint(car: CarPhysics, target: Vector3) -> Vector3:
	var start := _lane(car.pos)
	var finish := _lane(target)
	if not PortLayout.blocked(start, finish, CLEARANCE):
		return finish
	if _routes == null:
		_build_routes()
	_link_point(FROM, start)
	_link_point(TO, finish)
	var path := _routes.get_point_path(FROM, TO)
	_routes.remove_point(FROM)
	_routes.remove_point(TO)
	if path.size() < 3:
		return finish
	return path[2] if start.distance_to(path[1]) < 1.7 else path[1]


## Freia antes de entrar na curva. Se bater de frente, recua esterçando
## ao contrário para abrir espaço e já voltar apontando para a passagem.
func _avoid_cargo(car: CarPhysics, st: Dictionary, c: CarControls, dist: float, speed: float) -> void:
	var reverse: int = st.get("reverse", 0)
	if reverse > sim.tick:
		c.throttle = -1.0
		c.steer = st["reverse_steer"]
		c.handbrake = false
		c.boost = false
		return
	if dist < 10.0 and speed > 10.0 and st["detour"]:
		c.boost = false
		c.throttle = -.5
	if not st["obstacle"]:
		return
	c.boost = false
	if speed > 6.0:
		c.throttle = -.5
		c.handbrake = false
	elif st["stuck"] > .25:
		st["stuck"] = 0.0
		st["reverse"] = sim.tick + 54
		st["reverse_steer"] = -1.0 if c.steer > 0.0 else 1.0
		st["think"] = st["reverse"]


# ---------------------------------------------------------------- Direção
func _drive(car: CarPhysics, st: Dictionary, c: CarControls, target: Vector3, want_boost: bool,
		arrive: bool, look: Vector3) -> void:
	var local := (target - car.pos) * car.basis
	var ang := atan2(local.x, -local.z)
	var dist := Vector2(local.x, local.z).length()
	var fwd_speed := car.vel.dot(car.forward())
	var max_thr := 0.92 if level == Level.EASY else 1.0
	c.steer = clampf(ang * (2.2 if level == Level.EASY else 3.2), -1.0, 1.0)
	c.throttle = max_thr
	if arrive:
		if dist < 3.0:
			# chegou: fica virado para a bola
			var la := (look - car.pos) * car.basis
			var a2 := atan2(la.x, -la.z)
			c.steer = clampf(a2 * 3.0, -1.0, 1.0)
			c.throttle = 0.0 if absf(a2) < 0.5 else 0.35
			if fwd_speed > 3.0:
				c.throttle = -0.6
		elif dist < 14.0:
			c.throttle = clampf(dist / 14.0, 0.3, 1.0) * max_thr
			if fwd_speed > dist * 1.5 + 3.0:
				c.throttle = -0.5
	if absf(ang) > 1.5 and fwd_speed > 7.0:
		c.handbrake = true
	c.boost = want_boost and level != Level.EASY and absf(ang) < 0.3 and car.boost > 0.0 \
		and not car.is_supersonic and c.throttle > 0.9
	# Preso (acelerando e parado): pula para se soltar / desvirar
	if car.vel.length() < 1.0 and absf(c.throttle) > 0.2:
		st["stuck"] += RL.DT
	else:
		st["stuck"] = 0.0
	if st["stuck"] > 1.0:
		c.jump = true
		st["stuck"] = 0.0


func _start_flip(st: Dictionary, yaw: float, with_boost: bool) -> void:
	st["flip_t"] = 0.0
	st["flip_yaw"] = yaw
	st["flip_boost"] = with_boost


## Flip para a frente: pulo curto, solta, segundo pulo com o analógico para a frente.
func _do_flip(car: CarPhysics, st: Dictionary, c: CarControls) -> void:
	var t: float = st["flip_t"]
	st["flip_t"] = t + RL.DT
	c.throttle = 1.0
	c.boost = st["flip_boost"] and t < 0.12 and car.boost > 0.0
	if t < 0.07:
		c.jump = true
	elif t < 0.12:
		c.jump = false
	elif t < 0.2:
		c.jump = true
		c.pitch = -1.0
		c.yaw = st["flip_yaw"]
	if t > 1.2 or (t > 0.35 and car.is_on_ground):
		st["flip_t"] = -1.0


## No ar: deixa o carro de pé e com o nariz na horizontal para cair de rodas.
func _air_recover(car: CarPhysics, c: CarControls) -> void:
	var right := car.basis.x
	var fwd := car.forward()
	var w := car.ang_vel * car.basis   # giro no referencial do carro
	if car.basis.y.y < 0.0 and absf(right.y) < 0.2:
		c.roll = 1.0
	else:
		c.roll = clampf(right.y * 3.0 + w.z * 0.35, -1.0, 1.0)
	c.pitch = clampf(-fwd.y * 3.0 - w.x * 0.35, -1.0, 1.0)


# ---------------------------------------------------------------- Bola e posições
func _predict() -> void:
	if sim.tick >= _pred_tick and sim.tick - _pred_tick < PRED_EVERY:
		return
	_pred_tick = sim.tick
	_path.clear()
	if not sim.ball_active:
		return
	var b := _pred_ball
	b.pos = sim.ball.pos
	b.vel = sim.ball.vel
	b.ang_vel = sim.ball.ang_vel
	var t := 0.0
	for k in PRED_STEPS:
		b.integrate_velocity(PRED_DT)
		b.collide_world()
		if b.vel.length_squared() > RL.BALL_MAX_SPEED * RL.BALL_MAX_SPEED:
			b.vel = b.vel.normalized() * RL.BALL_MAX_SPEED
		b.pos += b.vel * PRED_DT
		t += PRED_DT
		_path.append([t, b.pos])


## Primeiro ponto da previsão que o carro consegue alcançar a tempo (bola baixa o bastante).
func _intercept(car: CarPhysics, reach_h: float) -> Array:
	if _path.is_empty():
		return [0.0, sim.ball.pos]
	var v0 := maxf(car.vel.dot(car.forward()), 0.0)
	var use_boost := car.boost > 5.0 and level != Level.EASY
	var acc := 14.0 if use_boost else 6.0
	var vmax := RL.CAR_MAX_SPEED if use_boost else 14.1
	var t_acc := maxf((vmax - v0) / acc, 0.0)
	for e in _path:
		var p: Vector3 = e[1]
		if p.y > reach_h:
			continue
		var t: float = e[0]
		var d := _flat(car.pos, p) - 1.8
		var tt := maxf(t - absf(_angle_to(car, p)) * 0.35, 0.0)
		var s: float
		if tt < t_acc:
			s = v0 * tt + 0.5 * acc * tt * tt
		else:
			s = v0 * t_acc + 0.5 * acc * t_acc * t_acc + vmax * (tt - t_acc)
		if s >= d:
			return [t, p]
	var last: Array = _path[_path.size() - 1]
	return [last[0], last[1]]


## Para onde mandar a bola: no campo adversário, para o gol; no próprio campo, para longe do gol.
func _shot_dir(team: int, p: Vector3) -> Vector3:
	var opp := _opp_goal(team)
	var own := _own_goal(team)
	var dir_attack := -1.0 if team == 0 else 1.0
	var to_goal := Vector3(opp.x - p.x, 0.0, opp.z - p.z).normalized()
	var away := Vector3(p.x - own.x, 0.0, p.z - own.z).normalized()
	var k := clampf(0.5 + p.z * dir_attack / RL.ARENA_HALF_Z, 0.0, 1.0)   # 0 = no meu gol, 1 = no gol deles
	var d := away.lerp(to_goal, k)
	if d.length() < 0.01:
		return to_goal
	return d.normalized()


## Boost grande ativo perto, mais ou menos na direção de onde o carro vai.
func _pad_on_way(car: CarPhysics, target: Vector3) -> int:
	var to_t := Vector3(target.x - car.pos.x, 0.0, target.z - car.pos.z).normalized()
	var best := -1
	var best_d := 18.0
	for k in sim.pad_pos.size():
		if not sim.pad_big[k] or sim.pad_timer[k] > 0.0:
			continue
		var to_p := Vector3(sim.pad_pos[k].x - car.pos.x, 0.0, sim.pad_pos[k].z - car.pos.z)
		var d := to_p.length()
		if d < best_d and to_p.normalized().dot(to_t) > 0.5:
			if sim.port and PortLayout.blocked(car.pos, sim.pad_pos[k], CLEARANCE):
				continue
			best_d = d
			best = k
	return best


func _support_spot(team: int, rank: int, car: CarPhysics) -> Vector3:
	var own := _own_goal(team)
	var ball := sim.ball.pos
	var dir_attack := -1.0 if team == 0 else 1.0
	# sem boost: pega o boost grande mais perto do lado de trás
	if car.boost < 30.0 and not _is_kickoff():
		var best := -1
		var best_d := 30.0
		for k in sim.pad_pos.size():
			if not sim.pad_big[k] or sim.pad_timer[k] > 0.0:
				continue
			if (sim.pad_pos[k].z - ball.z) * dir_attack > 5.0:
				continue   # boost lá na frente da bola, não
			var d := _flat(car.pos, sim.pad_pos[k])
			if d < best_d:
				best_d = d
				best = k
		if best >= 0:
			return sim.pad_pos[best]
	var f := 0.45 if rank == 1 else 0.15
	var spot := own.lerp(Vector3(ball.x, 0.0, ball.z), f)
	spot.x *= 0.7
	# nunca dentro do gol
	if (spot.z - own.z) * dir_attack < 4.0:
		spot.z = own.z + dir_attack * 4.0
	return spot


func _rank(i: int) -> int:
	if _rank_tick != sim.tick:
		_compute_ranks()
	return _ranks.get(i, 0)


func _compute_ranks() -> void:
	_rank_tick = sim.tick
	_ranks.clear()
	var ball := sim.ball.pos
	var kickoff := _is_kickoff()
	for team in 2:
		var costs := []
		var dir_attack := -1.0 if team == 0 else 1.0
		for j in sim.cars.size():
			if sim.car_team[j] != team:
				continue
			var car := sim.cars[j]
			var cost: float
			if car.is_demoed:
				cost = 1e9
			elif kickoff:
				cost = _flat(car.pos, ball)
			else:
				cost = _flat(car.pos, ball) / 14.0 + absf(_angle_to(car, ball)) * 0.3
				if (car.pos.z - ball.z) * dir_attack > 1.0:
					cost += 1.5
				if _prev_attacker.get(team, -1) == j:
					cost -= 0.4
			costs.append([cost + j * 0.0001, j])
		costs.sort_custom(func(a, b): return a[0] < b[0])
		for r in costs.size():
			_ranks[costs[r][1]] = r
		if costs.size() > 0:
			_prev_attacker[team] = costs[0][1]


func _is_kickoff() -> bool:
	var b := sim.ball
	return sim.last_touch < 0 and Vector2(b.pos.x, b.pos.z).length() < 0.5 and b.vel.length() < 0.5


func _own_goal(team: int) -> Vector3:
	return Vector3(0.0, 0.0, RL.GOAL_SCORE_Z if team == 0 else -RL.GOAL_SCORE_Z)


func _opp_goal(team: int) -> Vector3:
	return Vector3(0.0, 0.0, -RL.GOAL_SCORE_Z if team == 0 else RL.GOAL_SCORE_Z)


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func _angle_to(car: CarPhysics, p: Vector3) -> float:
	var l := (p - car.pos) * car.basis
	return atan2(l.x, -l.z)
