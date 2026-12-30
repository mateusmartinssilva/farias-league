class_name CombatSim
extends RefCounted
## Futebol com armas. Só o host (ou o jogo offline) aplica dano. Os tempos são
## contados em ticks da mesma simulação fixa dos carros, independentemente do FPS.
const HP := 100
const GUN_DAMAGE := 8
const GUN_INTERVAL := 12
const GUN_RANGE := 44.0
const RELOAD := 600
const SHIELD := 180
const BOMB_SPEED := 44.0
const BLAST_RADIUS := 3.0
const BLAST_DAMAGE := 60
const BOMB_TICKS := 240
const AIM_COS := 0.984808 # 10 graus
const BOX := AABB(RL.HITBOX_OFFSET - RL.HITBOX_SIZE * 0.5, RL.HITBOX_SIZE)
const GUN_TIP := Vector3(0, 0, -0.19)
const LAUNCHER_TIP := Vector3(0, 0, -0.22)


class Slot:
	var hp := HP
	var shield := 0
	var gun_wait := 0
	var reload := 0
	var gun: Vector3
	var launcher: Vector3
	var end: Vector3
	var hit := false
	var bomb: Vector3
	var velocity: Vector3
	var flight := 0


var slots: Array[Slot] = []
var _hits: Array = []


func add_car(skin: String) -> void:
	var s := Slot.new()
	var mount := Vector3(.23, .185, -.49)
	match skin.get_file().get_basename().to_lower():
		"john_wick": mount = Vector3(.158, .203, -.392)
		"shrek_vespa": mount = Vector3(.165, .004, -.543)
		"goku_nuvem": mount = Vector3(.167, .108, -.537)
		"knuckles_kart": mount = Vector3(.175, .069, -.469)
		"cj_tronco": mount = Vector3(.1591, .1011, -.5523)
		"leon_banana": mount = Vector3(.109, .265, -.49)
		"mario_kart": mount = Vector3(.20, .067, -.47)
		"crash_kart": mount = Vector3(.20, .087, -.53)
		"flintstones": mount = Vector3(.26, .55, -.35)
		"bob_esponja": mount = Vector3(.27, .46, -.45)
		"maquina_misterio": mount = Vector3(.26, .43, -.49)
		"mate": mount = Vector3(.234, .20, -.50)
		"octane", "": mount = Vector3(.18, .145, -.45)
		"bmw_m3_gtr", "golf_gti", "toyota_supra", "mazda_rx7": mount = Vector3(.208, .17, -.48)
	s.gun = mount + Vector3.UP * .035
	s.launcher = Vector3(-mount.x, mount.y + .065, mount.z)
	slots.append(s)


func reset() -> void:
	for s in slots:
		s.hp = HP
		s.shield = 0
		s.gun_wait = 0
		s.reload = 0
		s.flight = 0
		s.hit = false


func respawn(i: int) -> void:
	slots[i].hp = HP
	slots[i].shield = SHIELD


func _enemy(sim: MatchSim, i: int, j: int) -> bool:
	return sim.car_team[j] != sim.car_team[i] and not sim.cars[j].is_demoed and slots[j].shield == 0


## Pequena assistência na frente do carro. A câmera da bola pode olhar em outra direção.
func target(sim: MatchSim, i: int) -> int:
	var c := sim.cars[i]
	var forward := c.forward()
	var best := -1
	var best_dist := GUN_RANGE
	for j in slots.size():
		if not _enemy(sim, i, j):
			continue
		var delta := sim.cars[j].pos - c.pos
		var d := delta.length()
		if d < best_dist and forward.dot(delta) > d * AIM_COS:
			if sim.port and PortLayout.blocked(c.pos, sim.cars[j].pos):
				continue
			best_dist = d
			best = j
	return best


func _aim(sim: MatchSim, i: int, j: int, origin: Vector3, bomb: bool) -> Vector3:
	var forward := sim.cars[i].forward()
	if j < 0:
		return forward
	var other := sim.cars[j]
	var delta := other.pos + other.basis * RL.HITBOX_OFFSET - origin
	if bomb:
		delta += other.vel * minf(.5, delta.length() / BOMB_SPEED)
	var aim := delta.normalized()
	return aim if aim.dot(forward) > .89 else forward


## Teste contínuo ao longo do disparo na caixa orientada de cada adversário.
## O trajeto termina no primeiro impacto, inclusive em cruzamentos rápidos.
func _trace(sim: MatchSim, i: int, start: Vector3, finish: Vector3, bomb: bool) -> int:
	var box := BOX.grow(.12 if bomb else .035)
	var first := -1
	var local_end := finish
	for j in slots.size():
		if not _enemy(sim, i, j):
			continue
		var c := sim.cars[j]
		var hit = box.intersects_segment((start - c.pos) * c.basis, (local_end - c.pos) * c.basis)
		if hit != null:
			local_end = c.pos + c.basis * (hit as Vector3)
			first = j
	if not bomb:
		slots[i].end = local_end
	elif first >= 0:
		slots[i].bomb = local_end
	return first


func _shoot(sim: MatchSim, i: int, j: int) -> void:
	var s := slots[i]
	var car := sim.cars[i]
	s.gun_wait = GUN_INTERVAL
	var start := car.pos + car.basis * (s.gun + GUN_TIP)
	var dir := _aim(sim, i, j, start, false)
	var wall := ArenaSDF.raycast(start, dir, GUN_RANGE, sim.port, -1)
	var end := start + dir * (wall if wall >= 0 else GUN_RANGE)
	if sim.port:
		end = PortLayout.clip(start, end, .035)
	var victim := _trace(sim, i, start, end, false)
	s.hit = victim >= 0
	if s.hit:
		_hits.append([victim, i, GUN_DAMAGE, "gun", s.end])


func _launch(sim: MatchSim, i: int, j: int) -> void:
	var s := slots[i]
	var car := sim.cars[i]
	s.reload = RELOAD
	s.flight = BOMB_TICKS
	s.bomb = car.pos + car.basis * (s.launcher + LAUNCHER_TIP)
	s.velocity = _aim(sim, i, j, s.bomb, true) * BOMB_SPEED


func _advance(sim: MatchSim, i: int, dt: float) -> void:
	var s := slots[i]
	var start := s.bomb
	s.bomb += s.velocity * dt
	s.flight -= 1
	var stopped := false
	if sim.port:
		var end := s.bomb
		s.bomb = PortLayout.clip(start, end, .1)
		stopped = s.bomb != end
	var direct := _trace(sim, i, start, s.bomb, true)
	if direct < 0 and s.flight > 0 and not stopped and ArenaSDF.dist(s.bomb, sim.port, -1) > .1:
		return
	s.flight = 0
	sim.events.append({"type": "blast", "pos": s.bomb, "attacker": i})
	for j in slots.size():
		if not _enemy(sim, i, j):
			continue
		var car := sim.cars[j]
		var center := car.pos + car.basis * RL.HITBOX_OFFSET
		var distance := s.bomb.distance_to(center)
		if direct == j or distance < BLAST_RADIUS:
			if sim.port and direct != j and PortLayout.blocked(s.bomb, center):
				continue
			var power := 1.0 if direct == j else 1.0 - smoothstep(.8, BLAST_RADIUS, distance)
			_hits.append([j, i, maxi(1, roundi(BLAST_DAMAGE * power)), "bazooka", s.bomb])


func step(sim: MatchSim, controls: Array, dt: float) -> void:
	for i in slots.size():
		var s := slots[i]
		s.gun_wait = maxi(0, s.gun_wait - 1)
		s.reload = maxi(0, s.reload - 1)
		s.shield = maxi(0, s.shield - 1)
	for i in slots.size():
		var s := slots[i]
		if s.flight > 0:
			_advance(sim, i, dt)
		if sim.cars[i].is_demoed or i >= controls.size() or controls[i] == null:
			continue
		var c: CarControls = controls[i]
		var shoot := c.gun and s.gun_wait == 0
		var launch := c.bazooka and s.reload == 0
		if shoot or launch:
			var j := target(sim, i)
			if shoot:
				_shoot(sim, i, j)
			if launch:
				_launch(sim, i, j)
	# Resolver juntos permite dois acertos fatais no mesmo tick.
	for hit in _hits:
		var victim: int = hit[0]
		var s := slots[victim]
		if s.hp > 0:
			s.hp = maxi(0, s.hp - int(hit[2]))
			if s.hp == 0:
				sim._demolish(victim, hit[1], hit[3], hit[4])
	_hits.clear()


## Os disparos rápidos viajam no snapshot, sem um RPC confiável por bala.
## Coordenadas em centímetros e uma única bomba em voo por jogador.
static func _put_pos(buf: StreamPeerBuffer, p: Vector3) -> void:
	buf.put_16(roundi(p.x * 100))
	buf.put_16(roundi(p.y * 100))
	buf.put_16(roundi(p.z * 100))


static func _get_pos(buf: StreamPeerBuffer) -> Vector3:
	return Vector3(buf.get_16(), buf.get_16(), buf.get_16()) * .01


func write_snapshot(buf: StreamPeerBuffer) -> void:
	for s in slots:
		buf.put_u8(s.hp)
		buf.put_u8(s.shield)
		buf.put_u16(s.reload)
		buf.put_u8(s.gun_wait | (16 if s.hit else 0) | (32 if s.flight > 0 else 0))
		if s.gun_wait > 0:
			_put_pos(buf, s.end)
		if s.flight > 0:
			_put_pos(buf, s.bomb)


func read_snapshot(buf: StreamPeerBuffer) -> void:
	for s in slots:
		s.hp = buf.get_u8()
		s.shield = buf.get_u8()
		s.reload = buf.get_u16()
		var flags := buf.get_u8()
		s.hit = (flags & 16) != 0
		s.gun_wait = flags & 15
		s.flight = int((flags & 32) != 0)
		if s.gun_wait > 0:
			s.end = _get_pos(buf)
		if s.flight > 0:
			s.bomb = _get_pos(buf)
