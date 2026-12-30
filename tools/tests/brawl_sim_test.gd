extends SceneTree
## godot --headless --path . --script res://tools/tests/brawl_sim_test.gd
const Sim := preload("res://scripts/brawl_sim.gd")
const DT := 1.0 / 120.0
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FALHA: ", label)


func _pair(id := 0, gap := 1.35):
	var sim := Sim.new()
	sim.setup([id, (id + 1) % 4], 531)
	sim.fighters[0].pos = Vector2(-gap/2., 0.)
	sim.fighters[1].pos = Vector2(gap/2., 0.)
	return sim


func _advance(sim, frames: int, first := 0, second := 0) -> void:
	for tick in frames:
		sim.step([first,second], DT)


func _movement() -> void:
	var sim := Sim.new()
	sim.setup([0,1], 99)
	var f: Dictionary = sim.fighters[0]
	_advance(sim, 1, Sim.JUMP)
	_check(not f.grounded and f.vel.y > 0.0 and f.jumps == 1, "primeiro pulo")
	_advance(sim, 100)
	_check(f.floor == 1 and absf(f.pos.y-2.6) < .01, "passa pelo piso e aterrissa por cima")
	_advance(sim, 1, Sim.DOWN | Sim.JUMP)
	_advance(sim, 48)
	_check(f.floor == 0 and f.pos.y == 0., "atravessa a plataforma para baixo")
	_advance(sim, 1, Sim.RIGHT | Sim.JUMP)
	_advance(sim, 26)
	_advance(sim, 1, Sim.JUMP)
	_check(f.jumps == 0 and f.vel.y > 13., "pulo duplo")
	_advance(sim, 10)
	var speed: float = f.vel.y
	_advance(sim, 1, Sim.JUMP)
	_check(f.jumps == 0 and f.vel.y < speed, "impede terceiro pulo")
	_advance(sim, 58)
	_advance(sim, 1, Sim.DOWN)
	_check(f.vel.y < -13., "queda rápida")
	f.pos = Vector2(-9., -1.)
	f.vel = Vector2.ZERO
	_advance(sim, 1, Sim.RIGHT | Sim.UP | Sim.SPECIAL)
	_check(f.recovered and f.vel.y > 16., "especial de recuperação")
	_advance(sim, 150, Sim.RIGHT)
	_check(f.lives == 3 and f.pos.y >= 0. and not f.recovered, "volta à arena")
	_advance(sim, 44, Sim.LEFT)
	_check(f.face == -1 and f.vel.x < 0., "mudança de direção")


func _fight() -> void:
	var sim = _pair()
	_advance(sim, 16, Sim.ATTACK)
	var f: Dictionary = sim.fighters[1]
	var speed: float = f.vel.length()
	_check(f.damage > 0 and f.action == "hit", "acerto")
	_advance(sim, 9)
	_check(f.damage == 7.5, "uma vez por golpe")
	sim = _pair()
	sim.fighters[1].damage = 115.
	_advance(sim, 16, Sim.ATTACK)
	_check(sim.fighters[1].vel.length() > speed*2., "mais dano, mais lançamento")
	sim = _pair()
	_advance(sim, 14, Sim.ATTACK, Sim.ATTACK)
	_check(sim.fighters[0].damage == 7.5 and sim.fighters[1].damage == 7.5, "troca simultânea")
	sim = _pair()
	_advance(sim, 15, Sim.ATTACK, Sim.GUARD)
	_check(sim.fighters[1].damage == 0. and sim.fighters[1].guard < .95, "defesa")
	sim = _pair()
	sim.fighters[1].guard = .18
	_advance(sim, 15, Sim.ATTACK, Sim.GUARD)
	_check(sim.fighters[1].guard == 0. and sim.fighters[1].lock > .5, "quebra da defesa")
	sim = _pair()
	_advance(sim, 15, Sim.GRAB, Sim.GUARD)
	_check(sim.fighters[1].damage > 0., "agarrão supera guarda")
	sim = _pair()
	_advance(sim, 15, Sim.ATTACK, Sim.LEFT | Sim.GUARD)
	_check(sim.fighters[1].damage == 0. and sim.fighters[1].action == "dodge", "esquiva")
	sim = _pair(0, 1.0)
	_advance(sim, 15, Sim.UP | Sim.ATTACK)
	_check(sim.fighters[1].vel.y > absf(sim.fighters[1].vel.x), "ataque vertical")
	sim = _pair(1, 1.)
	sim.fighters[0].pos.y = 1.8
	sim.fighters[0].grounded = false
	_advance(sim, 12, Sim.DOWN | Sim.ATTACK)
	_check(sim.fighters[1].damage > 0., "ataque aéreo para baixo")
	for pilot in 4:
		var gap: float = [6., 4.5, 3., 4.][pilot]
		sim = _pair(pilot,gap)
		_advance(sim, 52, Sim.SPECIAL)
		_check(sim.fighters[1].damage > 0., "especial %d" % pilot)
		if pilot == 1:
			_check(sim.fighters[1].vel.x < 0., "laço puxa")
		_advance(sim, 12)
		_advance(sim, 1, Sim.SPECIAL)
		_check(sim.fighters[0].cooldown > 0. and sim.fighters[0].action != "special", "recarga %d" % pilot)


func _items() -> void:
	var sim = _pair()
	_advance(sim, 275)
	_check(sim.items.size() == 1 and sim.items[0].kind == Sim.SWORD, "espada no chão")
	_advance(sim, 1, Sim.GRAB)
	_check(sim.items.is_empty() and sim.fighters[0].item == Sim.SWORD and sim.fighters[0].uses == 5, "pegar espada")
	_advance(sim, 25)
	_advance(sim, 18, Sim.ATTACK)
	_check(sim.fighters[0].uses == 4 and sim.fighters[1].damage > 10., "golpe de espada")
	_advance(sim, 36)
	_advance(sim, 16, Sim.GRAB)
	_check(sim.fighters[0].item == -1, "arremessar arma equipada")
	sim = _pair(0, 2.)
	sim.fighters[0].item = Sim.HAMMER
	sim.fighters[0].uses = 1
	_advance(sim, 35, Sim.ATTACK)
	_check(sim.fighters[0].item == -1 and sim.fighters[1].damage == 20., "última martelada")
	sim = _pair(1,5.)
	sim.fighters[0].item = Sim.BOMB
	sim.fighters[0].uses = 1
	_advance(sim, 74, Sim.ATTACK)
	_check(sim.fighters[0].item == -1 and sim.fighters[1].damage >= 17., "bomba")
	sim = _pair()
	sim.fighters[0].damage = 27.
	sim.items.append({"kind":Sim.BOOST, "pos":Vector2.ZERO, "vel":Vector2.ZERO, "owner":-1, "life":12.})
	_advance(sim, 1, Sim.ATTACK)
	_check(sim.fighters[0].damage == 7. and sim.fighters[0].boost > 5., "lata de boost")


func _stocks() -> void:
	var sim = _pair()
	var f: Dictionary = sim.fighters[1]
	f.pos = Vector2(10., -6.)
	_advance(sim, 1)
	_check(f.lives == 2 and f.action == "out" and f.respawn > 0., "perde vida")
	_advance(sim, 156)
	_check(f.invuln > 1.8 and f.damage == 0. and f.pos.y > 4., "retorno invulnerável")
	f.lives = 1
	f.pos = Vector2(-16., 0.)
	_advance(sim, 1)
	_check(sim.winner == 0 and f.lives == 0, "último em pé")
	_advance(sim, 1)
	_check(sim.events.is_empty(), "sem eventos repetidos no fim")
	sim = _pair()
	sim.remaining = DT
	sim.fighters[0].damage = 50.
	_advance(sim, 1)
	_check(sim.winner == 1, "menor dano no empate de vidas")
	sim = _pair()
	sim.remaining = DT
	_advance(sim, 1)
	_check(sim.winner == -1 and sim.overtime and sim.fighters[0].lives == 1, "prorrogação")
	for player in sim.fighters:
		player.pos = Vector2(16., 0.)
	_advance(sim, 1)
	_check(sim.winner == -1 and sim.fighters[0].lives == 1 and sim.fighters[1].lives == 1, "queda simultânea")


func _bots() -> void:
	var sim := Sim.new()
	var repeat := Sim.new()
	var ids := [3, 0, 1, 2, 3, 0]
	var keys := [-1,-1,-1,-1,-1,-1]
	for level in 3:
		sim.difficulty = level
		repeat.difficulty = level
		sim.setup(ids,level+184)
		repeat.setup(ids,level+184)
		var pickups := 0
		var hits := 0
		for tick in 24000:
			sim.step(keys, DT)
			if tick < 600:
				repeat.step(keys, DT)
			if tick == 599:
				_check(sim.fighters == repeat.fighters and sim.items == repeat.items, "semente repetível")
			for e in sim.events:
				if e.type == "pickup":
					pickups += 1
				elif e.type == "hit":
					hits += 1
			if sim.winner >= 0:
				break
		_check(sim.winner >= 0 and sim.winner < ids.size(), "vencedor com seis jogadores")
		_check(pickups > 0 and hits >= 15, "bots buscam armas e lutam")


func _temple() -> void:
	var sim := Sim.new()
	sim.temple = true
	var ids := [0,1,2,3,1,2]
	sim.setup(ids, 83)
	var start := []
	for f in sim.fighters:
		start.append(f.pos)
	_advance(sim, 274)
	for i in ids.size():
		var pilot: Dictionary = sim.fighters[i]
		_check(pilot.grounded and pilot.pos == start[i], "templo: apoio inicial do piloto %s" % i)
	_check(sim.items.size() == 1 and sim.items[0].kind == Sim.SWORD and sim.items[0].pos.y > 1.35,
		"templo: primeira espada no terraço")
	var f: Dictionary = sim.fighters[0]
	_advance(sim, 1, Sim.JUMP)
	_advance(sim, 100)
	_check(f.grounded and absf(f.pos.y-3.66) < .01, "templo: pulo na passarela")
	_advance(sim, 1, Sim.DOWN | Sim.JUMP)
	_advance(sim, 46)
	_check(f.grounded and f.pos == start[0], "templo: descida da passarela")
	var contact := true
	for tick in 102:
		sim.step([Sim.LEFT], DT)
		contact = contact and f.grounded
	_check(contact and f.pos.x < -8.5, "templo: desce as escadas e cruza a ponte")
	for tick in 120:
		sim.step([Sim.RIGHT], DT)
		contact = contact and f.grounded
	_check(contact and f.pos.y >= 1.19, "templo: sobe as escadas sem perder apoio")
	sim.remaining = DT
	sim.step([], DT)
	_check(sim.overtime and f.grounded and f.pos == start[0], "templo: prorrogação nos apoios")
	sim.setup(ids, 83)
	f = sim.fighters[0]
	f.pos = Vector2(9.57, -.35)
	f.grounded = false
	_advance(sim, 12)
	_advance(sim, 167, Sim.LEFT)
	_check(f.grounded and f.pos.y < -2.0, "templo: rampa para a caverna")
	_advance(sim, 1, Sim.DOWN | Sim.JUMP)
	_advance(sim, 56)
	_check(f.grounded and f.pos.y < -4.5, "templo: caverna acessível")
	f.pos = Vector2(2.365, -7.2)
	f.grounded = false
	_advance(sim, 35)
	_check(f.lives == Sim.STOCKS and f.grounded and absf(f.pos.y+7.66) < .01, "templo: ilha inferior")
	f.pos = Vector2(0, Sim.TEMPLE_FLOOR_Y-.1)
	_advance(sim, 1)
	_check(f.lives == 2 and f.respawn > 0, "templo: queda além da ilha")
	_advance(sim, 245)
	_check(f.invuln > 0. and f.grounded and absf(f.pos.y-3.66) < .01, "templo: volta com proteção")
	sim.setup([1,3], 151)
	sim.difficulty = 2
	f = sim.fighters[0]
	f.pos = Vector2(2.365, -7.66)
	_advance(sim, 180, 0, -1)
	_check(f.damage > 0., "templo: bot persegue até a ilha")
	sim.temple = false
	sim.setup(ids, 83)
	_advance(sim, 20)
	_check(sim.fighters[0].pos == Vector2(-4.8,0.) and sim.fighters[0].floor == 0,
		"doca volta a usar o piso original")


func _network() -> void:
	var host := Sim.new()
	var guest := Sim.new()
	host.setup([0,1,2,3,1,0], 338)
	for t in 315:
		host.step([0,0,0,0,0,0], DT)
	host.step([Sim.SPECIAL, Sim.LEFT|Sim.JUMP, Sim.ATTACK, Sim.GUARD, Sim.GRAB, Sim.RIGHT], DT)
	host.fighters[2].item = Sim.HAMMER
	host.fighters[2].weapon = Sim.HAMMER
	host.fighters[3].lives = 0
	host.overtime = true
	var raw := var_to_bytes(host.snapshot())
	_check(raw.size() < 1000, "pacote de seis jogadores menor que 1 kB")
	_check(guest.apply_snapshot(bytes_to_var(raw)), "leitura do pacote")
	_check(guest.fighters.size() == 6 and guest.items.size() == 1, "pilotos e itens recebidos")
	_check(guest.overtime and is_equal_approx(host.remaining, guest.remaining), "tempo recebido")
	_check(guest.fighters[2].weapon == Sim.HAMMER and guest.fighters[2].grounded, "arma e apoio")
	_check(raw == var_to_bytes(guest.snapshot()), "mesmo quadro após transmissão")
	var bad := host.snapshot()
	bad[3][15] = 200.
	_check(not guest.apply_snapshot(bad) and not guest.apply_snapshot([1,2]), "ignora pacotes incompletos")
	_check(raw == var_to_bytes(guest.snapshot()), "pacotes inválidos não corrompem o visual")
	host.winner = 5
	_check(guest.apply_snapshot(host.snapshot()) and guest.winner == 5, "vencedor replicado")


func _run() -> void:
	_movement()
	_fight()
	_items()
	_stocks()
	_bots()
	_network()
	_temple()
	print("brawl_sim_test: ", checks-failures, "/", checks)
	quit(0 if failures == 0 else 1)
