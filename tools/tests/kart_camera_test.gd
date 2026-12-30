extends SceneTree
## godot --headless --path . --script res://tools/tests/kart_camera_test.gd

var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, note: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FALHA ", note)


func _key(code: Key, repeat := false) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.pressed = true
	Input.parse_input_event(e.duplicate())
	if repeat:
		e.echo = true
		Input.parse_input_event(e.duplicate())
		e.echo = false
	e.pressed = false
	Input.parse_input_event(e)


func _settle(cam: Camera3D) -> void:
	for frame in 100:
		cam._process(1.0 / 60.0)


func _run() -> void:
	physics_interpolation = false
	Input.use_accumulated_input = false
	root.get_node("Settings").reset_camera()
	var net := root.get_node("Net")
	var scene: PackedScene = load("res://scenes/kart.tscn")
	net.start_bots({"rules":net.Rules.KART, "map":"waluigi", "opponents":1})
	var g = scene.instantiate()
	root.add_child(g)
	var cam = g.camera
	_settle(cam)
	var initial: Transform3D = cam.transform
	g._set_paused(true)
	_key(KEY_V)
	g._set_paused(false)
	_key(KEY_SPACE)
	_settle(cam)
	_check(cam.transform.is_equal_approx(initial), "pausa e pulo preservam a câmera")
	_key(KEY_V, true)
	cam._process(1.0 / 60.0)
	var midway: float = cam.position.y
	_settle(cam)
	_check(midway > initial.origin.y and midway < cam.position.y, "transição gradual")
	_check(cam.position.y > initial.origin.y + 1.0 and cam.basis.z.y > initial.basis.z.y, "vista alta, sem repetição")
	_key(KEY_V)
	_settle(cam)
	_check(cam.position.y < initial.origin.y and cam.basis.z.y < initial.basis.z.y, "vista próxima")
	_key(KEY_V)
	_settle(cam)
	_check(cam.transform.is_equal_approx(initial), "volta ao padrão")
	_key(KEY_V)
	# O salto sob o segundo viaduto não pode levar a câmera para o piso superior.
	cam.kart_progress = 470.0
	cam.target.transform = Transform3D(Basis.looking_at(Vector3.RIGHT), Vector3(3.88, 5.3, 52.65))
	cam.target.physics.vel = Vector3(8, 5, 0)
	cam.snap()
	_settle(cam)
	_check(cam.position.y < 7.7 and cam.position.y > 5.3, "salto debaixo do viaduto")
	cam.kart_progress = 621.0
	cam.target.transform = Transform3D(Basis.IDENTITY, Vector3(.06, 8.0, 52.65))
	cam.snap()
	_settle(cam)
	_check(cam.position.y > 10, "vista alta livre na pista superior")
	g.race.slots[0].finish = 15
	g._watch_finishers()
	_key(KEY_V)
	_check(cam.target == g.car_nodes[1] and cam._kart_view == 2, "espectador mantém o alvo ao trocar de vista")
	g.free()
	net.leave()

	var roster := [{"device":2,"team":0,"skin":"octane.glb","boost":0,"name":"Controle"},
		{"device":-1,"team":1,"skin":"octane.glb","boost":0,"name":"Teclado"}]
	_check(net.start_local(roster, "lider", net.Rules.KART), "partida local")
	g = scene.instantiate()
	root.add_child(g)
	var pad = g.split.cameras[0]
	var keyboard = g.split.cameras[1]
	_key(KEY_V)
	_check(keyboard._kart_view == 1 and pad._kart_view == 0, "V só muda a câmera do teclado")
	var e := InputEventJoypadButton.new()
	e.device = 2
	e.button_index = JOY_BUTTON_Y
	e.pressed = true
	Input.parse_input_event(e.duplicate())
	e.pressed = false
	Input.parse_input_event(e)
	_check(keyboard._kart_view == 1 and pad._kart_view == 1, "Y só muda a câmera do controle")
	g.free()
	net.leave()
	await create_timer(.18).timeout
	print("kart_camera_test: ", checks - failures, "/", checks)
	quit(1 if failures else 0)
