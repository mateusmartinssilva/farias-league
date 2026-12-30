extends SceneTree
## godot --headless --path . --script res://tools/tests/camera_test.gd
## Sobe com a física do jogo a 120 Hz e enquadra a cada dois ticks.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	physics_interpolation = false
	root.size = Vector2i(1600, 900)
	root.get_node("Settings").reset_camera()
	var car = load("res://scripts/car.gd").new()
	var cam = load("res://scripts/game_camera.gd").new()
	var ball := Node3D.new()
	root.add_child(car)
	root.add_child(ball)
	root.add_child(cam)
	cam.target = car
	cam.ball = ball
	cam.make_current()
	var failures := 0
	for tracking in [true, false]:
		cam.ball_cam = tracking
		for boost in [false, true]:
			for route in ["lateral", "canto", "fundo", "trave", "bola alta", "pulo"]:
				if not _climb(cam, car, ball, route, boost):
					print("FALHA: ", route, " ball_cam=", tracking, " boost=", boost)
					failures += 1
	cam.free()
	ball.free()
	car.free()
	print("camera_test: ", 24 - failures, "/24")
	quit(0 if failures == 0 else 1)


func _climb(cam: Camera3D, car: Node3D, ball: Node3D, route: String, boost: bool) -> bool:
	var start := Vector3(20, RL.CAR_SPAWN_REST_Z, 0)
	var dir := Vector3.RIGHT
	ball.position = Vector3.UP * RL.BALL_RADIUS
	match route:
		"canto":
			start = Vector3(21, RL.CAR_SPAWN_REST_Z, 31.24)
			dir = Vector3(1, 0, 1).normalized()
		"fundo", "trave":
			start = Vector3(18 if route == "fundo" else 9.6, RL.CAR_SPAWN_REST_Z, 31.2)
			dir = Vector3.BACK
		"bola alta":
			ball.position = Vector3(RL.ARENA_HALF_X - RL.BALL_RADIUS, 15, 0)
	var p: CarPhysics = car.physics
	p.reset(Transform3D(Basis.looking_at(dir), start), 100.0)
	var controls := CarControls.new()
	for i in 120:
		p.step(controls, RL.DT)
	controls.throttle = 1.0
	controls.boost = boost
	cam.snap()
	var screen := root.get_visible_rect()
	var jump := -1
	var outside := false
	for tick in 480:
		if route == "pulo" and jump < 0 and p.pos.y > 5.0:
			jump = tick
		controls.jump = jump >= 0 and tick - jump < 8
		p.step(controls, RL.DT)
		if tick % 2:
			continue
		car.transform = p.get_transform()
		var before := cam.position
		cam._process(2.0 * RL.DT)
		if tick > 0 and cam.position.distance_to(before) > 1.0:
			return false
		outside = outside or ArenaSDF.dist(cam.position) < -0.1
		if cam.ball_cam and (cam.is_position_behind(ball.position) or not screen.has_point(cam.unproject_position(ball.position))):
			return false
		for i in 8:
			var corner := Vector3(1 if i & 1 else -1, 1 if i & 2 else -1, 1 if i & 4 else -1)
			var point := car.transform * (RL.HITBOX_OFFSET + corner * RL.HITBOX_SIZE * 0.5)
			if -cam.to_local(point).z <= cam.near or not screen.has_point(cam.unproject_position(point)):
				return false
		if p.pos.y >= 17.6 or (jump >= 0 and tick - jump > 70):
			return outside or not cam.ball_cam
	return false
