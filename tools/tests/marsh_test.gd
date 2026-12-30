extends SceneTree
## godot --headless --path . --script res://tools/tests/marsh_test.gd
## Compara dois carros idênticos no mesmo trecho, com e sem barro no ponto de contato.

const Mud := preload("res://scripts/marsh_mud.gd")
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FALHA: ", label)


func _mode(maps, net) -> void:
	for rule in net.Rules.values():
		var choices: Array = maps.for_rules(rule)
		_check((maps.MARSH in choices) == (rule == net.Rules.TEAMS), "Brejo só no futebol " + str(rule))
		_check((maps.RING in choices) == (rule == net.Rules.BRAWL), "Doca só na Rixa " + str(rule))
	_check(maps.for_rules(net.Rules.BRAWL) == [maps.TEMPLE,maps.RING], "Rixa sem estádios ou pistas")
	_check(maps.valid(maps.MARSH) == maps.MARSH and maps.valid(maps.MARSH, true) != maps.MARSH, "id da arena")
	_check(maps.valid(maps.RING) != maps.RING and maps.valid_track(maps.RING) != maps.RING, "Doca isolada")
	_check(maps.is_open_air(maps.MARSH) and not maps.is_industrial(maps.MARSH), "céu aberto")
	var pair := [
		{"team": 0, "device": -1, "name": "A", "skin": "octane.glb", "boost": 0},
		{"team": 1, "device": 0, "name": "B", "skin": "octane.glb", "boost": 1},
	]
	for rule in [net.Rules.TEAMS, net.Rules.MIXED, net.Rules.TWISTED_METAL, net.Rules.KART, net.Rules.BRAWL]:
		for id in [maps.MARSH, maps.RING, maps.TEMPLE]:
			net.start_bots({"rules": rule, "map": id})
			_check(net.rules == rule and net.map in maps.for_rules(rule), "seleção contra bots")
			_check(net.start_local(pair, id, rule) and net.map in maps.for_rules(rule), "seleção local")
			if id in maps.for_rules(rule):
				_check(net.map == id, "preservar arena compatível")
	net.start_offline()
	net._rx_zz_map(maps.MARSH)
	_check(net.map == maps.MARSH and net.rules == net.Rules.TEAMS, "cliente recebe o Brejo")
	net._rx_zz_map(maps.RING)
	_check(net.map == maps.MARSH, "Doca aguarda confirmação do modo de luta")
	net._rx_zz_rules(net.Rules.BRAWL)
	_check(net.map == maps.RING and net.match_scene() == "res://scenes/brawl.tscn", "Doca na confirmação da Rixa")
	net._rx_zz_map(maps.MARSH)
	_check(net.map == maps.RING, "Brejo recusado durante a Rixa")
	net._rx_zz_map(maps.TEMPLE)
	_check(net.map == maps.TEMPLE, "Templo na Rixa")
	net.leave()


func _mask(maps) -> void:
	var texture := Mud.texture()
	_check(texture == Mud.texture(), "cache da textura de lama")
	_check(texture.get_size() == Vector2(420,540), "dez amostras por metro no quadrante de 42 por 54")
	var floor_mat := ShaderMaterial.new()
	maps.apply_arena(maps.MARSH, floor_mat)
	_check(floor_mat.get_shader_parameter("marsh") == true and floor_mat.get_shader_parameter("mud_map") == texture, "máscara aplicada ao piso")
	var grass = load("res://scripts/turf.gd").new()
	grass.setup(floor_mat, false, false, true)
	_check(grass.material_override.get_shader_parameter("mud_map") == texture, "folhas e piso compartilham a máscara")
	grass.free()
	maps.apply_arena(maps.FARIAS, floor_mat)
	_check(floor_mat.get_shader_parameter("marsh") == false, "voltar ao gramado desativa o barro")
	var sun := DirectionalLight3D.new()
	maps.light_pitch(maps.MARSH, sun)
	_check(sun.light_energy > 1.0 and sun.rotation_degrees.x < -10., "sol acima do horizonte")
	sun.free()
	for patch: Vector4 in Mud.PATCHES:
		for sx in [-1., 1.]:
			for sz in [-1., 1.]:
				var center := Vector3(sx*patch.x,0.,sz*patch.y)
				_check(Mud.amount(center) == 1., "centro das poças em ambos os lados")
				_check(Mud.amount(center + .1*Vector3.UP) == 0., "sem lama fora do piso")
				_check(Mud.amount(center + sx*patch.z*1.4*Vector3.RIGHT) == 0., "limite lateral da poça")
	var gradient := 0
	var symmetric := true
	var bounded := true
	for x in range(0,420,3):
		for z in range(0,540,3):
			var p := Vector3((x+.5)*.1,0.,(z+.5)*.1)
			var amount := Mud.amount(p)
			symmetric = symmetric and amount == Mud.amount(-p)
			bounded = bounded and amount >= 0. and amount <= 1.
			if amount > 0. and amount < 1.:
				gradient += 1
	_check(gradient > 50 and bounded, "bordas com transição gradual")
	_check(symmetric, "aderência espelhada para os dois times")
	var clear := true
	for z in range(-51,52):
		clear = clear and Mud.amount(Vector3(0.,0.,float(z))) == 0.
	_check(clear, "corredor central seco")
	for i in RL.KICKOFF_SPAWNS.size():
		for orange in [false, true]:
			var spawn := RL.spawn_transform(i,orange).origin
			spawn.y = 0.
			_check(Mud.amount(spawn) == 0., "largada sem lama")
	# A renderização headless não fornece leitura dos pixels de texturas na GPU.
	if DisplayServer.get_name() != "headless":
		var img := texture.get_image()
		var max_error := 0.
		for x in range(0,420,3):
			for z in range(0,540,3):
				var amount := Mud.amount(Vector3((x+.5)*.1,0.,(z+.5)*.1))
				max_error = maxf(max_error, absf(img.get_pixel(x,z).r - amount))
		_check(max_error < .004, "máscara visual e física coincidem nos texels amostrados")


func _vehicle(wet: bool, start: Vector3) -> CarPhysics:
	var car := CarPhysics.new()
	car.marsh = wet
	car.reset(Transform3D(Basis.IDENTITY, start))
	car.vel = Vector3.FORWARD * 9.0
	return car


func _drift() -> void:
	var start := Vector3(23., RL.CAR_SPAWN_REST_Z, 15.)
	var dry := _vehicle(false, start)
	var wet := _vehicle(true, start)
	var ctrl := CarControls.new()
	ctrl.throttle = 1.
	ctrl.steer = .8
	var dry_slip := 0.
	var wet_slip := 0.
	var dry_peak := 0.
	var wet_peak := 0.
	for tick in 48:
		dry.step(ctrl,RL.DT)
		wet.step(ctrl,RL.DT)
		if tick == 0:
			_check(wet.num_wheels_contact == 4 and dry.num_wheels_contact == 4, "quatro rodas no chão")
			for i in 4:
				var lat := wet.w_lat_friction[i] / dry.w_lat_friction[i]
				_check(is_equal_approx(lat, .38 if i < 2 else .12), "perda lateral por eixo")
				_check(is_equal_approx(wet.w_long_friction[i], dry.w_long_friction[i]*.79), "atrito longitudinal reduzido")
		var a := absf(dry.vel.dot(dry.basis.x))
		var b := absf(wet.vel.dot(wet.basis.x))
		dry_slip += a*RL.DT
		wet_slip += b*RL.DT
		dry_peak = maxf(dry_peak,a)
		wet_peak = maxf(wet_peak,b)
	print("curva de 0,4 s | grama %.3f m | barro %.3f m | picos %.3f e %.3f m/s" % [dry_slip, wet_slip, dry_peak, wet_peak])
	_check(wet_slip > dry_slip*1.25, "carro derrapa mais na curva no barro")
	_check(wet.is_on_ground and dry.is_on_ground and wet.pos.is_finite(), "a curva não catapulta o carro")
	var center := Vector3(0., RL.CAR_SPAWN_REST_Z, 4.)
	for pos in [center, start + Vector3.UP*2.]:
		dry = _vehicle(false,pos)
		wet = _vehicle(true,pos)
		for tick in 42:
			dry.step(ctrl,RL.DT)
			wet.step(ctrl,RL.DT)
		_check(dry.get_transform() == wet.get_transform() and dry.vel == wet.vel, "trajetória preservada no seco e no ar")


func _crossing() -> void:
	# Uma passagem reta verifica os quatro pontos de contato nas duas margens.
	var car := _vehicle(true, Vector3(23., RL.CAR_SPAWN_REST_Z, 21.))
	var ctrl := CarControls.new()
	ctrl.throttle = 1.
	var phases := []
	var split := false
	var progressive := false
	var mismatch := 0
	for tick in 190:
		car.step(ctrl,RL.DT)
		var amount := 0.
		var minimum := 1.
		var maximum := 0.
		for i in 4:
			var m := Mud.amount(car.w_contact_point[i])
			progressive = progressive or (m > .04 and m < .96)
			amount += m
			minimum = minf(minimum, m)
			maximum = maxf(maximum, m)
			if absf(car.w_long_friction[i] - (1.-m*.21)) > .0001:
				mismatch += 1
		split = split or maximum - minimum > .7
		var muddy := amount > 1.
		if phases.is_empty() or phases.back() != muddy:
			phases.append(muddy)
	_check(split and progressive, "contatos independentes atravessam a margem")
	_check(mismatch == 0, "cada pneu usa a lama no próprio ponto de contato")
	_check(phases == [false,true,false], "grama, poça e grama na mesma passagem")
	_check(is_equal_approx(car.w_long_friction[0], 1.) and is_equal_approx(car.w_long_friction[3], 1.), "aderência recuperada na saída")


func _replication() -> void:
	var host := MatchSim.new()
	var client := MatchSim.new()
	for game in [host, client]:
		game.marsh = true
		game.add_car(0)
		game.add_car(1)
		game.start_kickoff()
		_check(game.cars[0].marsh and game.cars[1].marsh and game.ball_active, "barro e bola na saída")
	host.cars[0].reset(Transform3D(Basis.IDENTITY, Vector3(23., RL.CAR_SPAWN_REST_Z, 14.)))
	host.cars[0].vel = Vector3.FORWARD * 8.
	var buf := StreamPeerBuffer.new()
	host.write_snapshot(buf)
	buf.seek(0)
	client.read_snapshot(buf)
	var copy := CarPhysics.new()
	copy.copy_state_from(client.cars[0])
	_check(copy.marsh and not copy.port, "previsão do cliente herda o piso")
	var ctrl := CarControls.new()
	ctrl.throttle = .85
	ctrl.steer = .75
	for tick in 36:
		host.cars[0].step(ctrl,RL.DT)
		copy.step(ctrl,RL.DT)
	_check(copy.pos.distance_to(host.cars[0].pos) < .001, "mesma curva no host e na previsão")
	host._respawn_after_demo(0)
	_check(host.cars[0].marsh and not host.cars[0].is_demoed, "renascer preserva a superfície")
	copy.copy_state_from(CarPhysics.new())
	_check(not copy.marsh, "trocar a origem da previsão desliga a lama")


func _run() -> void:
	var maps: GDScript = load("res://scripts/maps.gd")
	_mode(maps,root.get_node("Net"))
	_mask(maps)
	_drift()
	_crossing()
	_replication()
	print("marsh_test: ", checks-failures, "/", checks)
	quit(0 if failures == 0 else 1)
