extends MatchSim
## Corrida individual. O anfitrião determina as voltas, sorteios, colisões e acertos.
const Track := preload("res://scripts/kart_track.gd")
const HOLD_TIME := 15.0
const EFFECT_TIME := 10.0
const SECTOR := 9.0
const FINISH_GRACE := 30.0
const BOOST_DELAY := 1.5
const BOOST_PER_SECOND := 4.0
const BOX_BOOST := 8.0
const SNAPSHOT_MAGIC := 0x4b53
const SNAPSHOT_CAR_BYTES := 121
enum Item { NONE, GIANT, BANANA, BAZOOKA, GUN }
const ITEMS := ["", "GIGANTE", "BANANA", "BAZUCA", "METRALHADORA"]
const COLORS := [Color("49caff"), Color("ff9348"), Color("73ecc1"), Color("f58ebc"), Color("ffdc6c"), Color("ac97ff")]
const ITEM_COLORS := [Color("96adc8"), Color("ff7971"), Color("ffda58"), Color("ff9557"), Color("66e5d6")]

var lap_limit := 3
var track: Track
var mounts := CombatSim.new()
var slots: Array[Dictionary] = []
var boxes := PackedVector3Array()
var bananas: Array[Dictionary] = []
var bombs: Array[Dictionary] = []
var order: Array[int] = []
var finish_left := -1.0
var _bomb_id := 0
var _last_ranking := -1
var round_id := 0


func _init(id := "lider") -> void:
	track = Track.new(id)
	ball_active = false
	battle_only = true
	for at in track.box_meters:
		boxes.append(_floor_pos(track.point(at), at))


func _floor_pos(p: Vector2, hint := -1.0) -> Vector3:
	return Vector3(p.x, track.height_at(p, hint), p.y)


static func xz(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


func add_car(team: int, player_name: String = "", skin: String = "") -> int:
	var i := super.add_car(team, player_name, skin)
	mounts.add_car(skin)
	slots.append({})
	order.append(i)
	return i


func restart_match() -> void:
	round_id += 1
	state = State.COUNTDOWN
	state_timer = RL.KICKOFF_COUNTDOWN
	winner = -1
	clock = 0
	finish_left = -1
	events.clear()
	bananas.clear()
	bombs.clear()
	for i in cars.size():
		var car := cars[i]
		car.reset(track.spawn(i), 65)
		car.set_kart_jump_time(0)
		var loc := track.project(xz(car.pos))
		var progress := loc.x - track.length if loc.x > track.length * .5 else loc.x
		slots[i] = {"s":loc.x, "offset":loc.y, "meters":progress, "checkpoint":0.0,
			"laps":0, "rank":i+1, "finish":-1.0, "grass":false, "scale":1.0,
			"picked":0, "discard_held":false, "item":0, "active":false, "time":0.0, "ammo":0, "gun_wait":0.0,
			"held":false, "hit":false, "end":Vector3.ZERO, "hp":100, "shield":0.0,
			"bot":false, "slip":0.0, "wrong":0.0, "stuck":0.0, "anchor":progress, "notice":0.0,
			"gone":_gone.has(i)}
		car.is_demoed = _gone.has(i)
	_last_ranking = -1
	_rank()


func player_left(i: int) -> void:
	_gone[i] = true
	slots[i].gone = true
	cars[i].is_demoed = true
	_clear_item(slots[i])
	_rank()


func _rank() -> void:
	order.sort_custom(func(a: int, b: int) -> bool:
		var x := slots[a]
		var y := slots[b]
		if x.finish >= 0 or y.finish >= 0:
			return x.finish >= 0 and (y.finish < 0 or x.finish < y.finish)
		if x.gone != y.gone:
			return not x.gone
		return x.meters > y.meters)
	for pos in order.size():
		slots[order[pos]].rank = pos + 1
	_last_ranking = tick


func step(controls: Array, dt: float = RL.DT) -> void:
	tick += 1
	if state == State.GAME_OVER:
		return
	if state == State.COUNTDOWN:
		state_timer = maxf(0, state_timer - dt)
		if state_timer <= 0:
			state = State.PLAYING
			events.append({"type":"go"})
		return
	clock += dt
	for i in cars.size():
		var s := slots[i]
		if s.gone or s.finish >= 0:
			continue
		var car := cars[i]
		if car.is_demoed:
			car.demo_respawn_timer -= dt
			if car.demo_respawn_timer <= 0:
				_respawn(i)
			continue
		var c: CarControls = controls[i] if i < controls.size() else CarControls.new()
		s.shield = maxf(0, s.shield - dt)
		s.notice = maxf(0, s.notice - dt)
		_use_item(i, c, dt)
		drive(i, c, dt)
		_progress(i, dt)
		if s.item == Item.NONE and s.finish < 0:
			_collect(i)
	_contacts()
	_hazards(dt)
	if _last_ranking < 0 or tick - _last_ranking >= 6:
		_rank()
	if finish_left >= 0:
		finish_left = maxf(0, finish_left - dt)
		var waiting := false
		for s in slots:
			if not s.gone and s.finish < 0:
				waiting = true
		if not waiting or finish_left <= 0:
			state = State.GAME_OVER
			_rank()
			events.append({"type":"end"})


func drive(i: int, c: CarControls, dt: float) -> void:
	var car := cars[i]
	var s := slots[i]
	var start := xz(car.pos)
	s.grass = not track.is_road(start, s.s)
	if s.slip > 0:
		# Um toque durante o giro não fica pendente até a recuperação.
		car.last_controls.jump = c.jump
		car.vel *= exp(-1.8 * dt)
		if car.has_jumped:
			car.set_kart_jump_time(car.jump_time + dt)
		car.pos += car.vel * dt
		car.basis = Basis(Vector3.UP, TAU * minf(s.slip, dt) / .92) * car.basis
		car.is_boosting = false
		car.ang_vel = Vector3.ZERO
		s.slip = maxf(0, s.slip - dt)
	else:
		car.step_kart(c, dt, s.grass)
		# Com o tanque vazio, manter o botão apertado não pode gerar pulsos de turbo.
		if c.boost or s.grass:
			car.time_since_boosted = 0.0
		elif not car.is_boosting and car.time_since_boosted > BOOST_DELAY:
			car.boost = minf(100, car.boost + dt * BOOST_PER_SECOND)
	var p := xz(car.pos)
	var loc := track.project(p, s.s)
	var max_lateral := INF if track.stadium else track.half_width(loc.x) + 3.0
	if track.is_blocked(p, s.s) or absf(loc.y) > max_lateral:
		var forward := track.tangent(s.s)
		var normal := Vector2(-forward.y, forward.x) * -signf(loc.y)
		var velocity := xz(car.vel)
		if track.stadium:
			# Deslize pela borda real sem frear a cada contato lateral.
			normal = track.wall_normal(p, s.s)
			velocity -= normal * minf(velocity.dot(normal), 0.0)
			p = start + velocity * dt
			for _n in 3:
				if not track.is_blocked(p, s.s):
					break
				p += normal * .06
		else:
			var inward := velocity.dot(normal)
			if inward < 0:
				velocity -= normal * (1.22 * inward)
			velocity *= .88
			p = start + velocity * dt + normal * .038
			if track.is_blocked(p, s.s) or absf(loc.y) > max_lateral:
				p = start + normal * .04
				velocity *= .55
		if track.is_blocked(p, s.s):
			p = start
			if not track.stadium:
				velocity = Vector2.ZERO
		car.vel = Vector3(velocity.x, car.vel.y, velocity.y)
		loc = track.project(p, s.s)
	car.pos = _floor_pos(p, s.s) + Vector3.UP * (RL.CAR_SPAWN_REST_Z + car.kart_height)
	# Na parte interna de um cotovelo a linha central mais próxima pode
	# mudar vários metros entre dois pontos vizinhos da areia. Limite só
	# o avanço ao longo do circuito, sem mudar a trajetória física.
	var travel := p.distance_to(start)
	var limit := clampf(3.0 * travel, .08, 1.4)
	var ds := wrapf(loc.x - float(s.s), -track.length * .5, track.length * .5)
	s.s = fposmod(float(s.s) + clampf(ds, -limit, limit), track.length)
	s.offset = loc.y
	s.grass = not track.is_road(p, s.s)


func _progress(i: int, dt: float) -> void:
	var s := slots[i]
	var car := cars[i]
	var delta := wrapf(float(s.s) - float(s.meters), -track.length * .5, track.length * .5)
	# A margem também faz parte do trajeto. Sair do asfalto só reduz a
	# tração. Uma leitura inválida nunca move o carro ou reinicia a câmera.
	if absf(delta) > 2.2:
		s.s = fposmod(s.meters, track.length)
		return
	s.meters += delta
	if s.meters >= s.checkpoint + SECTOR:
		s.checkpoint += SECTOR
	var ahead := xz(car.forward()).dot(track.tangent(s.s))
	s.wrong = minf(s.wrong + dt, 4.0) if ahead < -.4 and s.slip <= 0 else 0.0
	if s.bot:
		if s.meters >= s.anchor + 1.0:
			s.anchor = s.meters
			s.stuck = 0.0
		elif absf(car.last_controls.throttle) > .3 or car.is_boosting:
			s.stuck += dt
		if s.stuck > 3.5 or s.wrong >= 4.0:
			_respawn(i)
			return
	var line: float = (s.laps + 1) * track.length
	if s.meters >= line and s.checkpoint >= line - SECTOR * 1.5 and delta > 0.0 and not s.grass:
		s.laps += 1
		s.notice = 1.5
		events.append({"type":"lap", "i":i})
		s.picked = 0
		if s.laps >= lap_limit:
			s.finish = clock
			_clear_item(s)
			car.vel = Vector3.ZERO
			car.is_boosting = false
			if winner < 0:
				winner = i
				finish_left = FINISH_GRACE
			_rank()


func _respawn(i: int) -> void:
	var s := slots[i]
	var car := cars[i]
	var at := minf(s.meters, s.checkpoint + SECTOR - .15)
	var hint := fposmod(at, track.length)
	var f := track.tangent(at)
	var p := track.point(at)
	for lateral in [0.0, 1.1, -1.1, 1.7, -1.7]:
		var test := track.point(at, lateral)
		if track.is_blocked(test, hint) or not track.is_road(test, hint):
			continue
		var free := true
		for other in cars:
			if other != car and not other.is_demoed and xz(other.pos).distance_squared_to(test) < 1.4:
				free = false
		if free:
			p = test
			break
	var xf := Transform3D(Basis.looking_at(Vector3(f.x, 0, f.y)), _floor_pos(p, hint) + Vector3.UP * RL.CAR_SPAWN_REST_Z)
	car.reset(xf, maxf(car.boost, 25))
	car.set_kart_jump_time(0)
	s.meters = at
	s.s = fposmod(at, track.length)
	s.anchor = at
	s.slip = 0.0
	s.stuck = 0.0
	s.wrong = 0.0
	s.hp = 100
	s.shield = 1.8
	events.append({"type":"respawn", "i":i})


func _collect(i: int) -> void:
	var s := slots[i]
	# Cada piloto recebe uma chance por caixa por volta. Parar ou dar ré
	# sobre uma caixa usada não permite sortear outro item.
	for k in boxes.size():
		if (s.picked & (1 << k)) != 0 or absf(float(s.s) - track.box_meters[k]) > 2.0:
			continue
		if cars[i].pos.distance_squared_to(boxes[k]) > 1.35 * 1.35:
			continue
		s.picked |= 1 << k
		s.item = rng.randi_range(Item.GIANT, Item.GUN)
		s.active = false
		s.time = HOLD_TIME
		s.ammo = 2 if s.item == Item.BAZOOKA else 1
		s.gun_wait = 0.0
		s.hit = false
		s.held = true
		cars[i].boost = minf(100, cars[i].boost + BOX_BOOST)
		events.append({"type":"box", "i":i})
		return


func _clear_item(s: Dictionary) -> void:
	s.item = Item.NONE
	s.time = 0.0
	s.ammo = 0
	s.active = false
	s.gun_wait = 0.0
	s.hit = false


func _use_item(i: int, c: CarControls, dt: float) -> void:
	var s := slots[i]
	var car := cars[i]
	var pressed := c.gun or c.bazooka
	var tap: bool = pressed and not s.held
	s.held = pressed
	if c.discard and not s.discard_held and s.item != Item.NONE:
		_clear_item(s)
		events.append({"type":"discard", "i":i})
	s.discard_held = c.discard
	if s.item != Item.NONE:
		s.time = maxf(0, s.time - dt)
		s.gun_wait = maxf(0, s.gun_wait - dt)
		if s.time < .00001:
			_clear_item(s)
	if tap and s.item != Item.NONE and not s.active and s.slip <= 0:
		s.active = true
		s.time = EFFECT_TIME
		events.append({"type":"activate", "i":i})
	var giant: bool = s.active and s.item == Item.GIANT
	s.scale = move_toward(s.scale, 3.0 if giant else 1.0, dt * 6.5)
	if not s.active or s.slip > 0:
		return
	match s.item:
		Item.BANANA:
			var p := xz(car.pos - car.forward() * 1.15)
			if track.is_blocked(p, s.s):
				p = xz(car.pos)
			bananas.append({"pos":_floor_pos(p, s.s), "ttl":EFFECT_TIME, "owner":i})
			_clear_item(s)
		Item.BAZOOKA:
			if tap and s.gun_wait <= 0:
				s.gun_wait = .5
				var p := car.pos + car.basis * (mounts.slots[i].launcher + CombatSim.LAUNCHER_TIP)
				_bomb_id += 1
				bombs.append({"pos":p, "dir":_aim(i, p, 34), "ttl":1.65, "s":s.s, "owner":i, "id":_bomb_id})
				events.append({"type":"bazooka","i":i})
				s.ammo -= 1
				if s.ammo <= 0:
					_clear_item(s)
		Item.GUN:
			if pressed and s.gun_wait <= 0:
				s.gun_wait = .12
				var p := car.pos + car.basis * (mounts.slots[i].gun + CombatSim.GUN_TIP)
				var dir := _aim(i, p, 29)
				s.hit = false
				var hint: float = s.s
				for n in range(1, 59):
					var point := p + dir * (n * .5)
					if track.stadium:
						hint = track.project(xz(point), hint).x
						point.y = track.height_at(xz(point), hint) + .42
					s.end = point
					if track.is_blocked(xz(point), hint):
						break
					var victim := _at_point(i, point)
					if victim >= 0:
						s.hit = true
						_damage(victim, i, 13)
						break

func _targetable(i: int) -> bool:
	return not cars[i].is_demoed and slots[i].finish < 0 and not slots[i].gone


func _aim(i: int, p: Vector3, reach: float) -> Vector3:
	var forward := cars[i].forward()
	var aim := forward
	for j in cars.size():
		if i == j or not _targetable(j):
			continue
		var to := cars[j].pos - p
		to.y = 0
		var d := to.length()
		if track.stadium:
			var along := wrapf(float(slots[j].s) - float(slots[i].s), -track.length * .5, track.length * .5)
			if absf(along) > d + 12.0:
				continue
		if d < reach and forward.dot(to.normalized()) >= .98:
			aim = to.normalized()
			reach = d
	return aim


func _at_point(owner: int, p: Vector3) -> int:
	for i in cars.size():
		if i == owner or not _targetable(i):
			continue
		if absf(cars[i].pos.y - p.y) > 1.7:
			continue
		if xz(cars[i].pos).distance_to(xz(p)) < .68 * slots[i].scale:
			return i
	return -1


func _damage(i: int, attacker: int, damage: int) -> void:
	var s := slots[i]
	if not _targetable(i) or s.shield > 0:
		return
	s.hp = maxi(0, s.hp - damage)
	if s.hp > 0:
		cars[i].vel *= .93
		return
	var car := cars[i]
	events.append({"type":"demo","i":i,"attacker":attacker,"pos":car.pos})
	car.is_demoed = true
	car.is_boosting = false
	car.demo_respawn_timer = 1.8
	car.vel = Vector3.ZERO
	s.scale = 1.0
	_clear_item(s)


func _hazards(dt: float) -> void:
	for k in range(bananas.size()-1,-1,-1):
		var b := bananas[k]
		b.ttl -= dt
		for i in cars.size():
			if not _targetable(i) or (i == b.owner and b.ttl > EFFECT_TIME - .65):
				continue
			if cars[i].kart_height > .22 or absf(cars[i].pos.y - b.pos.y) > 1.7:
				continue
			if xz(cars[i].pos).distance_to(xz(b.pos)) < .78 * slots[i].scale:
				if slots[i].shield <= 0 and slots[i].scale < 1.5:
					slots[i].slip = .92
					events.append({"type":"slip","i":i})
				b.ttl = 0
				break
		if b.ttl <= 0:
			bananas.remove_at(k)
	for k in range(bombs.size()-1,-1,-1):
		var b := bombs[k]
		b.ttl -= dt
		var p: Vector3 = b.pos + b.dir * 39.0 * dt
		var hint := -1.0
		if track.stadium:
			hint = track.project(xz(p), b.get("s", slots[b.owner].s)).x
			b.s = hint
		p.y = lerpf(p.y, track.height_at(xz(p), hint) + .36, .65 if track.stadium else .22)
		b.pos = p
		if b.ttl > 0 and not track.is_blocked(xz(p), hint) and _at_point(b.owner, p) < 0:
			continue
		events.append({"type":"blast","pos":p})
		for i in cars.size():
			if i != b.owner and cars[i].pos.distance_squared_to(p) <= 2.6 * 2.6:
				_damage(i, b.owner, 100)
		bombs.remove_at(k)


func _contacts() -> void:
	for a in cars.size():
		if not _targetable(a):
			continue
		for b in range(a + 1, cars.size()):
			if not _targetable(b) or not _targetable(a):
				continue
			var p := xz(cars[b].pos) - xz(cars[a].pos)
			var dist := p.length()
			var radius: float = .535 * (slots[a].scale + slots[b].scale)
			if dist >= radius or absf(cars[a].pos.y - cars[b].pos.y) > 1.7:
				continue
			if cars[a].kart_height > cars[b].kart_height + .75 * slots[b].scale \
					or cars[b].kart_height > cars[a].kart_height + .75 * slots[a].scale:
				continue
			if absf(slots[a].scale - slots[b].scale) > 1.0:
				var big := a if slots[a].scale > slots[b].scale else b
				_damage(a+b-big, big, 100)
				continue
			var n := Vector3(p.x,0,p.y) / dist if dist > .001 else Vector3.RIGHT
			var closing := (cars[a].vel - cars[b].vel).dot(n)
			var impulse := n * maxf(0, closing * .62)
			var correction := n * (radius - dist) * .5
			cars[a].vel -= impulse
			cars[b].vel += impulse
			if not track.is_blocked(xz(cars[a].pos - correction), slots[a].s):
				cars[a].pos -= correction
			if not track.is_blocked(xz(cars[b].pos + correction), slots[b].s):
				cars[b].pos += correction


## Os bots miram à frente na linha central, freiam antes dos cotovelos e usam
## os mesmos comandos e colisões dos humanos.
func bot_controls(i: int, level: int) -> CarControls:
	var c := CarControls.new()
	if state != State.PLAYING or not _targetable(i):
		return c
	var car := cars[i]
	var s := slots[i]
	s.bot = true
	var speed := car.vel.length()
	var f := xz(car.forward())
	var ahead := clampf(1.8 + speed * .32, 2.2, 6.8)
	var dir := (track.point(s.s + ahead) - xz(car.pos)).normalized()
	var error := f.angle_to(dir)
	c.steer = clampf(error * 2.45, -1, 1)
	var turn := absf(track.tangent(s.s).angle_to(track.tangent(s.s + 4.5 + speed * .53)))
	var desired := lerpf(10.2 + level * 2.4, 5.9 + level * .8, smoothstep(.10, 1.4, turn))
	if absf(error) > .68:
		desired = minf(desired, 7)
	c.throttle = clampf((desired - speed) * .65, -1, 1)
	var ready := car.is_boosting or car.boost >= 18.0
	c.boost = ready and level > 0 and speed < desired and turn < .22 and absf(error) < .13 and not s.grass
	c.handbrake = absf(error) > 1.15 and speed > 8.5
	if s.item != Item.NONE:
		if s.active:
			c.gun = s.item == Item.GUN or (s.item == Item.BAZOOKA and s.gun_wait <= 0 and tick % 26 == 0)
		elif s.time < HOLD_TIME - 1.2 and tick % 12 == i:
			c.gun = s.item in [Item.BANANA, Item.GIANT] or s.time < 2.0
			for j in cars.size():
				if j != i and _targetable(j) and car.pos.distance_to(cars[j].pos) < 27 and (cars[j].pos - car.pos).normalized().dot(car.forward()) > .96:
					c.gun = true
	return c


# Atualizações da corrida. Só o servidor resolve itens e classificação.
# Estados transitórios têm limites pequenos para o pacote caber na rede local.
func write_snapshot(buf: StreamPeerBuffer) -> void:
	buf.put_u16(SNAPSHOT_MAGIC)
	buf.put_u32(tick)
	buf.put_u16(round_id)
	buf.put_u8(state)
	buf.put_u8(lap_limit)
	buf.put_8(winner)
	buf.put_float(clock)
	buf.put_float(state_timer)
	buf.put_float(finish_left)
	for i in cars.size():
		var car := cars[i]
		var s := slots[i]
		for v: float in [car.pos.x, car.pos.y, car.pos.z, car.basis.get_euler().y,
				car.vel.x, car.vel.z, car.jump_time, car.ang_vel.y, car.boost, car.boosting_time, car.time_since_boosted, car.demo_respawn_timer,
				car.w_spin[0], car.w_steer[0], car.handbrake_val, s.meters, s.finish, s.time,
				s.scale, s.shield, s.slip, s.wrong, s.notice, s.gun_wait, s.end.x, s.end.y, s.end.z]:
			buf.put_float(v)
		buf.put_u8((1 if car.is_boosting else 0) | (2 if car.is_demoed else 0)
				| (4 if s.active else 0) | (8 if s.grass else 0) | (16 if s.gone else 0) | (32 if s.hit else 0))
		buf.put_u8(s.hp)
		buf.put_u8(s.item)
		buf.put_u8(s.ammo)
		buf.put_u8(s.laps)
		buf.put_u8(s.rank)
		buf.put_u8(s.picked)
		car.last_controls.write(buf)
	buf.put_u8(bananas.size())
	for b in bananas:
		_put_vector(buf, b.pos)
		buf.put_float(b.ttl)
		buf.put_u8(b.owner)
	buf.put_u8(bombs.size())
	for b in bombs:
		_put_vector(buf, b.pos)
		_put_vector(buf, b.dir)
		buf.put_u16(b.id)
		buf.put_u8(b.owner)


static func _put_vector(buf: StreamPeerBuffer, p: Vector3) -> void:
	buf.put_float(p.x)
	buf.put_float(p.y)
	buf.put_float(p.z)


static func _get_vector(buf: StreamPeerBuffer) -> Vector3:
	return Vector3(buf.get_float(), buf.get_float(), buf.get_float())


func read_snapshot(buf: StreamPeerBuffer) -> void:
	if buf.get_available_bytes() < 25 + SNAPSHOT_CAR_BYTES * cars.size() or buf.get_u16() != SNAPSHOT_MAGIC:
		return
	var received := buf.get_u32()
	if received <= tick:
		return
	tick = received
	round_id = buf.get_u16()
	state = buf.get_u8() as State
	lap_limit = buf.get_u8()
	winner = buf.get_8()
	clock = buf.get_float()
	state_timer = buf.get_float()
	finish_left = buf.get_float()
	for i in cars.size():
		var car := cars[i]
		var s := slots[i]
		car.pos = _get_vector(buf)
		car.basis = Basis(Vector3.UP, buf.get_float())
		car.vel = Vector3(buf.get_float(), 0, buf.get_float())
		var jump_time := buf.get_float()
		car.ang_vel = Vector3.UP * buf.get_float()
		car.boost = buf.get_float()
		car.boosting_time = buf.get_float()
		car.time_since_boosted = buf.get_float()
		car.demo_respawn_timer = buf.get_float()
		car.w_spin.fill(buf.get_float())
		car.w_steer[0] = buf.get_float()
		car.w_steer[1] = car.w_steer[0]
		car.handbrake_val = buf.get_float()
		s.meters = buf.get_float()
		s.s = fposmod(s.meters, track.length)
		s.finish = buf.get_float()
		s.time = buf.get_float()
		s.scale = buf.get_float()
		s.shield = buf.get_float()
		s.slip = buf.get_float()
		s.wrong = buf.get_float()
		s.notice = buf.get_float()
		s.gun_wait = buf.get_float()
		s.end = _get_vector(buf)
		var flags := buf.get_u8()
		car.is_boosting = flags & 1 != 0
		car.is_demoed = flags & 2 != 0
		s.active = flags & 4 != 0
		s.grass = flags & 8 != 0
		s.gone = flags & 16 != 0
		s.hit = flags & 32 != 0
		s.hp = buf.get_u8()
		s.item = buf.get_u8()
		s.ammo = buf.get_u8()
		s.laps = buf.get_u8()
		s.rank = buf.get_u8()
		s.picked = buf.get_u8()
		order[s.rank-1] = i
		car.last_controls = CarControls.read(buf)
		car.w_contact.fill(true)
		car._update_wheels(car.last_controls, 0, 4, car.vel.dot(car.forward()), true)
		car.set_kart_jump_time(jump_time)
	bananas.clear()
	for k in buf.get_u8():
		bananas.append({"pos":_get_vector(buf), "ttl":buf.get_float(), "owner":buf.get_u8()})
	bombs.clear()
	for k in buf.get_u8():
		bombs.append({"pos":_get_vector(buf), "dir":_get_vector(buf), "id":buf.get_u16(), "owner":buf.get_u8()})
