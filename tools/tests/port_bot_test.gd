extends SceneTree
## godot --headless --path . --script res://tools/tests/port_bot_test.gd

var checks := 0
var failures := 0


func _init() -> void:
	_flank()
	_enemy_and_boost()
	_skirmish()
	print("port_bot_test: ", checks - failures, "/", checks)
	quit(0 if failures == 0 else 1)


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FALHA: ", label)


func _arena(count: int) -> MatchSim:
	var sim := MatchSim.new()
	sim.use_port()
	for i in count:
		sim.add_car(i % 2)
	sim.restart_match()
	sim.state = MatchSim.State.PLAYING
	return sim


func _flank() -> void:
	var sim := _arena(2)
	var brain := BotBrain.new(sim, BotBrain.Level.MEDIUM)
	brain.add_bot(0)
	# Um adversário logo atrás de cada contêiner. O bot precisa contorná-lo
	# para disparar, mesmo quando começa de frente para a face mais comprida.
	for box: AABB in PortLayout.BOXES:
		sim.restart_match()
		sim.state = MatchSim.State.PLAYING
		brain.add_bot(0)
		var axis := Vector3.RIGHT if box.size.x < box.size.z else Vector3.BACK
		var center := box.get_center()
		center.y = RL.CAR_SPAWN_REST_Z
		sim.cars[0].reset(Transform3D(Basis.looking_at(axis), center - axis * 9.), 60.)
		sim.cars[1].reset(Transform3D(Basis.looking_at(-axis), center + axis * 9.), 60.)
		sim.cars[0].is_on_ground = true
		var first := brain.controls(0)
		_check(not first.gun and not first.bazooka and absf(first.steer) > .1, "inicia o desvio sem desperdiçar munição")
		var clear_shot := false
		for tick in 6 * RL.TICK_RATE:
			var c := brain.controls(0)
			if c.gun:
				clear_shot = not PortLayout.blocked(sim.cars[0].pos, sim.cars[1].pos)
				break
			sim.step([c, null])
			sim.events.clear()
		_check(clear_shot, "alcança linha de tiro em %s" % center)


func _enemy_and_boost() -> void:
	var sim := _arena(4)
	var brain := BotBrain.new(sim, BotBrain.Level.HARD)
	brain.add_bot(0)
	sim.cars[0].pos = Vector3(0, .17, 0)
	sim.cars[0].basis = Basis.looking_at(Vector3.RIGHT)
	sim.cars[1].pos = Vector3(18, .17, 0)
	sim.cars[3].pos = Vector3(0, .17, 17)
	_check(brain._enemy(0, -1) == 3, "prioriza o inimigo visível")
	var big := sim.pad_pos[0]
	sim.cars[0].pos = big + Vector3.RIGHT * 10.
	_check(brain._pad_on_way(sim.cars[0], big) == 0, "busca boost no caminho")
	sim.pad_timer[0] = 4.0
	_check(brain._pad_on_way(sim.cars[0], big) != 0, "ignora boost em recarga")


func _skirmish() -> void:
	var sim := _arena(6)
	var brain := BotBrain.new(sim, BotBrain.Level.MEDIUM)
	for i in sim.cars.size():
		brain.add_bot(i)
	var boosted := false
	var collected := false
	for tick in 16 * RL.TICK_RATE:
		var controls := []
		for i in sim.cars.size():
			var c := brain.controls(i)
			boosted = boosted or c.boost
			controls.append(c)
		sim.step(controls)
		for event in sim.events:
			collected = collected or event["type"] == "pad"
		sim.events.clear()
	_check(boosted and collected, "recolhe e usa boost no porto")
	_check(sim.score[0] + sim.score[1] > 0, "há eliminações no 3x3")
