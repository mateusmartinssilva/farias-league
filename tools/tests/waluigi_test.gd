extends SceneTree
## godot --headless --path . --script res://tools/tests/waluigi_test.gd
var race
var checks := 0
var bad := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		bad += 1
		if bad <= 10:
			print("FALHA ", why)


func _run() -> void:
	race = load("res://scripts/kart_race.gd").new("waluigi")
	var track = race.track
	check(track.stadium and track.length > 650 and track.bridges.size() == 2, "perfil")
	for i in 6:
		race.add_car(i%2, "Piloto " + str(i), "octane.glb")
	race.lap_limit = 1
	race.rng.seed = 42
	race.restart_match()
	for i in 6:
		var car = race.cars[i]
		check(track.is_road(race.xz(car.pos)) and race.slots[i].meters < 0, "largada")
	check(race.boxes.size() == 4, "quatro caixas")
	for p in race.boxes:
		check(track.is_road(race.xz(p)), "caixa na pista")
	for lateral in [-2.0, 0., 2.0]:
		var last: float = track.height_at(track.point(0, lateral))
		for i in range(1, 6624):
			var at := i*.1
			var p: Vector2 = track.point(at, lateral)
			var y: float = track.height_at(p, at)
			check(not track.is_blocked(p, at) and absf(y - last) < .22, "continuidade em " + str(at))
			last = y
	for crossing in [[Vector2(20.31,-32.4),60.0,188.0],[Vector2(.06,52.65),470.,621.]]:
		_crossing(crossing[0], crossing[1], crossing[2])
	race.restart_match()
	for tick in 150*120:
		var commands := []
		for i in 6:
			commands.append(race.bot_controls(i, 1))
		race.step(commands)
		if race.state == MatchSim.State.GAME_OVER or race.finish_left == 0:
			break
	for i in 6:
		var s = race.slots[i]
		print(i," : ",snappedf(s.meters,.01)," m em ",snappedf(s.finish,.01)," s")
		check(s.finish > 0 and s.laps == 1, "bot " + str(i))
	print("waluigi_test: ", checks-bad, "/", checks)
	quit(1 if bad else 0)


func _crossing(p: Vector2, low: float, high: float) -> void:
	for i in 2:
		var at := high if i else low
		race.cars[i].pos = race._floor_pos(p, at) + Vector3.UP * .17
		race.slots[i].s = at
	var a = race.cars[0]
	var b = race.cars[1]
	check(b.pos.y - a.pos.y > 3.0, "dois níveis")
	race.slots[1].scale = 3.
	race._contacts()
	check(not a.is_demoed, "não esmagar sob a ponte")
	check(race._at_point(1, b.pos) == -1, "não atravessar a ponte com tiro")
	race.bananas.clear()
	race.bananas.append({"pos":b.pos, "ttl":10., "owner":1})
	race._hazards(.01)
	check(race.slots[0].slip == 0, "banana no piso certo")
