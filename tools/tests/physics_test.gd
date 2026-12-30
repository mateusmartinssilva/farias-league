extends SceneTree
## Teste automático da física (roda sem janela).
## godot --headless --path . --script res://tools/tests/physics_test.gd

func settle(car: CarPhysics, t: Transform3D) -> void:
	car.reset(t)
	var c := CarControls.new()
	for i in 240:
		car.step(c, RL.DT)


func run(car: CarPhysics, c: CarControls, ticks: int) -> void:
	for i in ticks:
		car.step(c, RL.DT)


func _init() -> void:
	var spawn := RL.spawn_transform(4, false)
	var car := CarPhysics.new()
	settle(car, spawn)
	print("REST y=%.4f (RL 0.17) rodas=%d" % [car.pos.y, car.num_wheels_contact])

	var c := CarControls.new()
	c.throttle = 1.0
	run(car, c, 120 * 4)
	print("THROTTLE max %.0f uu/s (RL 1410)" % [car.vel.length() / RL.UU])
	c.throttle = 0.0
	var v0 := car.vel.length()
	run(car, c, 120)
	print("COAST %.0f uu/s² (RL 525)" % [(v0 - car.vel.length()) / RL.UU])
	c.throttle = -1.0
	v0 = car.vel.length()
	run(car, c, 30)
	print("BRAKE %.0f uu/s² (RL 3500)" % [(v0 - car.vel.length()) / 0.25 / RL.UU])

	# Curva
	car.reset(Transform3D(Basis.IDENTITY, Vector3(0, RL.CAR_SPAWN_REST_Z, 0)))
	c = CarControls.new()
	c.throttle = 0.6
	c.steer = 1.0
	run(car, c, 120 * 6)
	print("TURN %.0f uu/s raio %.0f uu (RL ~454 a ~1078 uu/s)" % [car.vel.length() / RL.UU, car.vel.length() / maxf(absf(car.ang_vel.y), 1e-4) / RL.UU])

	# Pulo segurando
	settle(car, spawn)
	c = CarControls.new()
	c.jump = true
	var max_y := 0.0
	var t_peak := 0.0
	for i in 240:
		car.step(c, RL.DT)
		if car.pos.y > max_y:
			max_y = car.pos.y
			t_peak = i * RL.DT
	print("JUMP (segurando) altura máx %.0f uu acima do repouso em %.2fs" % [(max_y - RL.CAR_SPAWN_REST_Z) / RL.UU, t_peak])

	# Pulo duplo
	settle(car, spawn)
	c = CarControls.new()
	max_y = 0.0
	for i in 300:
		c.jump = i < 24 or (i >= 30 and i < 32)
		car.step(c, RL.DT)
		max_y = maxf(max_y, car.pos.y)
	print("DOUBLE JUMP altura máx %.0f uu" % [(max_y - RL.CAR_SPAWN_REST_Z) / RL.UU])

	# Flip para frente parado
	settle(car, spawn)
	c = CarControls.new()
	var vf := 0.0
	for i in 120:
		c.jump = i < 3 or (i >= 12 and i < 14)
		c.pitch = -1.0 if i >= 12 else 0.0
		car.step(c, RL.DT)
		if i == 14:
			vf = car.vel.dot(Vector3(car.forward().x, 0, car.forward().z).normalized())
	print("FLIP frente: velocidade horizontal logo após = %.0f uu/s (RL ~500)  flipou=%s" % [vf / RL.UU, car.has_flipped])

	# Boost do zero
	settle(car, spawn)
	c = CarControls.new()
	c.boost = true
	car.boost = 100.0
	var t_ss := -1.0
	for i in 120 * 4:
		car.step(c, RL.DT)
		if t_ss < 0.0 and car.is_supersonic:
			t_ss = i * RL.DT
	print("BOOST: supersônico em %.2fs, boost restante %.1f (gasta 33.3/s)" % [t_ss, car.boost])

	# Ar: pitch total por 1 s a partir de parado no ar
	car.reset(Transform3D(Basis.IDENTITY, Vector3(0, 10, 0)))
	c = CarControls.new()
	c.pitch = 1.0
	run(car, c, 30)
	print("AIR pitch: vel. angular após 0.25s = %.2f rad/s (accel RL 12.46 rad/s² com amortecimento)" % [car.ang_vel.length()])

	# Bola quicando
	var sim := MatchSim.new()
	sim.ball.reset(Vector3(0, 10, 0))
	var last_vy := 0.0
	var bounces := []
	for i in 600:
		var vy_before := sim.ball.vel.y
		sim.ball.integrate_velocity(RL.DT)
		sim.ball.collide_world()
		if vy_before < -1.0 and sim.ball.vel.y > 0.0:
			bounces.append(-sim.ball.vel.y / vy_before)
		sim.ball.clamp_and_integrate_position(RL.DT)
	print("BALL bounce ratios: %s (RL 0.6)" % [str(bounces.slice(0, 3))])

	# Carro chutando a bola a ~1400 uu/s
	sim = MatchSim.new()
	sim.training_mode = true
	var idx := sim.add_car(0, "A")
	sim.start_kickoff()
	sim.state = MatchSim.State.PLAYING
	sim.cars[idx].reset(Transform3D(Basis.IDENTITY, Vector3(0, RL.CAR_SPAWN_REST_Z, 25)))
	sim.ball.reset(Vector3(0, RL.BALL_REST_Z, 0))
	c = CarControls.new()
	c.throttle = 1.0
	var max_ball := 0.0
	var car_speed_at_hit := 0.0
	for i in 120 * 5:
		var before := sim.ball.vel.length()
		sim.step([c])
		if before < 0.1 and sim.ball.vel.length() > 0.1:
			car_speed_at_hit = sim.cars[idx].vel.length()
		max_ball = maxf(max_ball, sim.ball.vel.length())
	print("HIT: carro a %.0f uu/s -> bola %.0f uu/s" % [car_speed_at_hit / RL.UU, max_ball / RL.UU])

	# Demolição: carro supersônico contra adversário parado
	sim = MatchSim.new()
	sim.training_mode = true
	var a := sim.add_car(0, "A")
	var b := sim.add_car(1, "B")
	sim.start_kickoff()
	sim.state = MatchSim.State.PLAYING
	sim.ball_active = false
	sim.cars[a].reset(Transform3D(Basis.IDENTITY, Vector3(0, RL.CAR_SPAWN_REST_Z, 40)))
	sim.cars[a].boost = 100
	sim.cars[b].reset(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0, RL.CAR_SPAWN_REST_Z, -10)))
	c = CarControls.new()
	c.throttle = 1.0
	c.boost = true
	var demo := false
	for i in 120 * 5:
		sim.step([c, CarControls.new()])
		for e in sim.events:
			if e["type"] == "demo":
				demo = true
		sim.events.clear()
		if demo:
			break
	print("DEMO aconteceu: %s (B demolido: %s)" % [demo, sim.cars[b].is_demoed])

	# Pads
	sim = MatchSim.new()
	sim.training_mode = true
	a = sim.add_car(0, "A")
	sim.start_kickoff()
	sim.state = MatchSim.State.PLAYING
	var pad: Vector3 = sim.pad_pos[0]
	sim.cars[a].reset(Transform3D(Basis.IDENTITY, Vector3(pad.x, RL.CAR_SPAWN_REST_Z, pad.z)))
	sim.cars[a].boost = 10
	sim.step([CarControls.new()])
	print("PAD grande: boost %.0f (esperado 100), pad em cooldown %.1fs" % [sim.cars[a].boost, sim.pad_timer[0]])

	# Gol
	sim = MatchSim.new()
	sim.add_car(0, "A")
	sim.start_kickoff()
	sim.state = MatchSim.State.PLAYING
	sim.ball.reset(Vector3(0, 1.5, -48))
	sim.ball.vel = Vector3(0, 0, -15)
	for i in 120:
		sim.step([CarControls.new()])
	print("GOAL: placar %d x %d estado %d" % [sim.score[0], sim.score[1], sim.state])
	quit()
