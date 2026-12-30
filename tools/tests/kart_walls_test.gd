extends SceneTree
## godot --headless --path . --script res://tools/tests/kart_walls_test.gd
var race
var checks := 0
var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		print("FALHA ", why)


func _run() -> void:
	race = load("res://scripts/kart_race.gd").new("waluigi")
	race.add_car(0, "Piloto", "octane.glb")
	var track = race.track
	# Faixas de terra onde antes se batia no limite simétrico da pista.
	for sample: Vector2 in [Vector2(43, 5), Vector2(90, -5.3), Vector2(120, 5),
			Vector2(220, 4.4), Vector2(240, -4.7), Vector2(310, 5.4),
			Vector2(440, 4.7), Vector2(530, -5.1), Vector2(570, 4.8)]:
		for k in range(-5, 6):
			var at := sample.x + k * .1
			var p: Vector2 = track.point(at, sample.y)
			check(track.is_road(p, at) and not track.is_blocked(p, at), "terra em " + str(at))
		_slide(sample.x, signf(sample.y))
	for at in [188., 621.]:
		for side in [-1., 1.]:
			check(track.is_blocked(track.point(at, 4. * side), at), "guarda-corpo em " + str(at))
	print("kart_walls_test: ", checks-failed, "/", checks)
	quit(1 if failed else 0)


func _edge(at: float, side: float) -> Vector2:
	for k in range(1, 451):
		var p: Vector2 = race.track.point(at, k * .02 * side)
		if race.track.is_blocked(p, at):
			return race.track.point(at, (k-1) * .02 * side)
	check(false, "sem limite em " + str(at))
	return Vector2.ZERO


func _slide(at: float, side: float) -> void:
	race.restart_match()
	var car = race.cars[0]
	var p := _edge(at, side)
	var tangent := (_edge(at + .6, side) - _edge(at - .6, side)).normalized()
	var outward := Vector2(-tangent.y, tangent.x) * side
	var velocity := tangent * 10. + outward * 4.
	var direction := Vector3(velocity.x, 0, velocity.y)
	race.slots[0].s = at
	car.pos = race._floor_pos(p, at) + Vector3.UP * RL.CAR_SPAWN_REST_Z
	car.basis = Basis.looking_at(direction.normalized())
	car.vel = direction
	var c := CarControls.new()
	c.throttle = 1
	c.jump = true
	race.drive(0, c, RL.DT)
	check(car.vel.y > 0, "pulo junto à borda em " + str(at))
	check(race.xz(car.vel).dot(tangent) > 8.5, "velocidade tangente em " + str(at))
	for k in 12:
		race.drive(0, c, RL.DT)
		check(not race.track.is_blocked(race.xz(car.pos), at), "atravessou a borda em " + str(at))
	check((race.xz(car.pos) - p).dot(tangent) > .65, "deslizar em " + str(at))
