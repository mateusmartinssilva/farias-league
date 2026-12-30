extends SceneTree
## godot --headless --path . --script res://tools/tests/battle_bot_test.gd

var failures := 0


func _init() -> void:
	_targeting()
	_skirmish(1, BotBrain.Level.EASY)
	_skirmish(3, BotBrain.Level.MEDIUM)
	_skirmish(1, BotBrain.Level.HARD)
	print("battle_bot_test: ", failures, " falhas")
	quit(0 if failures == 0 else 1)


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FALHA: ", label)


func _arena(per_team: int) -> MatchSim:
	var sim := MatchSim.new()
	sim.twisted_metal = true
	sim.battle_only = true
	for team in 2:
		for k in per_team:
			sim.add_car(team)
	sim.restart_match()
	return sim


func _targeting() -> void:
	var sim := _arena(2)
	var brain := BotBrain.new(sim, BotBrain.Level.HARD)
	brain.add_bot(0)
	for i in sim.cars.size():
		sim.cars[i].reset(Transform3D(Basis.IDENTITY, Vector3(0, RL.CAR_SPAWN_REST_Z, 0)))
		sim.cars[i].is_on_ground = true
	sim.cars[1].pos.z = -3.0  # aliado
	sim.cars[2].pos.z = -6.0
	sim.cars[3].pos.x = 10.0
	var c := brain.controls(0)
	_check(not c.gun and not c.bazooka and c.throttle == 0.0, "aguarda o início")
	sim.state = MatchSim.State.PLAYING
	sim.combat.slots[2].shield = CombatSim.SHIELD
	sim.ball.pos = Vector3(-10, 0, 0)
	c = brain.controls(0)
	_check(not c.gun and not c.bazooka and c.steer > .5, "vira para o adversário vulnerável")
	sim.cars[3].is_demoed = true
	sim.combat.slots[2].shield = 0
	c = brain.controls(0)
	_check(c.gun and c.bazooka and absf(c.steer) < .1, "troca de alvo e dispara")
	sim.cars[0].is_demoed = true
	c = brain.controls(0)
	_check(not c.gun and not c.bazooka and c.throttle == 0.0, "aguarda reaparecimento")


func _skirmish(per_team: int, level: int) -> void:
	var sim := _arena(per_team)
	var brain := BotBrain.new(sim, level)
	for i in sim.cars.size():
		brain.add_bot(i)
	var gun := false
	var bomb := false
	var boost := false
	var respawn := false
	for tick in 18 * 120:
		var controls := []
		for i in sim.cars.size():
			var c := brain.controls(i)
			gun = gun or c.gun
			bomb = bomb or c.bazooka
			boost = boost or c.boost
			controls.append(c)
		sim.step(controls)
		for e in sim.events:
			respawn = respawn or e["type"] == "respawn"
		sim.events.clear()
	var label: String = BotBrain.LEVEL_NAMES[level]
	_check(gun and bomb, "usa as duas armas no " + label)
	_check(boost == (level != BotBrain.Level.EASY), "uso de boost no " + label)
	_check(respawn and sim.score[0] + sim.score[1] > 0, "elimina e reaparece no " + label)
