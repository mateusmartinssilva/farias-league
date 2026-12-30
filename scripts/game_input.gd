extends Node
## Autoload "GameInput": cria o mapeamento de controles e lê as entradas do jogador local.
##
## Controle de Xbox (padrão do Rocket League):
##   RT acelera, LT ré/freio, analógico esq. direção / pitch / yaw
##   A pulo, B boost, X powerslide / air roll, Y ball cam
##   LB air roll esquerda, RB air roll direita, analógico dir. olhar em volta
##   Start pausa, View (Back) reseta o carro (treino)
## Teclado + mouse (padrão do Rocket League no PC):
##   W/S acelera/ré e pitch, A/D direção e yaw, Q/E air roll esq./dir.
##   Botão direito do mouse = pulo, botão esquerdo = boost, Shift esq. = powerslide / air roll
##   Segure o botão do meio do mouse para olhar para trás.
##   Espaço = ball cam, mouse = olhar em volta, R = reseta o carro, Esc = solta o mouse

const STICK_DEADZONE := 0.12

var mouse_look := Vector2.ZERO          # acumulado do mouse neste quadro
var capture_on_click := false           # só dentro da partida (nos menus o mouse fica livre)


func _ready() -> void:
	_setup_actions()
	Settings.changed.connect(_apply_deadzone)
	_apply_deadzone()


func _apply_deadzone() -> void:
	for a in ["steer_left", "steer_right", "pitch_down", "pitch_up", "look_left", "look_right", "look_up", "look_down"]:
		InputMap.action_set_deadzone(a, Settings.stick_deadzone)


func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	return e


func _mouse(btn: MouseButton) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = btn
	return e


func _pad_btn(btn: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = btn
	e.device = -1
	return e


func _pad_axis(axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = value
	e.device = -1
	return e


func _add(action: String, events: Array, deadzone: float = 0.2) -> void:
	if InputMap.has_action(action):
		InputMap.erase_action(action)
	InputMap.add_action(action, deadzone)
	for e in events:
		InputMap.action_add_event(action, e)


func _setup_actions() -> void:
	_add("throttle", [_key(KEY_W), _key(KEY_UP), _pad_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)], 0.05)
	_add("reverse", [_key(KEY_S), _key(KEY_DOWN), _pad_axis(JOY_AXIS_TRIGGER_LEFT, 1.0)], 0.05)
	_add("steer_left", [_key(KEY_A), _key(KEY_LEFT), _pad_axis(JOY_AXIS_LEFT_X, -1.0)], STICK_DEADZONE)
	_add("steer_right", [_key(KEY_D), _key(KEY_RIGHT), _pad_axis(JOY_AXIS_LEFT_X, 1.0)], STICK_DEADZONE)
	_add("pitch_down", [_key(KEY_W), _key(KEY_UP), _pad_axis(JOY_AXIS_LEFT_Y, -1.0)], STICK_DEADZONE)
	_add("pitch_up", [_key(KEY_S), _key(KEY_DOWN), _pad_axis(JOY_AXIS_LEFT_Y, 1.0)], STICK_DEADZONE)
	_add("jump", [_mouse(MOUSE_BUTTON_RIGHT), _pad_btn(JOY_BUTTON_A)])
	_add("rear_view", [_mouse(MOUSE_BUTTON_MIDDLE)])
	_add("boost", [_mouse(MOUSE_BUTTON_LEFT), _pad_btn(JOY_BUTTON_B)])
	_add("powerslide", [_key(KEY_SHIFT), _pad_btn(JOY_BUTTON_X)])
	_add("air_roll_left", [_key(KEY_Q), _pad_btn(JOY_BUTTON_LEFT_SHOULDER)])
	_add("air_roll_right", [_key(KEY_E), _pad_btn(JOY_BUTTON_RIGHT_SHOULDER)])
	_add("ball_cam", [_key(KEY_SPACE), _pad_btn(JOY_BUTTON_Y)])
	_add("look_left", [_pad_axis(JOY_AXIS_RIGHT_X, -1.0)], STICK_DEADZONE)
	_add("look_right", [_pad_axis(JOY_AXIS_RIGHT_X, 1.0)], STICK_DEADZONE)
	_add("look_up", [_pad_axis(JOY_AXIS_RIGHT_Y, -1.0)], STICK_DEADZONE)
	_add("look_down", [_pad_axis(JOY_AXIS_RIGHT_Y, 1.0)], STICK_DEADZONE)
	_add("reset_car", [_key(KEY_R), _pad_btn(JOY_BUTTON_BACK)])
	_add("pause", [_key(KEY_ESCAPE), _pad_btn(JOY_BUTTON_START)])
	_add("gun", [_key(KEY_F), _pad_btn(JOY_BUTTON_LEFT_STICK)])
	_add("bazooka", [_key(KEY_G), _pad_btn(JOY_BUTTON_RIGHT_STICK)])
	_add("toggle_hitbox", [_key(KEY_F1)])


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		mouse_look += (event as InputEventMouseMotion).screen_relative * Settings.mouse_sensitivity
	elif event is InputEventMouseButton and event.pressed and capture_on_click and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event.is_action_pressed("pause"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Lê o estado atual das entradas como um CarControls (chamado a cada tick de física).
func read_controls(armed := false) -> CarControls:
	var c := CarControls.new()
	c.throttle = Input.get_action_strength("throttle") - Input.get_action_strength("reverse")
	var stick_x := Input.get_action_strength("steer_right") - Input.get_action_strength("steer_left")
	var stick_y := Input.get_action_strength("pitch_up") - Input.get_action_strength("pitch_down")
	c.steer = stick_x
	c.pitch = stick_y
	c.yaw = stick_x
	if armed:
		c.gun = Input.is_action_pressed("gun")
		c.bazooka = Input.is_action_pressed("bazooka")
	c.jump = Input.is_action_pressed("jump")
	c.boost = Input.is_action_pressed("boost")
	c.handbrake = Input.is_action_pressed("powerslide")
	# Air roll: segurando powerslide no ar, o analógico vira roll
	if c.handbrake:
		c.roll = stick_x
		c.yaw = 0.0
	var roll_l := Input.is_action_pressed("air_roll_left")
	var roll_r := Input.is_action_pressed("air_roll_right")
	if roll_l and not roll_r:
		c.roll = -1.0
	elif roll_r and not roll_l:
		c.roll = 1.0
	return c


## Vetor de "olhar em volta" do analógico direito (-1..1).
func read_look_stick() -> Vector2:
	return Vector2(
		Input.get_action_strength("look_right") - Input.get_action_strength("look_left"),
		Input.get_action_strength("look_down") - Input.get_action_strength("look_up")) * Settings.stick_sensitivity


func consume_mouse_look() -> Vector2:
	var m := mouse_look
	mouse_look = Vector2.ZERO
	return m
