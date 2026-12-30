extends RefCounted
## Rixa dos Pilotos. O host mantém a simulação em metros, com +Y para cima.
## Os mesmos comandos alimentam teclado, controles, rede e bots.

const LEFT := 1
const RIGHT := 2
const UP := 4
const DOWN := 8
const JUMP := 16
const ATTACK := 32
const SPECIAL := 64
const GUARD := 128
const GRAB := 256

const SWORD := 0
const HAMMER := 1
const BOMB := 2
const BOOST := 3
const RAY := 4
const ITEM_NAMES := ["Espada", "Martelo", "Bomba", "Lata de boost", "Raio"]
const SPECIAL_NAMES := ["Raio de luz", "Laço", "Pisão", "Chute"]
const PLATFORMS := [
	Vector3(0, 0, 8.5), Vector3(-5, 2.6, 2.25), Vector3(5, 2.6, 2.25), Vector3(0, 4.8, 2.1)
]
# Corte do modelo em Z = 0, no plano dos pilotos. Cada segmento contém
# (x inicial, altura inicial, x final, altura final). Os desníveis pequenos
# das escadas são rampas contínuas para manter os pés em contato.
const TEMPLE_PLATFORMS := [
	# Pátio esquerdo, ponte, escadas e terraço.
	Vector4(-11.99, .28, -11, .28), Vector4(-11, .28, -10.77, .53),
	Vector4(-10.77, .53, -9.5, .53), Vector4(-9.5, .53, -9.27, .28),
	Vector4(-9.27, .28, -8.41, .28), Vector4(-8.41, .28, -8.21, .79),
	Vector4(-8.21, .79, -7.4, .79), Vector4(-7.4, .79, -7.23, .43),
	Vector4(-7.23, .43, -5.82, .43), Vector4(-5.82, .43, -5.32, .82),
	Vector4(-5.32, .82, -4.65, .82), Vector4(-4.65, .82, -4.21, 1.2),
	Vector4(-4.21, 1.2, -1.2, 1.2), Vector4(-1.2, 1.2, -.03, 1.3),
	# Plataformas suspensas à esquerda.
	Vector4(-11.02, 2.42, -10.58, 2.61), Vector4(-10.58, 2.61, -9.69, 2.61),
	Vector4(-9.69, 2.61, -9.25, 2.42), Vector4(-4.28, 3.66, -.27, 3.66),
	# Rampa central, ruínas e pátio direito.
	Vector4(-1.11, -2.55, .11, -2.18), Vector4(.11, -2.18, .98, -1.23),
	Vector4(.98, -1.23, 2.35, -.44), Vector4(2.35, -.44, 3.87, -.34),
	Vector4(3.87, -.34, 5.81, .11), Vector4(5.81, -.37, 7.1, -.44),
	Vector4(7.1, -.44, 12.04, -.26), Vector4(2.61, 1.25, 3.48, 1.23),
	Vector4(5.81, 1.91, 7.8, 1.48), Vector4(9.02, 2.5, 10.51, 2.5),
	Vector4(9.02, 4.92, 10.51, 4.92),
	# Acesso sob a ponte, caverna e ilha inferior.
	Vector4(-8.33, -1.43, -6.76, -1.43), Vector4(-7.14, -4.73, -3.79, -4.73),
	Vector4(-3.79, -4.73, -2.61, -4.61), Vector4(-2.61, -4.61, -.77, -5.37),
	Vector4(-.77, -5.37, .49, -6.01), Vector4(1.48, -7.66, 3.25, -7.66),
	# Piso sob o bloco inclinado, acessível vindo pela direita.
	Vector4(3.87, -.34, 5.81, -.37)
]
# Abscissa e índice do piso em TEMPLE_PLATFORMS.
const TEMPLE_SPAWNS := [Vector2(-3.05,12), Vector2(3.05,25), Vector2(-6.68,8),
	Vector2(6.72,26), Vector2(-10,15), Vector2(9.8,27)]
const TEMPLE_DROPS := [2, 8, 12, 13, 17, 18, 20, 21, 22, 24, 26, 27, 28, 30]
const TEMPLE_LIMIT_X := 16.8
const TEMPLE_FLOOR_Y := -11.6
const TEMPLE_CEILING_Y := 13.0
const SPAWNS := [-4.8, 4.8, -1.65, 1.65, -7.3, 7.3]
const DURATION := 180.0
const GRAVITY := 32.0
const STOCKS := 3
const LIMIT_X := 14.8
const FLOOR_Y := -5.8
const CEILING_Y := 12.6
const EPS := .00001
const ACTIONS := ["idle", "run", "jump", "fall", "attack", "special", "guard", "dodge", "grab", "throw", "hit", "out"]
const FIGHTER_SIZE := 20
const ITEM_SIZE := 7
const TIMERS := ["lock", "cooldown", "boost", "invuln", "buffer", "grace", "drop", "dodge_cd", "credit"]

var fighters: Array = []
var items: Array = []
var events: Array = []
var temple := false
var difficulty := 1
var remaining := DURATION
var overtime := false
var winner := -1
var _rng := RandomNumberGenerator.new()
var _drop_in := 0.0
var _drop_count := 0
var _brains: Array = []
var _contacts: Array = []


func _height(p: Vector4, x: float) -> float:
	return lerpf(p.y, p.w, clampf((x-p.x)/(p.z-p.x), 0., 1.))


func _start(i: int) -> Vector2:
	if not temple:
		return Vector2(SPAWNS[i], 0.)
	var spawn: Vector2 = TEMPLE_SPAWNS[i]
	return Vector2(spawn.x, _height(TEMPLE_PLATFORMS[int(spawn.y)], spawn.x))


func _can_drop(f: Dictionary) -> bool:
	if not temple:
		return f.floor > 0
	# Com baixo + pulo só atravesse o piso se houver outro logo abaixo.
	var pos: Vector2 = f.pos
	for p in TEMPLE_PLATFORMS:
		if p.x <= pos.x and pos.x <= p.z and _height(p, pos.x) < pos.y - .65:
			return true
	return false


func _landing(pos: Vector2, dest: Vector2, walking: bool, dropping: bool) -> int:
	if not temple:
		for k in PLATFORMS.size():
			var p: Vector3 = PLATFORMS[k]
			if (k == 0 or not dropping) and absf(dest.x-p.x) <= p.z and pos.y >= p.y-EPS and dest.y <= p.y:
				return k
		return -1
	if dropping:
		return -1
	var highest := -INF
	var floor_index := -1
	for k in TEMPLE_PLATFORMS.size():
		var p: Vector4 = TEMPLE_PLATFORMS[k]
		if dest.x < p.x or dest.x > p.z:
			continue
		var y := _height(p, dest.x)
		# Enquanto anda, acompanhe a inclinação nos dois sentidos. No ar,
		# exija cruzar a superfície de cima para baixo, inclusive nas rampas.
		var follow := walking and absf(y-pos.y) <= absf(dest.x-pos.x)*2.56 + EPS
		if y > highest and (follow or (pos.y >= _height(p, pos.x)-EPS and dest.y <= y)):
			highest = y
			floor_index = k
	return floor_index


func _outside(pos: Vector2) -> bool:
	if temple:
		return absf(pos.x) > TEMPLE_LIMIT_X or pos.y < TEMPLE_FLOOR_Y or pos.y > TEMPLE_CEILING_Y
	return absf(pos.x) > LIMIT_X or pos.y < FLOOR_Y or pos.y > CEILING_Y


func setup(ids: Array, seed_value: int) -> void:
	fighters.clear()
	items.clear()
	events.clear()
	_brains.clear()
	_contacts.clear()
	_rng.seed = seed_value
	winner = -1
	remaining = DURATION
	overtime = false
	_drop_count = 0
	_drop_in = 2.25
	for i in mini(ids.size(), SPAWNS.size()):
		var f := {
			"id": clampi(int(ids[i]), 0, 3), "lives": STOCKS,
			"respawn": 0.0, "kos": 0, "last": -1, "credit": 0.0,
			"damage": 0.0, "item": -1, "uses": 0, "boost": 0.0,
			"guard": 1.0, "invuln": 0.0, "cooldown": 0.0,
			"pos": _start(i), "vel": Vector2.ZERO, "face": 1 if SPAWNS[i] < 0 else -1,
			"grounded": true, "floor": int(TEMPLE_SPAWNS[i].y) if temple else 0, "jumps": 2, "recovered": false,
			"action": "idle", "age": 0.0, "aim": 0, "lock": 0.0, "prev": 0,
			"hit_mask": 0, "triggered": false, "dodge_cd": 0.0,
			"buffer": 0.0, "grace": .09, "drop": 0.0, "weapon": -1
		}
		fighters.append(f)
		_brains.append({"wait": _rng.randf_range(.08, .34), "keys": 0})


func _event(kind: String, pos: Vector2, i: int) -> void:
	events.append({"type": kind, "pos": pos, "i": i})


func _active(f: Dictionary) -> bool:
	return f.lives > 0 and f.respawn <= 0.0


func _begin(f: Dictionary, action: String, duration := 0.0) -> void:
	if f.action != action or duration > 0.0:
		f.action = action
		f.age = 0.0
	f.lock = duration
	f.hit_mask = 0
	f.triggered = false


func _spawn(i: int) -> void:
	var f: Dictionary = fighters[i]
	f.pos = Vector2(TEMPLE_SPAWNS[i].x, 7.2) if temple else Vector2(SPAWNS[i] * .66, 6.7)
	f.vel = Vector2.ZERO
	f.face = 1 if f.pos.x < 0 else -1
	f.damage = 0.0
	f.guard = 1.0
	f.invuln = 2.1
	f.cooldown = 0.0
	f.dodge_cd = 0.0
	f.boost = 0.0
	f.drop = 0.0
	f.buffer = 0.0
	f.grace = 0.0
	f.prev = 0
	f.aim = 0
	f.last = -1
	f.credit = 0.0
	f.grounded = false
	f.floor = -1
	f.jumps = 1
	f.recovered = false
	_begin(f, "fall")
	_event("spawn", f.pos, i)


func _fall(i: int) -> void:
	var f: Dictionary = fighters[i]
	if f.credit > 0.0 and f.last >= 0 and f.last != i:
		fighters[f.last].kos += 1
	f.lives -= 1
	f.respawn = 1.25 if f.lives > 0 else 0.0
	f.item = -1
	f.uses = 0
	f.vel = Vector2.ZERO
	_begin(f, "out")
	_event("ko", f.pos, i)


func step(inputs: Array, dt: float) -> void:
	events.clear()
	if winner != -1 or fighters.size() < 2 or dt <= 0.0:
		return
	remaining = maxf(0.0, remaining - dt)
	_drop_in -= dt
	if _drop_in <= 0.0:
		_spawn_item()
	for i in fighters.size():
		var f: Dictionary = fighters[i]
		if f.lives <= 0:
			continue
		if f.respawn > 0.0:
			f.respawn = maxf(0.0, f.respawn - dt)
			if f.respawn == 0.0:
				_spawn(i)
			continue
		var keys := int(inputs[i]) if i < inputs.size() else 0
		if keys == -1:
			keys = _bot(i, dt)
		_move(i, f, keys & 511, dt)

	# Registrar ambos os golpes antes de aplicar o atordoamento permite trocas
	# simultâneas, inclusive se o jogador que atacou foi atingido no mesmo tick.
	_contacts.clear()
	for i in fighters.size():
		var f: Dictionary = fighters[i]
		if _active(f) and f.action in ["attack", "special", "grab", "throw"]:
			_swing(i, f)
	for strike in _contacts:
		_hit(strike[0], strike[1], strike[2], strike[3], strike[4], strike[5], strike[6])
	_update_items(dt)
	for i in fighters.size():
		var f: Dictionary = fighters[i]
		if _active(f) and _outside(f.pos):
			_fall(i)
	_result()


func _move(i: int, f: Dictionary, keys: int, dt: float) -> void:
	var pressed: int = keys & ~int(f.prev)
	f.prev = keys
	f.age += dt
	for timer in TIMERS:
		f[timer] = maxf(0.0, f[timer] - dt)
	var direction := int(bool(keys & RIGHT)) - int(bool(keys & LEFT))
	var aim := int(bool(keys & UP)) - int(bool(keys & DOWN))
	if pressed & JUMP:
		f.buffer = .115
	if f.grounded:
		f.grace = .085
	if f.lock <= EPS:
		if direction != 0:
			f.face = direction
		f.aim = aim
		if f.buffer > 0.0 and aim == -1 and f.grounded and _can_drop(f):
			f.drop = .14
			f.buffer = 0.0
			f.grace = 0.0
			f.grounded = false
			f.vel.y = -4.6
			f.pos.y -= .035
			f.jumps = 1
		elif f.buffer > 0.0 and f.jumps > 0:
			var first: bool = f.grounded or f.grace > 0.0
			f.jumps = 1 if first else 0
			f.grounded = false
			f.grace = 0.0
			f.buffer = 0.0
			f.vel.y = 14.6 if first else 13.4
			_event("jump", f.pos, i)
		if keys & GUARD and f.guard > (.015 if f.action == "guard" else .16):
			if direction != 0 and f.dodge_cd <= 0.0 and pressed & (LEFT | RIGHT | GUARD):
				_begin(f, "dodge", .27)
				f.dodge_cd = .83
				f.guard = maxf(0.0, f.guard - .18)
				f.invuln = maxf(.19, f.invuln)
				f.vel.x = direction * 12.6
			else:
				_begin(f, "guard")
				f.guard = maxf(0.0, f.guard - dt * .26)
		elif pressed & SPECIAL and f.cooldown <= 0.0 and (aim != 1 or not f.recovered):
			_begin(f, "special", .5)
			f.cooldown = 1.55
			f.invuln = 0.0
			if aim == 1:
				f.vel.y = 17.7
				f.grounded = false
				f.grace = 0.0
				f.recovered = true
				f.jumps = 0
			elif f.id == 3:
				f.vel.x = f.face * 15.0
			elif f.id == 2 and not f.grounded:
				f.vel.y = -15.0
			_event("special", f.pos, i)
		elif pressed & GRAB or keys & ATTACK:
			f.invuln = 0.0
			f.weapon = f.item
			if f.item == -1 and _take(i, f):
				_begin(f, "idle", .18)
			elif f.item == BOMB or (pressed & GRAB and f.item >= 0):
				_begin(f, "throw", .32)
			elif pressed & GRAB:
				_begin(f, "grab", .37)
			else:
				_begin(f, "attack", .52 if f.item == HAMMER else (.39 if f.item == SWORD else .31))
		else:
			var air_pose := "jump" if f.vel.y > 0 else "fall"
			var land_pose := "run" if direction else "idle"
			_begin(f, land_pose if f.grounded else air_pose)
	if f.action != "guard" and f.dodge_cd <= .36:
		f.guard = minf(1.0, f.guard + dt * .22)
	var pos: Vector2 = f.pos
	var vel: Vector2 = f.vel
	var dash: bool = f.action == "special" and f.id == 3 and f.aim != 1 and f.age < .23
	if f.action == "hit":
		# Permite corrigir um pouco a trajetória depois do impacto.
		vel.x = move_toward(vel.x, direction*5.0, dt*4.0)
	elif not dash and f.action != "dodge":
		var speed := (9.6 if f.boost > 0.0 else 7.4)
		if f.action == "guard":
			speed = 1.7
		elif f.lock > 0.0:
			speed *= .35 if f.grounded else .73
		vel.x = move_toward(vel.x, direction*speed, dt*(54.0 if f.grounded else 23.0))
	if keys & DOWN and vel.y < 0.0 and not f.grounded and f.action != "hit":
		vel.y = minf(-14.0, vel.y)
	vel.y = maxf(-24.0, vel.y - GRAVITY * dt)
	var dest := pos + vel * dt
	var walking: bool = f.grounded
	f.grounded = false
	f.floor = -1
	# O tablado principal tem base e laterais. As passarelas aceitam travessia por baixo.
	var edge: float = PLATFORMS[0].z
	if not temple and absf(dest.x) < edge and dest.y < -.02 and dest.y+1.56 > -.66:
		if pos.y+1.56 <= -.66:
			dest.y = -2.22
			vel.y = minf(vel.y, 0.)
		elif absf(pos.x) >= edge and pos.y < -.02:
			dest.x = signf(pos.x)*(edge+.004)
			vel.x = 0.0
	if vel.y <= 0.0:
		f.floor = _landing(pos, dest, walking, f.drop > 0.0)
		if f.floor >= 0:
			f.grounded = true
			f.jumps = 2
			f.recovered = false
			dest.y = _height(TEMPLE_PLATFORMS[f.floor], dest.x) if temple else PLATFORMS[f.floor].y
			vel.y = 0.0
	if not f.grounded and f.grace <= EPS:
		f.jumps = mini(f.jumps, 1)
	f.pos = dest
	f.vel = vel


func _swing(i: int, f: Dictionary) -> void:
	var special: bool = f.action == "special"
	var grab: bool = f.action == "grab"
	var weapon: int = f.weapon if f.action == "attack" else -1
	var start := .13 if special else (.175 if weapon == HAMMER else .075)
	if f.age < start or f.age > start + (.165 if special or weapon == HAMMER else .105):
		return
	if not f.triggered:
		f.triggered = true
		if f.action == "throw":
			var speed := 13.0 if f.item == BOMB else 17.5
			var velocity := Vector2(f.face*speed, 3.8)
			if f.aim == 1:
				velocity = Vector2(f.face*5., 15.)
			elif f.aim == -1:
				velocity = Vector2(f.face*6., -12.)
			_launch(i, f.item, velocity)
			f.item = -1
			f.uses = 0
		elif special and f.id == 0 and f.aim != 1:
			_launch(i, RAY, Vector2(f.face*23., 0))
		elif special and f.id == 2 and f.aim != 1:
			_event("blast", f.pos, i)
		elif weapon != -1:
			f.uses -= 1
			if f.uses <= 0:
				f.item = -1
	if f.action == "throw" or (special and f.id == 0 and f.aim != 1):
		return

	var damage := 7.5
	var reach := 1.84
	var power := 1.0
	var area := false
	var pull := false
	if grab:
		damage = 9.
		reach = 1.37
		power = 1.13
	elif special:
		damage = 12.
		power = 1.1
		if f.aim == 1:
			reach = 2.4
		elif f.id == 1:
			damage = 8.
			reach = 5.7
			pull = true
		elif f.id == 2:
			reach = 3.25
			area = true
			damage = 16.
			power = 1.28
		else:
			reach = 2.05
			damage = 14.
			power = 1.21
	elif weapon == SWORD:
		damage = 12.5
		reach = 2.85
		power = 1.13
	elif weapon == HAMMER:
		reach = 2.2
		damage = 20.
		power = 1.38
	elif not f.grounded:
		damage = 9.
		power = 1.08
	for j in fighters.size():
		if j == i or f.hit_mask & (1 << j):
			continue
		var target: Dictionary = fighters[j]
		if not _active(target) or target.invuln > 0.0:
			continue
		var delta: Vector2 = target.pos - f.pos
		var side: float = f.face
		var direction := Vector2(side, .81)
		if area:
			if delta.length() > reach or absf(delta.y) > 1.85:
				continue
			direction = Vector2(signf(delta.x) if delta.x else side, 1.24)
		elif f.aim == 1 and not grab:
			if absf(delta.x) > 1.25 or delta.y < -.45 or delta.y > reach+.42:
				continue
			direction = Vector2(side*.34, 1.)
		elif f.aim == -1 and not special and not grab:
			if absf(delta.x) > 1.44 or delta.y > .55 or delta.y < -reach:
				continue
			direction = Vector2(side, .50) if target.grounded else Vector2(side*.35, -1.)
		else:
			if delta.x*side < -.32 or delta.x*side > reach or absf(delta.y) > 1.16:
				continue
			if grab:
				direction = Vector2(-side if f.aim == -1 else side, 2.0 if f.aim == 1 else .82)
		f.hit_mask |= 1 << j
		_contacts.append([i, j, damage, direction, power, grab, pull])
		if grab:
			f.hit_mask = 0x3f
			return


func _hit(i: int, j: int, damage: float, direction: Vector2, power: float, grab := false, pull := false) -> void:
	var f: Dictionary = fighters[j]
	if not _active(f) or f.invuln > 0.0:
		return
	var center: Vector2 = f.pos + Vector2(0, .87)
	var broken := false
	if f.action == "guard" and not grab:
		f.guard = maxf(0., f.guard - .085 - damage*.015)
		_event("block", center, j)
		if f.guard > 0.0:
			f.vel.x = direction.x*4.
			return
		f.dodge_cd = 1.14
		broken = true
	f.last = i
	f.credit = 4.
	f.damage = minf(999., f.damage + damage)
	var speed: float = (6.3 + .154*f.damage + damage*.18)*power
	f.vel = direction.normalized() * speed
	f.grounded = false
	f.grace = 0.0
	f.jumps = 1
	f.recovered = false
	f.invuln = .115
	if pull:
		var target: Vector2 = fighters[i].pos - f.pos
		f.vel = Vector2(clampf(target.x*3.7, -17., 17.), 4.8)
	_begin(f, "hit", .73 if broken else clampf(.12+speed*.009, .20, .47))
	_event("hit", center, j)


func _spawn_item() -> void:
	_drop_in = _rng.randf_range(3.7, 5.4)
	var count := 0
	for item in items:
		if item.owner < 0:
			count += 1
	if count >= 4:
		return
	var pos: Vector2
	if temple:
		# Espada inicial no terraço central. Depois distribua os itens entre
		# os pisos, mantendo uma margem mesmo nas passarelas mais curtas.
		var index: int = 13 if _drop_count == 0 else TEMPLE_DROPS[_rng.randi_range(0, TEMPLE_DROPS.size()-1)]
		var p: Vector4 = TEMPLE_PLATFORMS[index]
		var x := -.67 if _drop_count == 0 else _rng.randf_range(p.x+.3, p.z-.3)
		pos = Vector2(x, _height(p, x) + .17)
	else:
		var platform: Vector3 = PLATFORMS[0] if _drop_count == 0 or _rng.randf() < .45 else PLATFORMS[_rng.randi_range(1,3)]
		pos = Vector2(platform.x + _rng.randf_range(-platform.z+.7, platform.z-.7), platform.y+.17)
		if _drop_count == 0:
			pos.x = 0.0
	var kind := SWORD if _drop_count % 4 == 0 else _rng.randi_range(HAMMER, BOOST)
	_drop_count += 1
	items.append({"kind": kind, "pos": pos, "vel": Vector2.ZERO, "owner": -1, "life": 14.0})
	_event("drop", pos, -1)


func _take(i: int, f: Dictionary) -> bool:
	var best := -1
	var nearest := 1.37
	for k in items.size():
		var it: Dictionary = items[k]
		if it.owner >= 0:
			continue
		var distance: float = it.pos.distance_to(f.pos)
		if distance < nearest:
			nearest = distance
			best = k
	if best < 0:
		return false
	var picked: Dictionary = items[best]
	if picked.kind == BOOST:
		f.damage = maxf(0., f.damage - 20.)
		f.boost = 6.
	else:
		f.item = picked.kind
		f.uses = [5, 3, 1][f.item]
	items.remove_at(best)
	_event("pickup", picked.pos, i)
	return true


func _launch(i: int, kind: int, velocity: Vector2) -> void:
	var f: Dictionary = fighters[i]
	var origin: Vector2 = f.pos + Vector2(f.face*.62, .95)
	items.append({"kind": kind, "pos": origin, "vel": velocity, "owner": i, "life": .55 if kind == RAY else 2.0})


func _explode(it: Dictionary) -> void:
	_event("blast", it.pos, it.owner)
	for j in fighters.size():
		if it.owner == j:
			continue
		var d: Vector2 = fighters[j].pos + Vector2(0,.82) - it.pos
		if d.length() < 3.15:
			_hit(it.owner, j, 17., Vector2(1. if d.x >= 0. else -1., 1.), 1.34)


func _update_items(dt: float) -> void:
	for k in range(items.size()-1, -1, -1):
		var it: Dictionary = items[k]
		it.life -= dt
		if it.owner < 0:
			if it.life <= 0.0:
				items.remove_at(k)
			continue
		var previous: Vector2 = it.pos
		if it.kind != RAY:
			it.vel.y -= 21.0*dt
		it.pos += it.vel * dt
		var remove: bool = it.life <= 0.0 or (_outside(it.pos) if temple else absf(it.pos.x) > LIMIT_X or it.pos.y < FLOOR_Y)
		if not remove and it.kind != RAY:
			remove = _landing(previous, it.pos, false, false) >= 0
		if not remove:
			for j in fighters.size():
				var f: Dictionary = fighters[j]
				if j == it.owner or not _active(f) or f.invuln > 0.0:
					continue
				var diff: Vector2 = f.pos + Vector2(0,.86) - it.pos
				if absf(diff.x) > .64 or absf(diff.y) > .98:
					continue
				if it.kind != BOMB:
					var damage := 10.0 if it.kind == RAY else (15.0 if it.kind == HAMMER else 11.0)
					_hit(it.owner, j, damage, Vector2(signf(it.vel.x), .72), 1.04)
				remove = true
				break
		if remove:
			if it.kind == BOMB:
				_explode(it)
			items.remove_at(k)


func _result() -> void:
	var standing := []
	for i in fighters.size():
		if fighters[i].lives > 0:
			standing.append(i)
	if standing.size() > 1 and remaining > 0.0:
		return
	if standing.is_empty():
		# Quedas simultâneas na última vida só trazem de volta os envolvidos.
		for e in events:
			if e.type == "ko":
				standing.append(e.i)
	var best_lives := -1
	var best_damage := INF
	var finalists := []
	for i in standing:
		var f: Dictionary = fighters[i]
		if f.lives > best_lives or (f.lives == best_lives and f.damage < best_damage):
			finalists.clear()
			best_lives = f.lives
			best_damage = f.damage
		if f.lives == best_lives and is_equal_approx(f.damage, best_damage):
			finalists.append(i)
	if finalists.size() == 1:
		winner = finalists[0]
		_event("win", fighters[winner].pos, winner)
		return
	overtime = true
	remaining = 35.0
	items.clear()
	_drop_in = 3.0
	_drop_count = 0
	for i in fighters.size():
		var f: Dictionary = fighters[i]
		f.item = -1
		f.uses = 0
		f.respawn = 0.0
		if i in finalists:
			f.lives = 1
			_spawn(i)
			f.pos = _start(i)
			f.grounded = true
			f.floor = int(TEMPLE_SPAWNS[i].y) if temple else 0
			f.jumps = 2
			f.damage = 115.
			f.invuln = .55
		else:
			f.lives = 0
			_begin(f, "out")


func _bot(i: int, dt: float) -> int:
	var f: Dictionary = fighters[i]
	var brain: Dictionary = _brains[i]
	var level := clampi(difficulty, 0, 2)
	var pos: Vector2 = f.pos
	var back := LEFT if pos.x > 0. else RIGHT
	var edge: float = PLATFORMS[0].z
	# As galerias são jogáveis. Deixe o bot descer à ilha se o oponente
	# estiver lá, mas procure a caverna ao escorregar de suas bordas.
	var rescue := absf(pos.x) > edge-.55 or pos.y < -.18
	if temple:
		rescue = absf(pos.x) > 11.34 or (pos.y < -1.0 and absf(pos.x) > 8.35)
		if pos.y < -3.0 and (pos.x < -6.55 or pos.x > .08):
			var island := false
			for j in fighters.size():
				var opponent: Dictionary = fighters[j]
				if i != j and opponent.pos.y < -6.75 and opponent.pos.x > 1.35 and opponent.pos.x < 3.38 and _active(opponent):
					island = true
					break
			rescue = pos.y < -7.8 or not island or pos.x < -6.55
			back = RIGHT if pos.x < -6.55 else LEFT
	# Use os recursos de volta em sequência, inclusive quando o outro piloto está fora.
	if rescue:
		var keys := back
		if pos.y < 1.1 and f.vel.y < 1.5 and f.lock <= .05:
			if f.jumps > 0 and not (f.prev & JUMP):
				keys |= JUMP
			elif not f.recovered and not (f.prev & SPECIAL):
				keys |= UP | SPECIAL
		brain.wait = 0.0
		return keys
	brain.wait -= dt
	if brain.wait > 0.0:
		# Saltos, esquivas e lançamentos disparam na borda do comando.
		return int(brain.keys) & (LEFT | RIGHT | UP | DOWN | GUARD | ATTACK)
	brain.wait = _rng.randf_range(.83, 1.25) * [ .226, .144, .092 ][level]
	var target := -1
	var nearest := INF
	var delta := Vector2.ZERO
	for j in fighters.size():
		if j == i or not _active(fighters[j]):
			continue
		var d: Vector2 = fighters[j].pos - pos
		var cost := d.length() + (2.4 if fighters[j].invuln > 0.0 else 0.0)
		if cost < nearest:
			target = j
			nearest = cost
			delta = d
	if target < 0:
		brain.keys = back if absf(pos.x) > 3.0 else 0
		return brain.keys
	var foe: Dictionary = fighters[target]
	var pickup := false
	if f.item < 0 and nearest > 2.1:
		for it in items:
			var d: Vector2 = it.pos - pos
			if it.owner < 0 and d.length() < minf(6., nearest*.85):
				nearest = d.length()
				delta = d
				pickup = true
	var horizontal := absf(delta.x)
	var aim := RIGHT if delta.x > 0 else LEFT
	var keys := aim if horizontal > .73 or delta.x*f.face < 0 else 0
	var roll := _rng.randf()
	if pickup and nearest < 1.28:
		keys |= GRAB
	elif delta.y < -1.6 and f.grounded and _can_drop(f) and horizontal < 2.8:
		keys |= DOWN | JUMP
	elif delta.y > 1.45 and horizontal < 4.9 and f.vel.y < 1.5 and f.jumps > 0:
		keys |= JUMP
	elif not pickup:
		var reach := 2.67 if f.item == SWORD else (2.1 if f.item == HAMMER else 1.78)
		if nearest < 2.35 and foe.action in ["attack","special","throw"] and f.guard > .3 and roll < .13+.21*level:
			keys = GUARD
		elif nearest < 1.29 and foe.action == "guard":
			keys |= GRAB
		elif f.item == BOMB and horizontal < 7.2 and absf(delta.y) < 1.7:
			keys |= GRAB
		elif horizontal < reach and absf(delta.y) < 1.22:
			if f.cooldown <= 0 and f.id == 2 and roll < .75:
				keys |= SPECIAL
			elif roll > .24-.1*level:
				keys |= ATTACK
				if delta.y > .67 and horizontal < 1.2:
					keys |= UP
				elif delta.y < -.68 and horizontal < 1.2:
					keys |= DOWN
		elif f.cooldown <= 0.0 and horizontal < [8.7, 5.3, 2.8, 4.25][f.id] and absf(delta.y) < .98 and roll < .58:
			if f.id != 3 or absf(pos.x) < 4.1 or aim == back:
				keys |= SPECIAL
		elif delta.y > .98 and horizontal < 1.2:
			keys |= UP | ATTACK
		elif f.grounded and nearest > 3.0 and roll < .052:
			keys |= JUMP
	brain.keys = keys
	return keys


## Retrato visual para os clientes. Os controles, contatos e decisões dos bots
## nunca voltam da rede para a simulação do host.
func snapshot() -> Array:
	var roster := PackedFloat32Array()
	var props := PackedFloat32Array()
	for f in fighters:
		roster.append_array(PackedFloat32Array([
			f.id, f.pos.x, f.pos.y, f.vel.x, f.vel.y, f.face, f.lives, f.damage,
			f.item, f.uses, f.guard, f.invuln, f.respawn, f.cooldown, f.boost,
			ACTIONS.find(f.action), f.age, f.aim, f.kos,
			int(f.grounded) | ((int(f.weapon)+1) << 1)
		]))
	for it in items:
		props.append_array(PackedFloat32Array([it.kind, it.pos.x, it.pos.y, it.vel.x, it.vel.y, it.owner, it.life]))
	return [remaining, overtime, winner, roster, props]


func apply_snapshot(data: Array) -> bool:
	if data.size() != 5 or not data[0] is float or not data[1] is bool or not data[2] is int \
			or not data[3] is PackedFloat32Array or not data[4] is PackedFloat32Array:
		return false
	var roster: PackedFloat32Array = data[3]
	var props: PackedFloat32Array = data[4]
	@warning_ignore("integer_division")
	var n := roster.size() / FIGHTER_SIZE
	if n < 2 or n > 6 or roster.size() != n * FIGHTER_SIZE or props.size() % ITEM_SIZE != 0 \
			or props.size() > ITEM_SIZE * 32 or data[2] < -1 or data[2] >= n \
			or not is_finite(data[0]) or data[0] < 0.0 or data[0] > DURATION:
		return false
	for value in roster:
		if not is_finite(value) or absf(value) > 10000.0:
			return false
	for value in props:
		if not is_finite(value) or absf(value) > 10000.0:
			return false
	var ids := []
	for j in range(0, roster.size(), FIGHTER_SIZE):
		if roster[j] < 0 or roster[j] >= SPECIAL_NAMES.size() or absf(roster[j+5]) != 1.0 \
				or roster[j+6] < 0 or roster[j+6] > STOCKS or roster[j+8] < -1 or roster[j+8] > BOMB \
				or roster[j+15] < 0 or roster[j+15] >= ACTIONS.size() or roster[j+19] < 0 or roster[j+19] > 7:
			return false
		ids.append(int(roster[j]))
	for j in range(0, props.size(), ITEM_SIZE):
		if props[j] < 0 or props[j] >= ITEM_NAMES.size() or props[j+5] < -1 or props[j+5] >= n:
			return false

	if fighters.size() != n:
		setup(ids, 0)
	events.clear()
	remaining = data[0]
	overtime = data[1]
	winner = data[2]
	for i in n:
		var j := i * FIGHTER_SIZE
		var f: Dictionary = fighters[i]
		f.id = ids[i]
		f.pos = Vector2(roster[j+1], roster[j+2])
		f.vel = Vector2(roster[j+3], roster[j+4])
		f.face = int(roster[j+5])
		f.lives = int(roster[j+6])
		f.damage = roster[j+7]
		f.item = int(roster[j+8])
		f.uses = int(roster[j+9])
		f.guard = roster[j+10]
		f.invuln = roster[j+11]
		f.respawn = roster[j+12]
		f.cooldown = roster[j+13]
		f.boost = roster[j+14]
		f.action = ACTIONS[int(roster[j+15])]
		f.age = roster[j+16]
		f.aim = int(roster[j+17])
		f.kos = int(roster[j+18])
		f.grounded = bool(int(roster[j+19]) & 1)
		f.weapon = (int(roster[j+19]) >> 1) - 1
	items.clear()
	for j in range(0, props.size(), ITEM_SIZE):
		items.append({"kind": int(props[j]), "pos": Vector2(props[j+1], props[j+2]),
			"vel": Vector2(props[j+3], props[j+4]), "owner": int(props[j+5]), "life": props[j+6]})
	return true
