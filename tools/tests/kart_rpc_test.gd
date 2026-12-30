extends SceneTree
## Duas instâncias de Net usando as chamadas reais de rede, com transporte em memória.
const Link := preload("res://tools/tests/garage_rpc_test.gd").Link
var checks := 0
var failures := 0


class Pilot extends Node:
	var received := 0
	var discarded := false
	var peer := 0
	var snapshots := 0
	var events := 0
	var ready_peer := 0
	var race

	func on_remote_inputs(id: int, data: PackedByteArray) -> void:
		peer = id
		var buf := StreamPeerBuffer.new()
		buf.data_array = data
		var c := CarControls.read(buf)
		discarded = c.discard
		if c.jump and c.boost and c.throttle == 1.0:
			received += 1

	func on_snapshot(data: PackedByteArray) -> void:
		var buf := StreamPeerBuffer.new()
		buf.data_array = data
		race.read_snapshot(buf)
		snapshots += 1

	func on_events(values: Array) -> void:
		events += values.size()

	func on_command(id: int, cmd: String) -> void:
		if cmd == "kart_ready":
			ready_peer = id


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		print("FALHA: ",label)
		failures += 1


func _initialize() -> void:
	_run.call_deferred()


func _branch(label: String) -> Node:
	var n := Node.new()
	n.name = label
	root.add_child(n)
	set_multiplayer(MultiplayerAPI.create_default_interface(), n.get_path())
	var net = load("res://scripts/net.gd").new()
	net.name = "Net"
	n.add_child(net)
	return net


func _run() -> void:
	var host = _branch("Host")
	var client = _branch("Client")
	var a := Link.new()
	var b := Link.new()
	a.remote = b
	b.remote = a
	a.id = 1
	b.id = 24
	host.mode = host.Mode.HOST
	host.kart_laps = 7
	host.players = {1: {"name": "Host", "version": host.KART_VERSION, "car": -1, "boost": 0, "team": 0, "skin": "octane.glb", "laps":host.kart_laps}}
	host.rules = host.Rules.KART
	host.map = "waluigi"
	host._preset_room = true
	host.multiplayer.multiplayer_peer = a
	client.mode = client.Mode.CLIENT
	client.local_name = "Rafael"
	client.local_ball = "trionda"
	client.multiplayer.multiplayer_peer = b
	a.peer_connected.emit(b.id)
	b.peer_connected.emit(a.id)
	for n in 20:
		await process_frame
	_check(host.players.size()==2 and host.kart_problem()=="","handshake")
	_check(client.rules==4 and client.map=="waluigi" and client.match_scene()==host.match_scene(),"acordo na pista")
	_check(client.kart_laps == 7, "host e cliente recebem a mesma quantidade de voltas")
	client.request_garage(true)
	for n in 6:
		await process_frame
	client.request_garage(false, "Rafael", "octane.glb", 0)
	for n in 6:
		await process_frame
	_check(client.map == "waluigi" and client.kart_laps == 7 and not host.in_garage(b.id), "a garagem preserva a pista e as voltas")
	var h := Pilot.new()
	var c := Pilot.new()
	host.add_child(h)
	client.add_child(c)
	host.game=h
	client.game=c
	for game in [h,c]:
		game.race=load("res://scripts/kart_race.gd").new(game.get_parent().map)
		for i in 2:
			game.race.add_car(i,"Piloto")
		game.race.restart_match()
	client.send_host_command("kart_ready")
	var input := CarControls.new()
	input.throttle = 1
	input.jump = true
	input.boost = true
	var buf := StreamPeerBuffer.new()
	input.write(buf)
	client.send_inputs(buf.data_array)
	for n in 8:
		await process_frame
	_check(h.ready_peer==24 and h.peer==24 and h.received==1, "comandos do piloto")
	var r=h.race
	r.lap_limit = host.kart_laps
	r.slots[1].picked = 5
	r.tick=1
	r.state=1
	r.slots[1].item=3
	r.slots[1].time=13.0
	r.slots[1].ammo=2
	input.gun = true
	r.step([CarControls.new(),input])
	host.send_events(r.events)
	for k in 15:
		buf=StreamPeerBuffer.new()
		r.write_snapshot(buf)
		host.send_snapshot(buf.data_array)
		await process_frame
		r.step([CarControls.new(),input])
	for n in 8:
		await process_frame
	_check(c.snapshots==15 and c.race.tick==r.tick-1,"estados de corrida")
	var pilot = c.race.cars[1]
	_check(pilot.has_jumped and not pilot.is_on_ground and pilot.vel.y > 0 and pilot.last_controls.jump, "pulo recebido durante a subida")
	c.race.drive(1, input, RL.DT)
	_check(pilot.pos.distance_to(r.cars[1].pos) < .001 and absf(pilot.vel.y - r.cars[1].vel.y) < .001, "previsão do salto no próximo tick")
	_check(c.events>=2 and c.race.slots[1].active and c.race.slots[1].ammo==1,"ativação da arma")
	_check(c.race.bombs.size()==1 and c.race.bombs[0].owner==1,"projétil")
	_check(c.race.lap_limit == 7 and c.race.slots[1].picked == 5, "voltas e caixas em rede")
	input.discard = true
	buf = StreamPeerBuffer.new()
	input.write(buf)
	client.send_inputs(buf.data_array)
	for n in 6:
		await process_frame
	_check(h.discarded, "descarte do cliente recebido no host")
	r.step([CarControls.new(), input])
	buf = StreamPeerBuffer.new()
	r.write_snapshot(buf)
	host.send_snapshot(buf.data_array)
	for n in 6:
		await process_frame
	_check(c.race.slots[1].item == 0 and c.race.slots[1].ammo == 0, "descarte confirmado no cliente")
	host.leave()
	client.leave()
	_check(host.kart_laps == 3 and client.kart_laps == 3, "sair da sala limpa as voltas")
	a.remote=null
	b.remote=null
	print("kart_rpc_test: ",checks-failures,"/",checks)
	quit(0 if failures==0 else 1)
