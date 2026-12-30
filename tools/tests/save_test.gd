extends SceneTree

func _init() -> void:
	var sim := MatchSim.new()
	sim.add_car(0, "Azul")
	sim.restart_match()
	sim.state = MatchSim.State.PLAYING
	sim.ball_active = true
	# Bola indo para o gol azul (+Z); carro azul parado na frente do gol, de frente para a bola
	sim.ball.reset(Vector3(0, RL.BALL_RADIUS, 42.0))
	sim.ball.vel = Vector3(0, 0, 15.0)
	var car := sim.cars[0]
	car.reset(Transform3D(Basis(), Vector3(0, RL.CAR_SPAWN_REST_Z, 46.0)), 33.0)
	print("heading in before: ", sim._heading_into_goal(sim.ball.pos, sim.ball.vel, 1.0))
	var saves := 0
	for i in 120:
		sim.step([CarControls.new()], RL.DT)
		for e in sim.events:
			if e["type"] == "save":
				saves += 1
		sim.events.clear()
	print("SAVE events: ", saves, " ball vel after: ", sim.ball.vel, " score: ", sim.score)
	quit()
