extends SceneTree
## godot --headless --path . --script res://tools/tests/rear_view_test.gd

var checks := 0
var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		print("FALHA: ", what)


func _run() -> void:
	physics_interpolation = false
	root.size = Vector2i(1600, 900)
	root.get_node("Settings").reset_camera()
	var mouse := InputEventMouseButton.new()
	for btn in [MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		mouse.button_index = btn
		mouse.pressed = true
		_check(mouse.is_action("rear_view") == (btn == MOUSE_BUTTON_MIDDLE), "mapeamento do botão %d" % btn)
	var car = load("res://scripts/car.gd").new()
	var ball := Node3D.new()
	root.add_child(car)
	root.add_child(ball)
	car.physics.is_on_ground = true
	for tracking in [false, true]:
		for wall in [false, true]:
			car.position = Vector3(RL.ARENA_HALF_X - .4, 8, 0) if wall else Vector3.UP
			car.basis = Basis.looking_at(Vector3.UP, Vector3.LEFT) if wall else Basis(Vector3.UP, .7)
			ball.position = car.position + Vector3(-9, 3, 0)
			var cam = load("res://scripts/game_camera.gd").new()
			root.add_child(cam)
			cam.target = car
			cam.ball = ball
			cam.ball_cam = tracking
			cam.make_current()
			_hold(cam, car)
			cam.free()
	car.free()
	ball.free()
	print("rear_view_test: ", checks - failed, "/", checks)
	quit(0 if failed == 0 else 1)


func _hold(cam: Camera3D, car: Node3D) -> void:
	var controls := root.get_node("GameInput")
	var dt := 1.0 / 60.0
	var tracking: bool = cam.ball_cam
	var original := car.transform
	Input.action_press("throttle")
	Input.action_press("steer_right")
	controls.mouse_look = Vector2(206, 13)
	cam._process(dt)
	var free_view := cam.transform
	Input.action_press("rear_view")
	for i in 60:
		controls.mouse_look = Vector2(-50, 20)
		cam._process(dt)
	_check((-cam.basis.z).dot(car.basis.z) > .85, "olha para a traseira do carro mesmo com a bola de lado")
	_check((cam.position - car.position).dot(-car.basis.z) > 1.0, "câmera fica à frente")
	_check(cam.is_position_in_frustum(car.position), "carro enquadrado inclusive na parede")
	var c: CarControls = controls.read_controls(true)
	_check(c.throttle == 1 and c.steer == 1 and not c.gun and not c.boost and not c.jump, "controles independentes")
	_check(car.transform == original and tracking == cam.ball_cam, "carro e modo inalterados")
	Input.action_release("rear_view")
	cam._process(dt)
	_check(cam.transform.is_equal_approx(free_view), "restaura ângulo livre imediatamente")
	cam.rear_allowed = false
	Input.action_press("rear_view")
	cam._process(dt)
	_check(cam.transform.is_equal_approx(free_view), "não interfere na pausa ou em replays")
	Input.action_release("rear_view")
	Input.action_release("throttle")
	Input.action_release("steer_right")
