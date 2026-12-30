extends SceneTree
## Duas sessões com os RPCs reais. O Link mantém a comunicação dentro do teste.
const Link := preload("res://tools/tests/garage_rpc_test.gd").Link
var checks := 0
var failures := 0

func _check(ok: bool, reason: String) -> void:
	checks+=1
	if not ok:
		failures+=1
		print("FALHA ",reason)

func _initialize() -> void:
	_run.call_deferred()

func _branch(label: String):
	var n := Node.new()
	n.name = label
	root.add_child(n)
	set_multiplayer(MultiplayerAPI.create_default_interface(), n.get_path())
	var net = load("res://scripts/net.gd").new()
	net.name = "Net"
	n.add_child(net)
	return net

func _run() -> void:
	var maps = load("res://scripts/maps.gd")
	for place in maps.BRAWL_LIST:
		await _test(place)
	root.get_node("Settings").stop_menu_music()
	await create_timer(.18).timeout
	print("brawl_rpc_test: ",checks-failures,"/",checks)
	quit(int(failures!=0))

func _test(place: String) -> void:
	var host = _branch("Host"+place)
	var client = _branch("Client"+place)
	var a := Link.new()
	var b := Link.new()
	a.remote = b
	b.remote = a
	a.id = 1
	b.id = 24
	host.mode = host.Mode.HOST
	host.map = place
	host.rules = host.Rules.BRAWL
	host._preset_room = true
	host.players = {1: {"name":"Sol","version":root.get_node("Boot").version,"car":0,"boost":0,"team":0,"skin":"octane.glb"}}
	host.multiplayer.multiplayer_peer = a
	client.mode = client.Mode.CLIENT
	client.local_name = "Lua"
	client.multiplayer.multiplayer_peer = b
	a.peer_connected.emit(b.id)
	b.peer_connected.emit(a.id)
	for i in 14: await process_frame
	_check(host.players.size()==2 and client.players.size()==2 and host.arena_problem()=="","sala")
	_check(client.map==place and client.rules==host.Rules.BRAWL,"mapa "+place)
	if host.players.size()!=2 or client.players.size()!=2:
		quit(1)
		return
	var pair := []
	for net in [host,client]:
		net.players[24].car = 1
		net.match_seed = 221
		var g=load(net.match_scene()).instantiate()
		g.session = net
		net.get_parent().add_child(g)
		g.set_physics_process(false)
		pair.append(g)
	var h = pair[0]
	var c = pair[1]
	_check(h.local==[0] and c.local==[1],"assentos")
	c._choose(1,3,true)
	for i in 6: await process_frame
	_check(h.confirmed==[false,true] and h.ids==[0,3] and h.picker!=null,"aguardar host")
	c._cancel(1)
	for i in 6: await process_frame
	_check(h.confirmed==[false,false],"desfazer")
	h._choose(0,2,true)
	c._choose(1,1,true)
	for i in 12: await process_frame
	_check(h.view!=null and c.view!=null and h.ids==[2,1] and c.ids==h.ids,"luta")
	if not h.view or not c.view:
		quit(1)
		return
	_check(h.view.temple==(place=="templo") and h.view.temple==c.view.temple,"cenários")
	h.countdown = 0.
	var bytes := PackedByteArray([0,0])
	bytes.encode_u16(0,1|16)
	client.send_inputs(bytes)
	for i in 5: await process_frame
	for i in 9: h._physics_process(1./120.)
	for i in 6: await process_frame
	_check(c.sim.fighters[1].vel.y>0 and c.sim.fighters[1].vel.x<0,"input de movimento e pulo")
	_check(c.sim.fighters[1].pos.distance_to(h.sim.fighters[1].pos)<.002,"posição replicada")
	h._keys.clear()
	for i in 270: h._physics_process(1./120.)
	for i in 5: await process_frame
	_check(c.sim.items.size()==1 and c.sim.items[0].kind==0,"espada replicada")
	h.sim.fighters[1].lives=1
	h.sim.fighters[1].pos.y=-99
	h._physics_process(1./120.)
	for i in 10: await process_frame
	_check(c.sim.winner==0 and c.overlay!=null,"vitória")
	h._rematch()
	for i in 5: await process_frame
	_check(c.picker!=null and c.confirmed==[false,false] and c._round_id==1,"revanche")
	h.on_command(24,"pilot 0 90 3 1")
	_check(not h.confirmed[1],"comando da rodada anterior ignorado")
	h.on_peer_left(24)
	_check(h.bots[1] and h.confirmed[1],"bot substitui o piloto")
	host.leave()
	client.leave()
	a.remote = null
	b.remote = null
	host.get_parent().queue_free()
	client.get_parent().queue_free()
	await process_frame
