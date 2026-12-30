extends Node
## Autoload "GameInput": cria o mapeamento de controles e lê as entradas do jogador local.
##
## Controle de Xbox (padrão do Rocket League):
##   RT acelera, LT ré/freio, analógico esq. direção / pitch / yaw
##   A pulo, B boost, X powerslide / air roll, Y ball cam
##   LB air roll esquerda, RB air roll direita, analógico dir. olhar em volta
##   Segure R3 para olhar para trás. L3 metralhadora, direcional para cima bazuca
##   Start pausa, View (Back) reseta o carro (treino)
##   No kart, RB pula, Y troca a câmera, A usa o item e direcional para baixo descarta
## Teclado + mouse (padrão do Rocket League no PC):
##   W/S acelera/ré e pitch, A/D direção e yaw, Q/E air roll esq./dir.
##   Botão direito do mouse = pulo, botão esquerdo = boost, Shift esq. = powerslide / air roll
##   Segure o botão do meio do mouse para olhar para trás.
##   Espaço = ball cam, mouse = olhar em volta, R = reseta no treino ou descarta o item no kart
##   No kart, Espaço pula, V troca a câmera e botão direito ou F usa o item
##   Esc = solta o mouse

const ANY_DEVICE := -2   # solo ou rede: manter as ações globais do InputMap
const KEYBOARD := -1     # teclado e mouse. IDs a partir de zero são controles individuais
const STICK_DEADZONE := 0.12

var _bindings: Dictionary[StringName, Array] = {}

var mouse_look := Vector2.ZERO          # acumulado do mouse neste quadro
var capture_on_click := false:         # só dentro da partida (nos menus o mouse fica livre)
	set(enabled):
		capture_on_click = enabled
		if not enabled:
			mouse_look = Vector2.ZERO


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


func _add(action: StringName, events: Array, deadzone: float = 0.2) -> void:
	_bindings[action] = events
	if InputMap.has_action(action):
		InputMap.erase_action(action)
	InputMap.add_action(action, deadzone)
	for e in events:
		InputMap.action_add_event(action, e)


func _setup_actions() -> void:
	# A também confirma botões em menus, inclusive na pausa e na revanche.
	var confirm := _pad_btn(JOY_BUTTON_A)
	if not InputMap.action_has_event(&"ui_accept", confirm):
		InputMap.action_add_event(&"ui_accept", confirm)
	_add("throttle", [_key(KEY_W), _key(KEY_UP), _pad_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)], 0.05)
	_add("reverse", [_key(KEY_S), _key(KEY_DOWN), _pad_axis(JOY_AXIS_TRIGGER_LEFT, 1.0)], 0.05)
	_add("steer_left", [_key(KEY_A), _key(KEY_LEFT), _pad_axis(JOY_AXIS_LEFT_X, -1.0)], STICK_DEADZONE)
	_add("steer_right", [_key(KEY_D), _key(KEY_RIGHT), _pad_axis(JOY_AXIS_LEFT_X, 1.0)], STICK_DEADZONE)
	_add("pitch_down", [_key(KEY_W), _key(KEY_UP), _pad_axis(JOY_AXIS_LEFT_Y, -1.0)], STICK_DEADZONE)
	_add("pitch_up", [_key(KEY_S), _key(KEY_DOWN), _pad_axis(JOY_AXIS_LEFT_Y, 1.0)], STICK_DEADZONE)
	_add("jump", [_mouse(MOUSE_BUTTON_RIGHT), _pad_btn(JOY_BUTTON_A)])
	_add("kart_jump", [_key(KEY_SPACE), _pad_btn(JOY_BUTTON_RIGHT_SHOULDER)])
	_add("kart_camera", [_key(KEY_V), _pad_btn(JOY_BUTTON_Y)])
	_add("kart_item", [_mouse(MOUSE_BUTTON_RIGHT), _pad_btn(JOY_BUTTON_A)])
	_add("rear_view", [_mouse(MOUSE_BUTTON_MIDDLE), _pad_btn(JOY_BUTTON_RIGHT_STICK)])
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
	_add("bazooka", [_key(KEY_G), _pad_btn(JOY_BUTTON_DPAD_UP)])
	_add("discard_item", [_key(KEY_R), _pad_btn(JOY_BUTTON_DPAD_DOWN)])
	_add("toggle_hitbox", [_key(KEY_F1)])


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		mouse_look += (event as InputEventMouseMotion).screen_relative * Settings.mouse_sensitivity
	elif event is InputEventMouseButton and event.pressed and capture_on_click and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event.is_action_pressed("pause"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## O estado global do InputMap mistura os controles. Em tela dividida, consultar
## somente o dispositivo do jogador, usando as mesmas teclas, botões e zonas mortas.
func _strength(action: StringName, device: int) -> float:
	if device == ANY_DEVICE:
		return Input.get_action_strength(action)
	for binding: InputEvent in _bindings[action]:
		if device == KEYBOARD:
			if binding is InputEventKey and Input.is_physical_key_pressed(binding.physical_keycode):
				return 1.0
			if binding is InputEventMouseButton and Input.is_mouse_button_pressed(binding.button_index):
				return 1.0
		elif device >= 0:
			if binding is InputEventJoypadButton and Input.is_joy_button_pressed(device, binding.button_index):
				return 1.0
			if binding is InputEventJoypadMotion:
				var value: float = Input.get_joy_axis(device, binding.axis) * binding.axis_value
				var deadzone := InputMap.action_get_deadzone(action)
				if value > deadzone:
					return (value - deadzone) / (1.0 - deadzone)
	return 0.0


func _pressed(action: StringName, device: int) -> bool:
	return Input.is_action_pressed(action) if device == ANY_DEVICE else _strength(action, device) > 0.0


func rear_pressed(device := ANY_DEVICE) -> bool:
	return _pressed(&"rear_view", device)


## Lê o estado atual das entradas como um CarControls (chamado a cada tick de física).
func read_controls(armed := false, device := ANY_DEVICE, kart := false) -> CarControls:
	var c := CarControls.new()
	c.throttle = _strength(&"throttle", device) - _strength(&"reverse", device)
	var stick_x := _strength(&"steer_right", device) - _strength(&"steer_left", device)
	var stick_y := _strength(&"pitch_up", device) - _strength(&"pitch_down", device)
	c.steer = stick_x
	c.pitch = stick_y
	c.yaw = stick_x
	if armed:
		c.gun = _pressed(&"gun", device) or (kart and _pressed(&"kart_item", device))
		c.bazooka = _pressed(&"bazooka", device)
	c.discard = kart and _pressed(&"discard_item", device)
	c.jump = _pressed(&"kart_jump" if kart else &"jump", device)
	c.boost = _pressed(&"boost", device)
	c.handbrake = _pressed(&"powerslide", device)
	# Air roll: segurando powerslide no ar, o analógico vira roll
	if c.handbrake:
		c.roll = stick_x
		c.yaw = 0.0
	var roll_l := _pressed(&"air_roll_left", device)
	var roll_r := _pressed(&"air_roll_right", device)
	if roll_l and not roll_r:
		c.roll = -1.0
	elif roll_r and not roll_l:
		c.roll = 1.0
	return c


## Vetor de "olhar em volta" do analógico direito (-1..1).
func read_look_stick(device := ANY_DEVICE) -> Vector2:
	if device == KEYBOARD:
		return Vector2.ZERO
	return Vector2(
		_strength(&"look_right", device) - _strength(&"look_left", device),
		_strength(&"look_down", device) - _strength(&"look_up", device)) * Settings.stick_sensitivity


func consume_mouse_look(device := ANY_DEVICE) -> Vector2:
	if device != ANY_DEVICE and device != KEYBOARD:
		return Vector2.ZERO
	var m := mouse_look
	mouse_look = Vector2.ZERO
	return m
