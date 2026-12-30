extends SceneTree
## Explosão do gol: carro perto da bola deve sair voando para longe e para cima.
## godot --headless --path . --script res://tools/tests/blast_test.gd

func _init() -> void:
	var sim := MatchSim.new()
	var near := sim.add_car(0, "perto")
	var far := sim.add_car(1, "longe")
	sim.restart_match()
	sim.state = MatchSim.State.PLAYING
	sim.cars[near].reset(Transform3D(Basis.IDENTITY, Vector3(0, RL.CAR_SPAWN_REST_Z, -46.0)), 0.0)
	sim.cars[far].reset(Transform3D(Basis.IDENTITY, Vector3(0, RL.CAR_SPAWN_REST_Z, 0.0)), 0.0)
	sim.ball.reset(Vector3(0, 1.5, -51.0))
	sim.ball.vel = Vector3(0, 0, -10)
	var goal_tick := -1
	var max_h := [0.0, 0.0]
	for n in 600:
		sim.step([CarControls.new(), CarControls.new()], RL.DT)
		for e in sim.events:
			if e["type"] == "goal":
				goal_tick = n
				print("GOL no tick ", n, " carro perto v=", sim.cars[near].vel)
		sim.events.clear()
		if goal_tick >= 0:
			max_h[0] = maxf(max_h[0], sim.cars[near].pos.y)
			max_h[1] = maxf(max_h[1], sim.cars[far].pos.y)
			if n - goal_tick in [1, 12, 60]:
				print("  +%d ticks: perto pos=%s v=%s" % [n - goal_tick, sim.cars[near].pos, sim.cars[near].vel])
	print("altura máxima: perto %.1f m, longe %.1f m" % max_h)
	quit()
