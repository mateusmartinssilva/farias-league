extends SceneTree
## godot --headless --path . --script res://tools/tests/local_input_test.gd
## Injeta eventos reais no Input. Não exige controles físicos conectados.

var checks := 0
var failed := 0
var controls: Node
var keyboard: int


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	physics_interpolation = false
	Input.use_accumulated_input = false
	controls = root.get_node("GameInput")
	keyboard = controls.KEYBOARD
	var settings := root.get_node("Settings")
	settings.reset_camera()
	settings.stick_sensitivity = 1.0
	settings.stick_deadzone = 0.12
	controls._apply_deadzone()
	_check(keyboard == -1 and controls.ANY_DEVICE == -2, "IDs reservados")
	_driving()
	_weapons()
	_kart()
	_discard()
	_cameras()
	print("local_input_test: ", checks - failed, "/", checks)
	quit(0 if failed == 0 else 1)


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		print("FALHA: ", what)


func _key(code: Key, down: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	return event


func _mouse(button: MouseButton, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = down
	Input.parse_input_event(event)


func _button(id: int, button: JoyButton, down: bool) -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.device = id
	event.button_index = button
	event.pressed = down
	Input.parse_input_event(event)
	return event


func _axis(id: int, axis: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = id
	event.axis = axis
	event.axis_value = value
	Input.parse_input_event(event)


func _driving() -> void:
	# IDs não contíguos. O teclado envia eventos com device 0, como o primeiro controle.
	_key(KEY_W, true)
	_key(KEY_LEFT, true)
	_key(KEY_SHIFT, true)
	_mouse(MOUSE_BUTTON_RIGHT, true)
	_axis(0, JOY_AXIS_TRIGGER_LEFT, 0.525)
	_axis(0, JOY_AXIS_LEFT_X, 0.56)
	_axis(0, JOY_AXIS_LEFT_Y, 0.03)
	_button(0, JOY_BUTTON_B, true)
	_axis(3, JOY_AXIS_TRIGGER_RIGHT, 0.81)
	_axis(3, JOY_AXIS_LEFT_Y, 1.0)
	_button(3, JOY_BUTTON_RIGHT_SHOULDER, true)
	var keys: CarControls = controls.read_controls(false, keyboard)
	var a: CarControls = controls.read_controls(false, 0)
	var b: CarControls = controls.read_controls(false, 3)
	_check(keys.throttle == 1 and keys.pitch == -1 and keys.steer == -1, "W e seta esquerda")
	_check(keys.handbrake and keys.roll == -1 and keys.yaw == 0 and keys.jump and not keys.boost, "Shift e mouse")
	_check(is_equal_approx(a.throttle, -0.5) and is_equal_approx(a.steer, 0.5), "LT e direção com zona morta")
	_check(a.yaw == a.steer and a.pitch == 0 and a.boost and not a.jump and not a.handbrake, "eixos do controle 0")
	_check(is_equal_approx(b.throttle, 0.8) and b.pitch == 1 and b.roll == 1 and b.yaw == 0, "eixos do controle 3")
	_check(not b.boost and not b.jump and not b.handbrake, "controle 3 não recebe botões alheios")
	_key(KEY_W, false)
	_key(KEY_LEFT, false)
	_key(KEY_SHIFT, false)
	_mouse(MOUSE_BUTTON_RIGHT, false)
	_axis(0, JOY_AXIS_TRIGGER_LEFT, 0.0)
	_axis(0, JOY_AXIS_LEFT_X, 0.0)
	_axis(0, JOY_AXIS_LEFT_Y, 0.0)
	_button(0, JOY_BUTTON_B, false)
	_axis(3, JOY_AXIS_TRIGGER_RIGHT, 0.0)
	_axis(3, JOY_AXIS_LEFT_Y, 0.0)
	_button(3, JOY_BUTTON_RIGHT_SHOULDER, false)


func _weapons() -> void:
	_button(0, JOY_BUTTON_RIGHT_STICK, true)
	_check(controls.rear_pressed() and controls.rear_pressed(0), "R3 no solo e no local")
	_check(not controls.rear_pressed(3) and not controls.rear_pressed(keyboard), "retrovisor exclusivo")
	_check(not controls.read_controls(true).bazooka and not controls.read_controls(true, 0).bazooka, "R3 sem disparo")
	_button(3, JOY_BUTTON_DPAD_UP, true)
	_button(0, JOY_BUTTON_LEFT_STICK, true)
	var a: CarControls = controls.read_controls(true, 0)
	var b: CarControls = controls.read_controls(true, 3)
	_check(a.gun and not a.bazooka and not b.gun and b.bazooka, "L3 e direcional para cima separados")
	_check(not controls.read_controls(false, 0).gun and not controls.read_controls(false, 3).bazooka, "modo sem armas")
	_check(controls.read_controls(true).gun and controls.read_controls(true).bazooka, "L3 e direcional para cima no solo")
	_button(3, JOY_BUTTON_DPAD_UP, false)
	_button(0, JOY_BUTTON_LEFT_STICK, false)
	_button(0, JOY_BUTTON_RIGHT_STICK, false)
	_check(not controls.rear_pressed(0) and not controls.rear_pressed(), "R3 solto")
	_key(KEY_F, true)
	_key(KEY_G, true)
	_mouse(MOUSE_BUTTON_MIDDLE, true)
	var keys: CarControls = controls.read_controls(true, keyboard)
	_check(keys.gun and keys.bazooka and controls.rear_pressed(keyboard), "F, G e botão do meio")
	_check(not controls.read_controls(true, 0).gun and not controls.read_controls(true, 3).bazooka and not controls.rear_pressed(0), "teclado não controla os demais carros")
	_key(KEY_F, false)
	_key(KEY_G, false)
	_mouse(MOUSE_BUTTON_MIDDLE, false)


func _kart() -> void:
	_key(KEY_SPACE, true)
	for device in [keyboard, controls.ANY_DEVICE]:
		var c: CarControls = controls.read_controls(true, device, true).quantized()
		_check(c.jump and not c.gun and not c.bazooka, "Espaço só pula no kart")
	_check(not controls.read_controls(true, keyboard).jump and not controls.read_controls(true, 0, true).jump, "sem pulo no futebol ou em outro dispositivo")
	_key(KEY_SPACE, false)
	_mouse(MOUSE_BUTTON_RIGHT, true)
	for device in [keyboard, controls.ANY_DEVICE]:
		var c: CarControls = controls.read_controls(true, device, true).quantized()
		_check(c.gun and not c.jump, "clique direito só ativa o item")
	_mouse(MOUSE_BUTTON_RIGHT, false)
	_key(KEY_F, true)
	_check(controls.read_controls(true, keyboard, true).gun, "F mantém a ativação do item")
	_key(KEY_F, false)
	_button(3, JOY_BUTTON_A, true)
	var pad: CarControls = controls.read_controls(true, 3, true)
	_check(pad.gun and not pad.jump, "A continua usando o item")
	_button(3, JOY_BUTTON_A, false)
	_button(3, JOY_BUTTON_RIGHT_SHOULDER, true)
	pad = controls.read_controls(true, 3, true)
	_check(pad.jump and not pad.gun and not controls.read_controls(true, keyboard, true).jump, "RB só pula no kart do controle")
	_button(3, JOY_BUTTON_RIGHT_SHOULDER, false)


func _discard() -> void:
	var r := _key(KEY_R, true)
	_check(r.is_action_pressed("reset_car"), "R preserva o comando do treino")
	_check(not controls.read_controls().discard and not controls.read_controls(true, keyboard).discard, "descarte só no kart")
	_check(controls.read_controls(true, keyboard, true).discard and controls.read_controls(true, controls.ANY_DEVICE, true).discard, "R no kart local e solo")
	_check(not controls.read_controls(true, 0, true).discard, "R não descarta o item do controle")
	_key(KEY_R, false)
	_button(3, JOY_BUTTON_DPAD_DOWN, true)
	var c: CarControls = controls.read_controls(true, 3, true)
	_check(c.discard and not c.jump and not c.gun and not c.bazooka, "direcional para baixo descarta sem ativar")
	_check(not controls.read_controls(true, keyboard, true).discard and not controls.read_controls(true, 0, true).discard, "descarte exclusivo do piloto")
	_check(not controls.read_controls(true, 3).discard, "direcional para baixo sem descarte no combate")
	_check(c.copy().discard and c.quantized().discard, "descarte preservado na cópia e na rede")
	c.jump = true
	c.boost = true
	c.handbrake = true
	c.gun = true
	c.bazooka = true
	var buf := StreamPeerBuffer.new()
	c.write(buf)
	buf.seek(0)
	var decoded := CarControls.read(buf)
	_check(buf.get_size() == 6 and decoded.discard and decoded.jump and decoded.boost and decoded.handbrake and decoded.gun and decoded.bazooka, "mesmos seis bytes, botões independentes")
	_button(3, JOY_BUTTON_DPAD_DOWN, false)
	_check(not controls.read_controls(true, controls.ANY_DEVICE, true).discard, "fim do descarte")


func _cameras() -> void:
	var car = load("res://scripts/car.gd").new()
	var ball := Node3D.new()
	root.add_child(car)
	root.add_child(ball)
	car.position = Vector3.UP
	car.physics.is_on_ground = true
	ball.position = Vector3(6, 1, -10)
	var cameras := []
	for id in [keyboard, 0, 3, controls.ANY_DEVICE]:
		var view := SubViewport.new()
		view.size = Vector2i(800, 900)
		view.gui_disable_input = true
		root.add_child(view)
		var cam = load("res://scripts/game_camera.gd").new()
		cam.device = id
		cam.target = car
		cam.ball = ball
		view.add_child(cam)
		cam.ball_cam = false
		cameras.append(cam)
	var key_cam = cameras[0]
	var first = cameras[1]
	var second = cameras[2]
	var solo = cameras[3]
	var space := _key(KEY_SPACE, true)
	var y := _button(3, JOY_BUTTON_Y, true)
	for cam in cameras:
		cam.handle_local_input(space)
		cam.handle_local_input(y)
	_check(key_cam.ball_cam and not first.ball_cam and second.ball_cam and not solo.ball_cam, "espaço e Y exclusivos")
	space.echo = true
	key_cam.handle_local_input(space)
	_check(key_cam.ball_cam, "segurar espaço não alterna novamente")
	_key(KEY_SPACE, false)
	_button(3, JOY_BUTTON_Y, false)
	solo._unhandled_input(y)
	_check(solo.ball_cam, "Y ainda funciona no solo")
	_check(is_equal_approx(solo.fov, 110) and is_equal_approx(first.fov, 90), "FOV vertical dividido sem afetar solo")
	first.get_viewport().size = Vector2i(1062, 900)
	first._process(1.0 / 60.0)
	_check(absf(first.fov - 100) < 1.0, "FOV interpolado na tela de proporção 1,18")
	first.get_viewport().size = Vector2i(1600, 900)
	first._process(1.0 / 60.0)
	_check(is_equal_approx(first.fov, 110), "FOV original em 16:9")
	controls.mouse_look = Vector2(90, 30)
	_axis(0, JOY_AXIS_RIGHT_X, -0.56)
	_axis(3, JOY_AXIS_RIGHT_Y, 1.0)
	first._process(1.0 / 60.0)
	second._process(1.0 / 60.0)
	key_cam._process(1.0 / 60.0)
	_check(first._look_yaw > 0 and first._look_pitch == 0, "giro horizontal do controle 0")
	_check(second._look_pitch < 0 and second._look_yaw == 0, "giro vertical do controle 3")
	_check(is_equal_approx(key_cam._look_yaw, -0.36) and controls.mouse_look == Vector2.ZERO, "mouse consumido só pelo jogador do teclado")
	_axis(0, JOY_AXIS_RIGHT_X, 0)
	_axis(3, JOY_AXIS_RIGHT_Y, 0)
	first.ball = null
	first.handle_local_input(_button(0, JOY_BUTTON_Y, true))
	_button(0, JOY_BUTTON_Y, false)
	_check(not first.ball_cam, "sem ball cam no modo sem bola")
	var before: Transform3D = first.transform
	_button(0, JOY_BUTTON_RIGHT_STICK, true)
	first._process(1.0 / 60.0)
	second._process(1.0 / 60.0)
	_check(-first.basis.z.z > 0.9 and -second.basis.z.z < 0.0, "R3 olha para trás no modo sem bola e só na câmera certa")
	_button(0, JOY_BUTTON_RIGHT_STICK, false)
	first._process(1.0 / 60.0)
	_check(before.is_equal_approx(first.transform), "soltar R3 retorna ao ângulo anterior")
	for cam in cameras:
		cam.get_viewport().free()
	car.free()
	ball.free()
