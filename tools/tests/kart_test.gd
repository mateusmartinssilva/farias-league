extends SceneTree
## godot --headless --path . --script res://tools/tests/kart_test.gd
var checks := 0
var bad := 0
var race
var dt := 1.0/120.0


func _initialize() -> void:
	_run.call_deferred()


func verify(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		print("FALHA ",why)
		bad += 1


func _run() -> void:
	var source = load("res://scripts/kart_race.gd")
	race = source.new()
	var net = root.get_node("Net")
	verify(net.Rules.KART == 4 and net.Rules.MIXED == 2, "IDs de rede")
	for mode in 5:
		var list = load("res://scripts/maps.gd").for_rules(mode)
		verify(("lider" in list) == (mode == 4), "pista exclusiva")
		verify(("porto" in list) == (mode == 3), "porto exclusivo")
	net.start_bots({"rules":4,"map":"porto","opponents":5})
	verify(net.map == "lider" and net.match_scene().ends_with("kart.tscn"), "partida certa")
	net.leave()
	net.mode = net.Mode.HOST
	net.players = {1:{"name":"P1","version":net.KART_VERSION},2:{"name":"P2","version":"1.4.23"}}
	verify(net.kart_problem() != "", "versão antiga bloqueada")
	net.players[2].version = net.KART_VERSION
	verify(net.kart_problem() == "", "versão nova aceita")
	net.leave()
	for i in 6:
		race.add_car(i%2,"Piloto "+str(i),"octane.glb")
	race.restart_match()
	verify(race.boxes.size() == 4, "densidade de caixas")
	for p in race.boxes:
		verify(race.track.is_road(race.xz(p)) and not race.track.is_blocked(race.xz(p)), "caixa no asfalto")
	_physics()
	_jump()
	_items()
	_direction()
	_sand()
	_boxes()
	_boost()
	_lap_options()
	_network(source)
	_full_race()
	print("kart_test: ", checks-bad,"/",checks)
	quit(1 if bad else 0)


func _physics() -> void:
	var road = race.cars[0]
	var grass = race.cars[1]
	var c = CarControls.new()
	c.boost = true
	c.pitch = 1
	c.roll = -1
	c.throttle = 1
	var y: float = road.pos.y
	for k in 120:
		road.step_kart(c,dt,false)
		grass.step_kart(c,dt,true)
	verify(road.pos.y == y and road.vel.y == 0 and not road.has_jumped and road.basis.y == Vector3.UP, "boost não faz o kart voar")
	verify(road.vel.length() > 10 and road.vel.length() < 12.5 and road.boost < 65,"boost no chão")
	verify(grass.vel.length() < road.vel.length() * .7, "grama freia mesmo com boost")
	print("km/h após 1 s com boost, asfalto %.1f e grama %.1f" % [road.vel.length()*3.6, grass.vel.length()*3.6])
	var grass_found := false
	for k in 530:
		var p = race.track.point(k, race.track.half_width(k)+.55)
		if not race.track.is_blocked(p) and not race.track.is_road(p):
			race.slots[1].s = float(k)
			grass.pos = race._floor_pos(p) + Vector3.UP*.17
			grass.vel = Vector3.ZERO
			race.drive(1,c,dt)
			grass_found = race.slots[1].grass
			break
	verify(grass_found,"grama jogável na malha da pista")


func _jump() -> void:
	race.restart_match()
	var car = race.cars[0]
	var s = race.slots[0]
	s.item = race.Item.GIANT
	s.time = 15.0
	var c := CarControls.new()
	c.jump = true
	race._use_item(0,c,dt)
	verify(not s.active and s.item == race.Item.GIANT, "pular não consome o item")
	race.drive(0,c,dt)
	verify(not car.is_on_ground and car.num_wheels_contact == 0 and car.vel.y > 0, "sai do chão")
	c.jump = false
	for k in 25:
		race.drive(0,c,dt)
	c.jump = true
	for k in 13:
		race.drive(0,c,dt)
	var ground: Vector3 = race._floor_pos(race.xz(car.pos), s.s)
	verify(is_equal_approx(car.pos.y - ground.y - RL.CAR_SPAWN_REST_Z, car.KART_JUMP_HEIGHT) and absf(car.vel.y) < .001, "ápice sem pulo duplo")
	race.bananas.append({"pos":ground, "owner":1, "ttl":10.0})
	race._hazards(dt)
	verify(s.slip == 0 and race.bananas.size() == 1, "salta a banana")
	var other = race.cars[1]
	var before: Vector3 = other.pos
	other.pos = ground + Vector3.UP * RL.CAR_SPAWN_REST_Z
	race._contacts()
	verify(race.xz(other.pos).is_equal_approx(race.xz(ground)), "salta outro kart")
	other.pos = before
	for k in 70:
		race.drive(0,c,dt)
	verify(car.is_on_ground and car.num_wheels_contact == 4 and car.vel.y == 0 and car.kart_height == 0, "segurar não repete o salto")
	race._hazards(dt)
	verify(s.slip > 0 and race.bananas.is_empty(), "banana atinge após aterrissar")
	s.slip = 0
	c.jump = false
	race.drive(0,c,dt)
	c.jump = true
	race.drive(0,c,dt)
	verify(car.has_jumped, "novo toque após o pouso")
	race._respawn(0)
	verify(car.is_on_ground and car.kart_height == 0 and not car.has_jumped, "retorno no chão")


func _items() -> void:
	race.restart_match()
	var car = race.cars[0]
	var s = race.slots[0]
	var c = CarControls.new()
	car.pos = race.boxes[0]+Vector3.UP*.17
	s.s = race.track.project(race.xz(car.pos)).x
	race._collect(0)
	verify(s.picked == 1 and s.item in [1,2,3,4] and s.time == 15 and not s.active, "coleta")
	for k in 1799:
		race._use_item(0,c,dt)
	verify(s.item != 0 and s.time > 0, "15 segundos disponíveis")
	race._use_item(0,c,dt)
	verify(s.item == 0, "guardado expira")
	s.item = 1
	s.time = .5
	c.gun = true
	race._use_item(0,c,dt)
	verify(s.active and s.time == 10.0,"ao ativar recebe 10 s")
	for k in 1199:
		race._use_item(0,c,dt)
	verify(s.active and s.scale > 2.95,"gigante permanece")
	race._use_item(0,c,dt)
	verify(s.item==0 and not s.active,"termina em 10 s")
	for k in 50:
		race._use_item(0,c,dt)
	verify(is_equal_approx(s.scale,1),"volta ao tamanho")
	s.item = 3
	s.ammo = 2
	s.held = false
	s.time = 15
	race._use_item(0,c,dt)
	verify(race.bombs.size()==1 and s.ammo==1,"primeiro disparo")
	for k in 100:
		race._use_item(0,c,dt)
	verify(race.bombs.size()==1, "segurar não gasta ambos")
	c.gun = false
	race._use_item(0,c,dt)
	c.gun = true
	race._use_item(0,c,dt)
	verify(race.bombs.size()==2 and s.item==0, "dois disparos")
	race.cars[1].pos = race.bombs[0].pos + race.bombs[0].dir * .32
	race._hazards(dt)
	verify(race.cars[1].is_demoed and not car.is_demoed,"bazuca explode o oponente")
	race.restart_match()
	s = race.slots[0]
	s.item = 2
	s.time = 15
	race._use_item(0,c,dt)
	verify(s.item == 0 and race.bananas.size()==1,"banana de uso único")
	race.cars[1].pos = race.bananas[0].pos
	race._hazards(dt)
	verify(race.slots[1].slip>0 and race.bananas.is_empty(),"escorregão")
	race.restart_match()
	s = race.slots[0]
	s.item = 4
	s.time = 15
	race.cars[1].pos = car.pos + car.forward()*4
	for k in 121:
		race._use_item(0,c,dt)
	verify(race.cars[1].is_demoed and s.active, "metralhadora causa dano")
	for k in 1080:
		race._use_item(0,c,dt)
	verify(s.item == 0 and not s.active, "metralhadora expira")
	race.restart_match()
	s = race.slots[0]
	s.scale = 3
	race.cars[1].pos = car.pos + car.forward()*1.5
	race._contacts()
	verify(race.cars[1].is_demoed and not car.is_demoed, "esmagamento")


func _direction() -> void:
	race.restart_match()
	var s = race.slots[0]
	s.meters = -.1
	s.s = .05
	race._progress(0,dt)
	verify(s.laps == 0,"largada não conta")
	s.s = race.track.length - .2
	race._progress(0,dt)
	verify(s.laps==0 and s.meters<0,"ré não conta")
	s.s = race.track.length * .85
	race._progress(0,dt)
	verify(s.laps==0 and s.meters<=0,"não corta caminho")


func _network(source) -> void:
	var other = source.new()
	for i in 6:
		other.add_car(i%2,str(i))
	other.restart_match()
	race.restart_match()
	race.tick = 150
	race.slots[3].item = 3
	race.slots[3].ammo = 2
	race.slots[3].time = 13.0
	race.bananas.append({"pos":Vector3.ONE,"ttl":7.0,"owner":2})
	race.bombs.append({"pos":Vector3.ONE,"dir":Vector3.RIGHT,"owner":1,"id":7})
	race.slots[2].picked = 5
	race.cars[2].time_since_boosted = 1.25
	race.lap_limit = 7
	var buf := StreamPeerBuffer.new()
	race.write_snapshot(buf)
	buf.seek(0)
	other.read_snapshot(buf)
	verify(other.tick==150 and other.slots[3].time == 13 and other.slots[3].ammo==2, "tempo e munição na rede")
	verify(buf.get_available_bytes()==0 and other.bananas[0].owner==2 and other.bombs[0].dir==Vector3.RIGHT, "itens replicados")
	verify(other.lap_limit == 7 and other.slots[2].picked == 5 and other.cars[2].time_since_boosted == 1.25 and other.cars[3].pos.distance_to(race.cars[3].pos)<.001,"carros e caixas na rede")
	race.player_left(5)
	verify(race.slots[5].gone and race.cars[5].is_demoed,"saída")


func _full_race() -> void:
	race.lap_limit = 3
	race.restart_match()
	var wins := 0
	var bad_height := 0
	for k in 120*320:
		var cmds := []
		for i in 6:
			cmds.append(race.bot_controls(i, 1))
		race.step(cmds)
		for car in race.cars:
			if absf(car.pos.y-race.track.height_at(race.xz(car.pos))-.17)>.2 or car.vel.y != 0:
				bad_height += 1
		race.events.clear()
		if race.state==3:
			break
	for s in race.slots:
		if s.finish>=0: wins+=1
	verify(race.state==3 and race.winner==race.order[0] and wins>=3 and race.slots[race.winner].laps==3,"resultado por ordem de chegada")
	verify(bad_height==0, "pista com relevo, sem sair do chão")
	verify(race.order[-1]==5, "desconectado fora da classificação")


func _sand() -> void:
	race.restart_match()
	var s = race.slots[0]
	var car = race.cars[0]
	var track = race.track
	s.meters = 240.
	s.checkpoint = 234.
	s.s = 240.
	var outside := 0
	var resets := 0
	for k in 500:
		var at := 240. + k * .1
		var p: Vector2 = track.point(at, (track.half_width(at) + 1.0) * (1.0 - smoothstep(278., 285., at)))
		car.pos = race._floor_pos(p) + Vector3.UP * .17
		var heading: Vector2 = track.tangent(at)
		car.vel = Vector3(heading.x,0,heading.y)*6.0
		car.basis = Basis.looking_at(Vector3(track.tangent(at).x, 0, track.tangent(at).y))
		var before: Vector3 = car.pos
		race.drive(0, CarControls.new(), dt)
		race._progress(0,dt)
		if car.pos.distance_to(before) > .15:
			resets += 1
		if s.grass:
			outside += 1
	print("teste da areia, saída em ",s.meters,", ",outside," amostras fora, ",resets," saltos")
	verify(outside > 280 and not s.grass, "passou na areia e voltou ao asfalto")
	verify(absf(s.meters - 289.9) < 1.0 and resets == 0 and race.events.is_empty(), "margem contínua sem reposicionar")
	var before: Vector3 = car.pos
	s.s += 6.8
	race._progress(0, dt)
	verify(car.pos == before and absf(s.meters - 289.9) < 1., "salto de projeção não move o carro")
	car.basis = car.basis.rotated(Vector3.UP, PI)
	car.last_controls.throttle = 1
	for k in 620:
		race._progress(0,dt)
	verify(car.pos == before and race.events.is_empty() and s.wrong > 0., "contramão não teletransporta")
	var c = CarControls.new()
	c.throttle = 1
	for use_boost in [false,true]:
		race.restart_match()
		c.boost = use_boost
		car.infinite_boost = true
		for n in 600:
			car.step_kart(c,dt,false)
		var expected := 16.5 if use_boost else 10.7
		verify(absf(car.vel.length() - expected) < .05, "máxima no kart")
		car.infinite_boost = false


func _boxes() -> void:
	race.restart_match()
	var c = CarControls.new()
	for i in 2:
		var s = race.slots[i]
		race.cars[i].pos = race.boxes[0] + Vector3.UP*.17
		s.s = race.track.project(race.xz(race.cars[i].pos)).x
		race._collect(i)
		verify(s.picked == 1 and s.item != 0 and race.cars[i].boost == 73, "caixa individual com 8 de boost")
		c.discard = true
		c.gun = true
		race._use_item(i,c,dt)
		verify(s.item == 0 and not s.active and s.ammo == 0 and not s.time,"descartar sem ativar")
		race._collect(i)
		verify(s.item == 0, "não pode recolher na mesma volta")
		s.item = 3
		s.active = true
		s.ammo = 1
		s.time = 8.
		race._use_item(i,c,dt)
		verify(s.item == 3,"segurar descarte não tira o próximo")
		c.discard = false
		race._use_item(i,c,dt)
		c.discard = true
		race._use_item(i,c,dt)
		verify(s.item == 0 and s.ammo == 0 and race.bombs.is_empty(), "cancelar arma ativa")
		c.discard = false
		c.gun = false


func _lap_options() -> void:
	for count in [1,2,4,10]:
		race.lap_limit = count
		race.restart_match()
		var s = race.slots[0]
		for n in count:
			s.meters = (n + 1) * race.track.length - .05
			s.s = .04
			s.checkpoint = s.meters - 1.
			s.picked = 15
			race._progress(0,dt)
			verify(s.picked == 0 and s.laps == n+1, "caixas voltam na próxima volta")
			verify((s.finish >= 0) == (s.laps == count), "chegada na volta escolhida")



func _boost() -> void:
	race.restart_match()
	var c = CarControls.new()
	var car = race.cars[0]
	car.boost = 0.0
	c.boost = true
	for n in 300:
		race.drive(0,c,dt)
	verify(car.boost == 0.0 and not car.is_boosting, "sem pulsos com boost vazio")
	c.boost = false
	for n in 179:
		race.drive(0,c,dt)
	verify(car.boost == 0.0, "aguarda 1,5 segundo sem boost")
	for n in 121:
		race.drive(0,c,dt)
	verify(absf(car.boost - 4.0) < .05, "recupera 4 por segundo")
	print("boost após 2,5 segundos no asfalto ",car.boost)
	var p = race.track.point(260., race.track.half_width(260.) + 1.0)
	car.pos = race._floor_pos(p) + Vector3.UP*.17
	car.vel = Vector3.ZERO
	race.slots[0].s = 260.
	var old: float = car.boost
	for n in 300:
		race.drive(0,c,dt)
	verify(car.boost == old and race.slots[0].grass, "sem recarga na areia")
