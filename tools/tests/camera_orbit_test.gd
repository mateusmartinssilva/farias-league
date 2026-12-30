extends SceneTree
## godot --headless --path . --script res://tools/tests/camera_orbit_test.gd


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	physics_interpolation = false
	root.size = Vector2i(1600, 900)
	root.get_node("Settings").reset_camera()
	root.get_node("Settings").stick_sensitivity = 1.0
	var car = load("res://scripts/car.gd").new()
	var ball := Node3D.new()
	root.add_child(car)
	root.add_child(ball)
	var total := 0
	var failures := 0
	car.physics.is_on_ground = true
	for mode in 4:
		var tracking := (mode & 1) != 0
		var wall := (mode & 2) != 0
		car.position = Vector3(RL.ARENA_HALF_X - 0.5, 8, 0) if wall else Vector3.UP
		car.basis = Basis(Vector3.BACK, PI * 0.5) if wall else Basis.IDENTITY
		ball.position = car.position + Vector3(-9, 6, 0)
		for stick in [false, true]:
			for side in [-1, 1]:
				for fps in [30, 60, 144]:
					var cam = load("res://scripts/game_camera.gd").new()
					root.add_child(cam)
					cam.target = car
					cam.ball = ball
					cam.ball_cam = tracking
					cam.make_current()
					total += 1
					if not _orbit(cam, car, stick, side, fps):
						failures += 1
						print("FALHA parede=", wall, " ball_cam=", tracking, " stick=", stick, " lado=", side, " fps=", fps)
					cam.free()
	ball.free()
	car.free()
	print("camera_orbit_test: ", total - failures, "/", total)
	quit(0 if failures == 0 else 1)


func _orbit(cam: Camera3D, car: Node3D, stick: bool, side: int, fps: int) -> bool:
	var dt := 1.0 / fps
	var input := root.get_node("GameInput")
	var action := "look_right" if side > 0 else "look_left"
	cam._process(dt)
	var start := cam.transform
	var axis := Vector3.UP if cam.ball_cam else car.basis.y
	var step := -side * TAU * dt
	var sum := 0.0
	var valid := true
	if stick:
		Input.action_press(action)
	# Três voltas e mais um trecho. A posição final sozinha não detecta um batente.
	var frames := 3 * fps + roundi(fps * 0.75)
	for i in frames:
		if not stick:
			input.mouse_look = Vector2(-step / 0.004, 0)
		var before := (car.position - cam.position).slide(axis)
		var view := -cam.basis.z
		cam._process(dt)
		var after := (car.position - cam.position).slide(axis)
		var change := before.signed_angle_to(after, axis)
		sum += change
		if absf(change - step) > 0.001 or not cam.transform.is_finite():
			valid = false
		# Cruzar a direção da bola durante o giro não pode puxar a mira.
		if i >= fps and view.angle_to(-cam.basis.z) > absf(step) * 1.5:
			valid = false
	if stick:
		Input.action_release(action)
	if not valid or absf(sum - step * frames) > 0.002:
		print("Giro medido em graus: ", rad_to_deg(sum))
		return false
	# De 3/4 de volta, volte pelo quarto de volta restante, sem desfazer o giro.
	var back := 0.0
	for i in 3 * fps:
		var before := (car.position - cam.position).slide(axis)
		cam._process(dt)
		var after := (car.position - cam.position).slide(axis)
		back += absf(before.signed_angle_to(after, axis))
	return back < PI and cam.position.distance_to(start.origin) < 0.002 \
			and cam.basis.z.angle_to(start.basis.z) < 0.002
