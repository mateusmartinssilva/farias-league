extends SceneTree
## Partidas só de bots, sem tela, para ver se eles jogam de verdade.
## godot --headless --path . --script res://tools/tests/bot_test.gd

func _init() -> void:
	_run("2x2 Médio x Médio", 2, BotBrain.Level.MEDIUM, BotBrain.Level.MEDIUM, 120.0)
	_run("1x1 Difícil (azul) x Fácil (laranja)", 1, BotBrain.Level.HARD, BotBrain.Level.EASY, 120.0)
	_run("1x1 Médio (azul) x Fácil (laranja)", 1, BotBrain.Level.MEDIUM, BotBrain.Level.EASY, 120.0)
	_run("1x1 Fácil x Fácil", 1, BotBrain.Level.EASY, BotBrain.Level.EASY, 120.0)
	quit()


func _run(title: String, per_team: int, lvl_blue: int, lvl_orange: int, secs: float) -> void:
	var sim := MatchSim.new()
	var brains := [BotBrain.new(sim, lvl_blue), BotBrain.new(sim, lvl_orange)]
	for team in 2:
		for k in per_team:
			var i := sim.add_car(team, "bot")
			brains[team].add_bot(i)
	sim.restart_match()
	var touches := PackedInt32Array()
	touches.resize(sim.cars.size())
	var upside := 0.0
	var still := 0.0
	var first_touch := -1.0
	var goals := 0
	var t0 := Time.get_ticks_msec()
	var ticks := int(secs * 120.0)
	for n in ticks:
		var controls := []
		for i in sim.cars.size():
			controls.append(brains[sim.car_team[i]].controls(i))
		sim.step(controls, RL.DT)
		for e in sim.events:
			if e["type"] == "ball_hit":
				touches[e["car"]] += 1
				if first_touch < 0.0:
					first_touch = n / 120.0
			elif e["type"] == "goal":
				goals += 1
			elif e["type"] == "kickoff":
				first_touch = -1.0 if goals == 0 else first_touch
		sim.events.clear()
		if sim.state == MatchSim.State.PLAYING:
			for c in sim.cars:
				if c.is_on_ground and c.basis.y.y < -0.5:
					upside += RL.DT
				if c.vel.length() < 0.5:
					still += RL.DT
	var ms := Time.get_ticks_msec() - t0
	print("== %s (%d s de jogo em %.1f s)" % [title, int(secs), ms / 1000.0])
	print("   placar azul %d x %d laranja | toques %s | primeiro toque %.2f s" % [sim.score[0], sim.score[1], touches, first_touch])
	for i in sim.cars.size():
		print("   carro %d (time %d): pontos %d  [gols, assist, defesas, grandes defesas, chutes, demolições] = %s" % [i, sim.car_team[i], sim.points[i], sim.stats[i]])
	print("   tempo de cabeça para baixo %.1f s | tempo parado (soma dos carros) %.1f s" % [upside, still])
