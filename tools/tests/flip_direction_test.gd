extends SceneTree
## godot --headless --path . --script res://tools/tests/flip_direction_test.gd

var checks := 0
var failed := 0


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		print("FALHA: ", label)


func _takeoff(direction: Vector3, moving: bool, c: CarControls, ticks: int) -> CarPhysics:
	var car := CarPhysics.new()
	car.reset(Transform3D(Basis.looking_at(direction), Vector3.UP * RL.CAR_SPAWN_REST_Z))
	var ground := CarControls.new()
	for i in 120:
		car.step(ground, RL.DT)
	if moving:
		ground.throttle = 1.0
		for i in 120:
			car.step(ground, RL.DT)
	for i in ticks:
		c.jump = i < 24
		car.step(c, RL.DT)
	return car


func _impulse(car: CarPhysics, c: CarControls) -> Vector3:
	var before := car.vel
	c.jump = true
	car.step(c, RL.DT)
	return (car.vel - before).slide(Vector3.UP)


func _init() -> void:
	# W inclina o bico e acelera ao mesmo tempo. Teste antes, durante e
	# depois da vertical, inclusive a partir de uma orientação arbitrária.
	for direction: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3(-3, 0, 4).normalized()]:
		for moving in [false, true]:
			for ticks in [36, 62, 64, 80, 100, 120]:
				var w := CarControls.new()
				w.throttle = 1.0
				w.pitch = -1.0
				var car := _takeoff(direction, moving, w, ticks)
				var label := "%s, em movimento=%s, tick %d" % [direction, moving, ticks]
				if ticks == 100:
					_check(car.forward().dot(direction) < -0.95, "bico para trás " + label)
				var predicted := CarPhysics.new()
				predicted.copy_state_from(car)
				var impulse := _impulse(car, w)
				_check(car.has_flipped and impulse.distance_to(direction * RL.FLIP_INITIAL_VEL_SCALE) < 0.02, "W " + label)
				_check(_impulse(predicted, w).distance_to(impulse) < 0.002, "previsão " + label)

	# No mesmo salto invertido, troque as teclas só no segundo pulo.
	for input: Vector2 in [Vector2.UP, Vector2.LEFT, Vector2.RIGHT, Vector2(1, 1), Vector2.ZERO]:
		var c := CarControls.new()
		c.pitch = -1.0
		c.throttle = 1.0
		var car := _takeoff(Vector3.FORWARD, false, c, 100)
		c.pitch = -input.y
		c.throttle = input.y
		c.steer = input.x
		c.yaw = input.x
		var impulse := _impulse(car, c)
		if input == Vector2.ZERO:
			_check(car.has_double_jumped and not car.has_flipped, "pulo neutro")
		else:
			var expected := Vector3(input.x, 0, -input.y).normalized()
			_check(car.has_flipped and impulse.normalized().dot(expected) > 0.99, "direção " + str(input))

	# Um giro lateral intencional precisa mudar a frente do segundo pulo.
	var turn := CarControls.new()
	turn.yaw = 1.0
	var turned := _takeoff(Vector3.FORWARD, false, turn, 96)
	var nose := turned.forward().slide(Vector3.UP).normalized()
	turn.yaw = 0.0
	turn.pitch = -1.0
	_check(nose.dot(Vector3.FORWARD) < 0.0 and _impulse(turned, turn).normalized().dot(nose) > 0.99, "curva no ar")
	print("flip_direction_test: ", checks - failed, "/", checks)
	quit(0 if failed == 0 else 1)
