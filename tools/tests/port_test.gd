extends SceneTree
## godot --headless --path . --script res://tools/tests/port_test.gd
var checks := 0
var failed := 0


func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		print("FALHA ", msg)


func _init() -> void:
	var sim := _match()
	_check(sim.battle_only and not sim.ball_active, "sem bola")
	for side in [-1, 1]:
		_check(ArenaSDF.dist(Vector3(0, 3, side * (PortLayout.HZ + .1)), true) < 0, "fundo fechado")
		_check(ArenaSDF.dist(Vector3(0, 3, side * 61), true) > 1.0, "área atrás do antigo gol")
		_check(ArenaSDF.dist(Vector3(side * 50, 3, 0), true) > 1.0, "lateral ampliada")
		_check(ArenaSDF.dist(Vector3(side * 50, 3, 0)) < 0, "lateral original")
		_check(ArenaSDF.dist(Vector3(0, 2, side * (RL.ARENA_HALF_Z + .5))) > 0, "gol original")
		for spot: Vector2 in PortLayout.START + PortLayout.RETURN:
			var p := PortLayout.spawn(spot, side < 0).origin
			_check(ArenaSDF.inside_flat_area(p, 2, true) and PortLayout.nearby(p) == -1, "largada/volta " + str(p))
	_pads(sim)
	_impact(sim.cars[0])
	_weapons()
	print("port_test: %d/%d" % [checks - failed, checks])
	quit(1 if failed else 0)


func _match() -> MatchSim:
	var m := MatchSim.new()
	m.use_port()
	m.add_car(0)
	m.add_car(1)
	m.start_kickoff()
	m.state = MatchSim.State.PLAYING
	m.events.clear()
	return m


func _pads(sim: MatchSim) -> void:
	_check(sim.pad_pos.size() == 54 and sim.pad_big.count(true) == 10, "quantidade de boosts")
	for i in sim.pad_pos.size():
		var p := sim.pad_pos[i]
		_check(ArenaSDF.inside_flat_area(p, 2.1, true) and PortLayout.nearby(p) == -1, "boost livre " + str(p))
		_check(sim.pad_pos.count(p) == 1 and sim.pad_pos.has(-p), "boost espelhado " + str(i))
		sim.cars[0].reset(Transform3D(Basis.IDENTITY, p + Vector3.UP * .17), 0)
		sim._update_pads(RL.DT)
		_check(sim.pad_timer[i] > 0 and sim.cars[0].boost == (100 if sim.pad_big[i] else 12), "coleta " + str(i))
	var copy := _match()
	var packet := StreamPeerBuffer.new()
	sim.combat.slots[1].hp = 36
	sim.write_snapshot(packet)
	packet.seek(0)
	copy.read_snapshot(packet)
	_check(packet.get_available_bytes() == 0 and copy.combat.slots[1].hp == 36, "snapshot completo")
	for k in sim.pad_timer.size():
		_check(absf(copy.pad_timer[k] - sim.pad_timer[k]) <= .051, "recarga em rede " + str(k))
	sim._update_pads(11.0)
	_check(sim.pad_timer.count(0.0) == 54, "recarga de todos os boosts")


func _impact(car: CarPhysics) -> void:
	var drive := CarControls.new()
	drive.throttle = 1.0
	drive.boost = true
	for box: AABB in PortLayout.BOXES:
		var center := box.get_center()
		center.y = .17
		var v := Vector3.RIGHT if box.size.x < box.size.z else Vector3.BACK
		_check(ArenaSDF.dist(center) > 0, "sem caixa no futebol")
		_check(ArenaSDF.dist(center, true) < 0, "caixa no porto")
		for dir: Vector3 in [v, -v]:
			car.reset(Transform3D(Basis.looking_at(dir), center - dir * 5), 100)
			car.vel = dir * RL.CAR_MAX_SPEED
			var closest := 5.0
			for tick in 60:
				car.step(drive, RL.DT)
				closest = minf(closest, (center - car.pos).dot(dir))
			_check(closest > 1.65 and closest < 3.0, "impacto com " + str(center) + " a " + str(closest))


func _weapons() -> void:
	var fire := CarControls.new()
	fire.gun = true
	fire.bazooka = true
	for cover in [true, false]:
		var m := _match()
		var z := -3.0 if cover else 13.0
		m.cars[0].reset(Transform3D(Basis.looking_at(Vector3.RIGHT), Vector3(-21, .17, z)))
		m.cars[1].reset(Transform3D(Basis.IDENTITY, Vector3(-2, .17, z)))
		_check(m.combat.target(m, 0) == (-1 if cover else 1), "assistência")
		m.combat.step(m, [fire], RL.DT)
		_check(m.combat.slots[0].hit != cover, "metralhadora")
		for i in 70:
			m.combat.step(m, [], RL.DT)
		_check(m.events.size() == 1 and m.events[0].type == "blast", "detonação")
		_check(m.combat.slots[1].hp == (100 if cover else 32), "dano")
		if cover:
			_check(is_equal_approx(m.combat.slots[0].bomb.x, -12.8), "ponto de explosão")
	var corner := _match()
	var shot := corner.combat.slots[0]
	shot.bomb = Vector3(-13.0, .4, -9.09)
	shot.velocity = Vector3.RIGHT * CombatSim.BOMB_SPEED
	shot.flight = 60
	corner.combat.step(corner, [], RL.DT)
	_check(shot.flight == 0 and corner.events.size() == 1, "explosão imediata na quina")
