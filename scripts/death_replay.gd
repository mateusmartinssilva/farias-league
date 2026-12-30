class_name DeathReplay
extends Node
## Replay local durante o intervalo da demolição. Guarda poses e disparos
## em um anel de 60 Hz. A simulação e a gravação de gols seguem ao vivo.

const RATE := RL.TICK_RATE / 2
const KEEP := 100
const DELAY := .24
const SLOW_FROM := .26
const SPEED := .42
const CAUSES := {"gun": "Metralhadora", "bazooka": "Bazuca", "collision": "Colisão supersônica"}


class Pose:
	var pos: Vector3
	var rot: Quaternion
	var vel: Vector3
	var spin: Vector4
	var steer: float
	var throttle: float
	var boost: bool
	var fast: bool
	var ground: bool
	var dead: bool
	var reload: int
	var gun_wait: int
	var hit: bool
	var end: Vector3
	var flight: int
	var bomb: Vector3

	func capture(car: Car, slot: CombatSim.Slot) -> void:
		var body := car.physics
		pos = car.global_position
		rot = car.global_basis.get_rotation_quaternion()
		vel = body.vel
		spin = Vector4(body.w_spin[0], body.w_spin[1], body.w_spin[2], body.w_spin[3])
		steer = body.w_steer[0]
		throttle = body.last_controls.throttle
		boost = body.is_boosting
		fast = body.is_supersonic
		ground = body.is_on_ground
		dead = body.is_demoed
		if slot:
			reload = slot.reload
			gun_wait = slot.gun_wait
			hit = slot.hit
			end = slot.end
			flight = slot.flight
			bomb = slot.bomb

	func sample(b: Pose, t: float, body: CarPhysics, slot: CombatSim.Slot) -> void:
		# Não interpole o teletransporte para o esconderijo sob a arena.
		var w := t if dead == b.dead and pos.distance_squared_to(b.pos) < 16.0 else 0.0
		body.pos = pos.lerp(b.pos, w)
		body.basis = Basis(rot.slerp(b.rot, w))
		body.vel = vel.lerp(b.vel, w)
		for k in 4:
			body.w_spin[k] = lerp_angle(spin[k], b.spin[k], w)
		body.w_steer[0] = lerpf(steer, b.steer, w)
		body.w_steer[1] = body.w_steer[0]
		body.last_controls.throttle = throttle
		body.is_boosting = boost
		body.is_supersonic = fast
		body.is_on_ground = ground
		body.is_demoed = dead
		if slot:
			slot.gun_wait = gun_wait
			slot.reload = reload
			slot.hit = hit
			slot.end = end
			slot.flight = flight
			slot.bomb = bomb.lerp(b.bomb, t) if flight > 0 and b.flight > 0 else bomb


class Frame:
	var cars: Array[Pose] = []
	var ball: Transform3D


var game: Node
var active := false
var playing := false
var weapons: Array[CombatSim.Slot] = []
var _bodies: Array[CarPhysics] = []
var _frames: Array[Frame] = []
var _next := 0
var _count := 0
var _sample := false
var _me: int
var _attacker: int
var _cause: String
var _death: Vector3
var _impact: Vector3
var _saw_death := false
var _elapsed := 0.0
var _duration := 0.0
var _time := 0.0
var _before := 0.0
var _detonated := false
var _cam: Camera3D
var _fx: Node3D
var _ui: Control
var _axis := Vector3.FORWARD
var _side := Vector3.RIGHT
var _focus: Vector3
var _first := true
var _ball: Transform3D
var _reset_ball := false


func _ready() -> void:
	# Em tela dividida, cada câmera acompanha a eliminação ao vivo. O replay
	# individual trocaria a física dos carros também nas outras telas.
	if game.sim.local_multiplayer:
		set_process(false)
		return
	_me = game.local_index
	for i in game.car_nodes.size():
		_bodies.append(CarPhysics.new())
		if game.combat_view:
			var slot := CombatSim.Slot.new()
			var mount: CombatSim.Slot = game.sim.combat.slots[i]
			slot.gun = mount.gun
			slot.launcher = mount.launcher
			weapons.append(slot)
	for i in KEEP:
		var frame := Frame.new()
		for j in _bodies.size():
			frame.cars.append(Pose.new())
		_frames.append(frame)
	_cam = Camera3D.new()
	_cam.far = 400.0
	_cam.near = .05
	_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_cam)
	var layer := CanvasLayer.new()
	layer.layer = 4
	add_child(layer)
	_ui = Control.new()
	layer.add_child(_ui)
	_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.visible = false
	_ui.draw.connect(_draw_overlay)


func record() -> void:
	if active or game.sim.state != MatchSim.State.PLAYING or game._is_watching():
		return
	if game.sim.cars[_me].is_demoed or game.car_nodes[_me].physics.is_demoed:
		return
	if (game.paused and Net.mode == Net.Mode.OFFLINE) or (game.replay and game.replay.playing):
		return
	_sample = not _sample
	if not _sample:
		return
	var f := _frames[_next]
	for i in _bodies.size():
		f.cars[i].capture(game.car_nodes[i], game.sim.combat.slots[i] if game.combat_view else null)
	if game.ball_node:
		f.ball = game.ball_node.global_transform
	_next = (_next + 1) % KEEP
	_count = mini(_count + 1, KEEP)


func on_event(e: Dictionary) -> void:
	match e["type"]:
		"goal", "kickoff", "game_over":
			skip()
			_count = 0
		"respawn":
			if e["car"] == _me:
				skip()
				_count = 0
				game.camera.snap()
		"demo":
			if e["victim"] == _me and not active and game.sim.state == MatchSim.State.PLAYING:
				_start(e)


func _start(e: Dictionary) -> void:
	_attacker = e["attacker"]
	if _count < 1 or _attacker < 0 or _attacker >= _bodies.size() or game._is_watching():
		return
	# O evento confiável pode chegar antes ou depois do estado do host.
	var age := (int(game.sim.tick) - int(e.get("tick", game.sim.tick))) * RL.DT
	if age >= RL.DEMO_RESPAWN_TIME - .45:
		return
	_cause = e.get("cause", "")
	_death = e["pos"]
	_impact = e.get("impact", _death)
	_elapsed = 0.0
	_before = float(_count) / RATE
	_duration = _before + minf(_before, SLOW_FROM) * (1.0 / SPEED - 1.0)
	_saw_death = game.sim.cars[_me].is_demoed
	_detonated = false
	_first = true
	active = true


func advance(dt: float) -> void:
	if not active:
		return
	var victim: CarPhysics = game.sim.cars[_me]
	_saw_death = _saw_death or victim.is_demoed
	_elapsed += dt
	if game.sim.state != MatchSim.State.PLAYING or (_saw_death and not victim.is_demoed) \
			or _elapsed > RL.DEMO_RESPAWN_TIME + RL.DT or (game.replay and game.replay.playing):
		skip()
		return
	if not _saw_death and _elapsed > .5:
		# Um evento atrasado não deve prender os controles de um carro já vivo.
		skip()
		return
	if _elapsed < DELAY or dt == 0.0:
		return
	if not playing:
		playing = true
		game._live_fx.hide()
		game._hud.hide()
		_fx = Node3D.new()
		add_child(_fx)
		_cam.make_current()
		_ui.show()
		if game.ball_trail:
			game.ball_trail.clear()
			_reset_ball = true
	# Avança em tempo normal até os instantes finais. Só o replay desacelera.
	var t := _elapsed - DELAY
	if t > _duration + .72:
		skip()
		return
	var normal := maxf(0.0, _before - SLOW_FROM)
	_time = minf(t, normal) + maxf(0.0, t - normal) * SPEED - _before
	if t >= _duration and not _detonated:
		_detonated = true
		Effects.car_explosion(_fx, _death, Car.TEAM_COLORS[game.sim.car_team[_me]])
		Sfx.play_at(_fx, "explosion", _death, -8.0, 1.12)


func skip() -> void:
	if not active:
		return
	active = false
	_count = 0
	_sample = false
	if not playing:
		return
	playing = false
	_fx.hide()
	_fx.queue_free()
	_ui.hide()
	game._live_fx.show()
	game._hud.show()
	game.camera.make_current()
	game.camera.snap()
	GameInput.consume_mouse_look()
	game._sync_visuals()
	for car in game.car_nodes:
		car.reset_physics_interpolation()
	if game.ball_node:
		game.ball_node.reset_physics_interpolation()
		game.ball_trail.clear()


## Só a malha usa a pose gravada. A previsão de rede e o replay do gol
## continuam com as referências originais mesmo durante a câmera de morte.
func draw_cars() -> void:
	var sample := clampf((_count + _time * RATE), 0.0, float(_count))
	var idx := mini(int(sample), _count - 1)
	var a := _frames[posmod(_next - _count + idx, KEEP)]
	var b := _frames[posmod(_next - _count + mini(idx + 1, _count - 1), KEEP)]
	var w := sample - idx
	for i in _bodies.size():
		var c := _bodies[i]
		var slot := weapons[i] if not weapons.is_empty() else null
		a.cars[i].sample(b.cars[i], w, c, slot)
		if i == _me:
			if idx == _count - 1:
				c.pos = c.pos.lerp(_death, w)
			c.is_demoed = _detonated
		if i == _attacker and slot:
			if _cause == "gun" and _time > -.032 and _time < .065:
				slot.end = _impact
				slot.hit = true
				slot.gun_wait = maxi(6, 12 - int((_time + .032) * 65.0))
			elif _cause == "bazooka":
				if _detonated:
					slot.flight = 0
				elif idx == _count - 1 and slot.flight > 0:
					slot.bomb = slot.bomb.lerp(_impact, w)
		var car: Car = game.car_nodes[i]
		var live := car.physics
		car.physics = c
		car.sync_from_physics()
		car.physics = live
		if _first:
			car.reset_physics_interpolation()
	if game.ball_node:
		_ball = a.ball.interpolate_with(b.ball, w)
	_update_camera()
	_first = false


func show_ball() -> void:
	game.ball_node.global_transform = _ball
	if _reset_ball:
		game.ball_node.reset_physics_interpolation()
		_reset_ball = false


func _update_camera() -> void:
	var killer := _bodies[_attacker]
	var victim := _bodies[_me].pos
	var source := killer.pos
	var rocket := _cause == "bazooka" and not weapons.is_empty() and weapons[_attacker].flight > 0
	if killer.is_demoed:
		source = weapons[_attacker].bomb if rocket else _focus
		if _first and not rocket:
			source = _death + Vector3.BACK * 4.0
	var flat := (victim - source).slide(Vector3.UP)
	if _first:
		_axis = flat.normalized() if flat.length() > .5 else Vector3.FORWARD
		_side = _axis.cross(Vector3.UP)
		if _side.dot(source) > 0:
			_side = -_side
		_focus = source
	elif flat.length() > 1.8 and not _detonated:
		var turn := _axis.signed_angle_to(flat.normalized(), Vector3.UP)
		var angle := clampf(turn * .12, -.045, .045)
		_axis = _axis.rotated(Vector3.UP, angle)
		_side = _side.rotated(Vector3.UP, angle)
	# Enquadra o atacante, acompanha a bomba e aproxima o impacto.
	var zoom := smoothstep(-.37, .04, _time)
	var center := source
	if rocket:
		center = weapons[_attacker].bomb
		# Mantenha a bomba entre a câmera e o alvo até o contato.
		center = center.lerp(victim, smoothstep(-.085, .0, _time))
	else:
		center = center.lerp(victim, zoom)
	_focus = _focus.lerp(center, .22)
	var back := lerpf(4.35, 4.05, zoom)
	var from := _focus - _axis * back + _side * lerpf(2.0, 3.3, zoom) + Vector3.UP * 1.85
	from = GameCamera._limit_position(_focus, from, game.sim.port)
	var aim := _focus + Vector3.UP * lerpf(.18, .5, zoom)
	aim += (victim - _focus).limit_length(3.2) * (1.0 - zoom) * .38
	var view := aim - from
	if view.length_squared() > .01 and absf(view.normalized().y) < .999:
		_cam.look_at_from_position(from, aim, Vector3.UP)
	_cam.fov = lerpf(57., 47., zoom)


func _process(_delta: float) -> void:
	if playing:
		_ui.queue_redraw()


func _draw_overlay() -> void:
	var size := _ui.size
	var font := ThemeDB.fallback_font
	var band := Color("091121ed")
	var accent := Color("ff644d")
	var pale := Color("c2d5e9")
	var white := Color.WHITE
	var y := size.y - 103.
	_ui.draw_rect(Rect2(0, 0, size.x, 59), band)
	_ui.draw_circle(Vector2(35, 30), 7, accent)
	_ui.draw_string(font, Vector2(54, 38), "CÂMERA DE MORTE", HORIZONTAL_ALIGNMENT_LEFT, -1, 23, white)
	var left: float = game.sim.cars[_me].demo_respawn_timer if _saw_death else RL.DEMO_RESPAWN_TIME - _elapsed
	_ui.draw_string(font, Vector2(size.x - 337, 37), "VOLTA EM %.1f s" % maxf(0, left), HORIZONTAL_ALIGNMENT_RIGHT, 304, 21, pale)
	_ui.draw_rect(Rect2(0, y, size.x, 103), band)
	_ui.draw_rect(Rect2(0, y, size.x * clampf((_elapsed - DELAY) / _duration, 0, 1), 4), accent)
	var color: Color = Car.TEAM_COLORS[game.sim.car_team[_attacker]].lightened(.35)
	_ui.draw_rect(Rect2(30, y + 26, 5, 56), color)
	_ui.draw_string(font, Vector2(51, y + 43), "ELIMINADO POR", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, pale)
	var name_text: String = game.sim.car_name[_attacker]
	var weapon: String = CAUSES.get(_cause, "")
	var detail := name_text + ("   ·   " + weapon if weapon != "" else "")
	_ui.draw_string(font, Vector2(50, y + 78), detail, HORIZONTAL_ALIGNMENT_LEFT, size.x - 310, 28, white)
	var button_x := size.x - 188.
	_ui.draw_rect(Rect2(button_x, y + 33, 43, 43), white)
	_ui.draw_string(font, Vector2(button_x, y + 64), "F", HORIZONTAL_ALIGNMENT_CENTER, 43, 26, band)
	_ui.draw_string(font, Vector2(button_x + 59, y + 63), "PULAR", HORIZONTAL_ALIGNMENT_LEFT, -1, 23, white)
