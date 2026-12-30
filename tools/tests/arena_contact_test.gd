extends SceneTree
## godot --headless --path . --script res://tools/tests/arena_contact_test.gd
## Compara os atalhos da colisão com as amostras completas, inclusive nos limites.


func _init() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 48120
	var car := CarPhysics.new()
	var skipped := 0
	var contacts := 0
	for i in 10000:
		car.basis = Basis.from_euler(Vector3(rng.randf_range(-PI, PI), rng.randf_range(-PI, PI), rng.randf_range(-PI, PI)))
		var y := rng.randf_range(-0.05, 1.2)
		match i % 3:
			1: y = RL.ARENA_HEIGHT - y
			2: y = rng.randf_range(0.0, RL.ARENA_HEIGHT)
		car.pos = Vector3(rng.randf_range(-RL.ARENA_HALF_X, RL.ARENA_HALF_X), y,
				rng.randf_range(-RL.ARENA_HALF_Z - RL.GOAL_DEPTH, RL.ARENA_HALF_Z + RL.GOAL_DEPTH))
		if car._clear_of_arena():
			skipped += 1
			for point in car._hit_points:
				if ArenaSDF.dist(car.pos + car.basis * point) <= 0.0:
					printerr("Colisão ignorada na amostra ", i)
					quit(1)
					return
		# Compare também o piso, as rampas, os cantos e a entrada dos gols.
		var p := Vector3(car.pos.x, rng.randf_range(-1.01, 1.01), car.pos.z)
		if ArenaSDF.normal(p) != _full_normal(p):
			printerr("Normal alterada em ", p)
			quit(1)
			return
		contacts += 1
	print("arena_contact_test: ", skipped, " caixas livres verificadas, ", contacts, " normais idênticas")
	quit(0 if skipped > 0 and skipped < contacts else 1)


static func _full_normal(p: Vector3) -> Vector3:
	const E := 0.002
	var n := Vector3(
		ArenaSDF.dist(p + Vector3(E, 0, 0)) - ArenaSDF.dist(p - Vector3(E, 0, 0)),
		ArenaSDF.dist(p + Vector3(0, E, 0)) - ArenaSDF.dist(p - Vector3(0, E, 0)),
		ArenaSDF.dist(p + Vector3(0, 0, E)) - ArenaSDF.dist(p - Vector3(0, 0, E)))
	var length := n.length()
	return n / length if length >= 1e-9 else Vector3.UP
