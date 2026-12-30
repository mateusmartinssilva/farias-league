extends "res://scripts/game.gd"
## O circuito compartilha carros, camadas de câmera, rede, pausa e reconexão com as arenas.
const Race := preload("res://scripts/kart_race.gd")
const RaceHud := preload("res://scripts/kart_hud.gd")
const RaceBoard := preload("res://scripts/kart_scoreboard.gd")
const RaceItems := preload("res://scripts/kart_items_view.gd")
const Bridges := preload("res://scripts/kart_bridges.gd")
const SIGHT := preload("res://assets/shaders/kart_sight.gdshader")
var _obstacles: Array[ShaderMaterial] = []
var race := Race.new(Net.map)
var items: RaceItems
var _views: Array[RaceHud] = []
var _banner: Label
var _bot_level := 1
var _actual: Array[Transform3D] = []
var _smooth: Array[Vector3] = []
var _ready_ids := {}
var _waiting := 0.0
var _last_ready := 0
var _prev_state := -1


func _ready() -> void:
	Settings.stop_menu_music()
	Sfx.prepare_match()
	Sfx.get_stream("gunfire")
	Sfx.get_stream("bazooka")
	Effects.prepare()
	sim = race
	race.lap_limit = Net.kart_laps
	_build_environment()
	var path := "res://assets/kart/track/waluigi.glb" if race.track.stadium else "res://assets/kart/track/lider.glb"
	var circuit := (load(path) as PackedScene).instantiate()
	add_child(circuit)
	if race.track.stadium:
		add_child(Bridges.build(race.track.bridges))
	for node: MeshInstance3D in circuit.find_children("*", "MeshInstance3D", true, false):
		if node.name not in ["placa", "cerca", "cartaz", "chegada", "predios", "pintura", "plataforma", "carga", "carreta", "caminhoes", "van",
				"Archi_signboard", "Obj_StartGate", "Road_Wall", "Obj_MetalFrameDark"]:
			continue
		var source := node.get_active_material(0) as StandardMaterial3D
		if not source:
			continue
		var mat := ShaderMaterial.new()
		mat.shader = SIGHT
		if source.albedo_texture:
			mat.set_shader_parameter("paint", source.albedo_texture)
		if node.name in ["cerca", "chegada"]:
			mat.set_shader_parameter("cutout", .29 if node.name == "cerca" else .43)
		node.material_override = mat
		_obstacles.append(mat)
	if not race.track.stadium:
		_sun.rotation_degrees = Vector3(-46, -38, 0)
	_env.ambient_light_energy = .68 if race.track.stadium else .76
	if race.track.stadium:
		_sun.light_energy = 1.18
	_env.fog_density = .00066
	_apply_quality()
	Settings.quality_changed.connect(_apply_quality)
	if Net.mode == Net.Mode.OFFLINE:
		race.rng.randomize()
		_setup_offline()
	else:
		_setup_online()
		# Os karts usam a mesma fila de comandos do futebol. A reconciliação
		# de pista inclui o salto, sem predição de bola.
		for i in car_nodes.size():
			car_nodes[i].physics = race.cars[i]
		if Net.is_host():
			_ready_ids[1] = true
			_waiting = 12.0
	race.restart_match()
	for i in car_nodes.size():
		_actual.append(race.cars[i].get_transform())
		_smooth.append(Vector3.ZERO)
	if race.local_multiplayer:
		split = SplitScreen.new()
		add_child(split)
		split.setup(race, car_nodes, null, Net.local_players, true)
		camera = split.cameras[0]
		split.devices_changed.connect(_devices_changed)
	else:
		camera = GameCamera.new()
		camera.target = car_nodes[local_index]
		camera.kart = true
		add_child(camera)
		camera.ball_cam = false
		camera.make_current()
	items = RaceItems.new()
	add_child(items)
	_build_hud()
	items.setup(race, car_nodes, _views)
	_build_pause_menu()
	_capture_mouse()
	_sync_visuals()
	Net.host_left.connect(_on_host_left)
	if split and get_tree().current_scene == self:
		split.check_devices(Input.get_connected_joypads())
	if Net.mode == Net.Mode.CLIENT:
		Net.send_host_command("kart_ready")
		_last_ready = Time.get_ticks_msec()


func _setup_offline() -> void:
	if not Net.local_players.is_empty():
		race.local_multiplayer = true
		for p: Dictionary in Net.local_players:
			_add_car(p.team, p.name, p.skin, p.boost)
		return
	_add_car(0, Net.local_name, Net.local_skin, Net.local_boost)
	_bot_level = clampi(int(Net.bot_match.get("level",1)), 0, 2)
	var count := clampi(int(Net.bot_match.get("opponents",3)), 1, 5)
	var skins := SkinLoader.list_skins()
	skins.erase(Net.local_skin)
	var choices := Array(skins)
	choices.shuffle()
	for i in count:
		_add_car((i+1)%2, BotBrain.NAMES[i], choices[i] if i < choices.size() else SkinLoader.DEFAULT_SKIN, i%2)


func _apply_quality() -> void:
	if split:
		split.apply_quality()
	Quality.apply_environment(_env)
	Quality.apply_sun(_sun, 55.0 if Quality.level == Quality.HIGH else 75.0)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud = Control.new()
	_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_hud)
	for k in (car_nodes.size() if split else 1):
		var hud := RaceHud.new()
		_views.append(hud)
		var parent := split.tiles[k] if split else _hud
		parent.add_child(hud)
		hud.setup(race, k if split else local_index, split.cameras[k] if split else camera)
		if race.track.stadium:
			hud.cam.kart_track = race.track
	_banner = UI.label("", 25)
	_banner.theme = UI.theme()
	_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_banner.position = Vector2(-490, 13)
	_banner.custom_minimum_size = Vector2(980,40)
	_banner.add_theme_constant_override("outline_size",5)
	_banner.add_theme_color_override("font_outline_color", Color("081224"))
	_hud.add_child(_banner)
	var sb_layer := CanvasLayer.new()
	sb_layer.layer = 6
	add_child(sb_layer)
	scoreboard = RaceBoard.new()
	scoreboard.sim = race
	scoreboard.local_index = -1 if split else local_index
	scoreboard.on_menu = _quit_to_menu
	if Net.mode == Net.Mode.OFFLINE:
		scoreboard.on_again = _play_again
	sb_layer.add_child(scoreboard)
	scoreboard.hide_board()


func _read_local() -> CarControls:
	if paused or scoreboard.final_mode:
		return CarControls.new()
	return GameInput.read_controls(true, GameInput.ANY_DEVICE, true).quantized()


func _physics_process(_delta: float) -> void:
	if paused and Net.mode == Net.Mode.OFFLINE:
		return
	match Net.mode:
		Net.Mode.HOST:
			if _waiting > 0 and _ready_ids.size() < Net.players.size():
				_waiting -= RL.DT
				return
			_waiting = 0
			_host_tick()
		Net.Mode.CLIENT:
			_client_tick()
		_:
			var controls := []
			for i in car_nodes.size():
				if split:
					controls.append(GameInput.read_controls(true, split.cameras[i].device, true).quantized())
				elif i == local_index:
					controls.append(_read_local())
				else:
					controls.append(race.bot_controls(i, _bot_level))
			race.step(controls)
	_sync_visuals()
	_handle_events()


func _sync_visuals() -> void:
	for i in car_nodes.size():
		var node := car_nodes[i]
		node.sync_from_physics()
		if Net.mode == Net.Mode.CLIENT:
			if i == local_index:
				node.global_position += _visual_offset
			else:
				_actual[i] = _actual[i].interpolate_with(race.cars[i].get_transform(), .46)
				node.global_transform = _actual[i]
		var factor: float = race.slots[i].scale
		var p := Race.xz(node.global_position)
		var f := Race.xz(-node.global_basis.z)
		var right := Vector2(-f.y, f.x)
		var at: float = race.slots[i].s
		var rise := race.track.height_at(p + f*.45, at) - race.track.height_at(p - f*.45, at)
		var bank := race.track.height_at(p + right*.32, at) - race.track.height_at(p - right*.32, at)
		var limit := .79 if race.track.stadium else .13
		var tilt := Vector3(clampf(atan(rise/.9), -limit, limit), 0, clampf(atan(bank/.64), -limit, limit))
		var car := race.cars[i]
		if car.has_jumped:
			# Alivie a inclinação da pista e acompanhe a subida e a descida do salto.
			tilt *= 1.0 - .7 * car.kart_height / CarPhysics.KART_JUMP_HEIGHT
			tilt.x += car.vel.y * .018
		_smooth[i] = _smooth[i].lerp(tilt, .16)
		node.basis = node.basis * Basis.from_euler(_smooth[i]).scaled(Vector3.ONE * factor)
		node.position.y += (factor - 1.0) * RL.CAR_SPAWN_REST_Z
		if race.slots[i].finish >= 0 or race.slots[i].gone:
			node.hide()
	if race.winner >= 0 and race.state != MatchSim.State.GAME_OVER:
		_watch_finishers()


## O piloto que cruzou a linha acompanha quem ainda está na pista.
## Seu resultado permanece na tela e o controle continua ligado só ao próprio carro.
func _watch_finishers() -> void:
	var next := -1
	for j in race.order:
		if race.slots[j].finish < 0 and not race.slots[j].gone and not race.cars[j].is_demoed:
			next = j
			break
	if next < 0:
		return
	for hud in _views:
		if race.slots[hud.me].finish < 0:
			continue
		hud.watching = next
		if hud.cam.target != car_nodes[next]:
			hud.cam.target = car_nodes[next]
			hud.cam.snap()


func _handle_events() -> void:
	for e: Dictionary in race.events:
		var i: int = e.get("i", -1)
		var mine := i == local_index or split != null
		match e.type:
			"go":
				Sfx.play_ui(self, "beep_go", -6)
			"box":
				if mine:
					Sfx.play_ui(self, "pad_small", -5)
			"discard":
				if mine:
					Sfx.play_ui(self, "ui_click", -8)
			"activate":
				if mine:
					Sfx.play_ui(self, "pad_big", -6)
			"bazooka":
				Sfx.play_at(self, "bazooka", race.cars[i].pos, -6)
			"blast":
				Effects.explosion(self, e.pos, Color("ffa451"), .56)
				Sfx.play_at(self, "explosion", e.pos, -10)
			"demo":
				Effects.car_explosion(self, e.pos, Race.COLORS[i])
				Sfx.play_at(self, "explosion", e.pos, -8)
				if mine:
					(split.cameras[i] if split else camera).shake(.42)
			"slip":
				Sfx.play_at(self, "dodge", race.cars[i].pos, -5, .70)
			"respawn":
				car_nodes[i].reset_physics_interpolation()
				if mine:
					(split.cameras[i] if split else camera).snap()
			"lap":
				if mine:
					Sfx.play_ui(self, "whistle", -10)
	race.events.clear()


func _process(delta: float) -> void:
	_measure_performance()
	if split:
		split.update_views(paused, false)
	else:
		camera.set_process(not paused or Net.mode != Net.Mode.OFFLINE)
		camera.rear_allowed = not paused
	if not paused or Net.mode != Net.Mode.OFFLINE:
		var focuses := split.current_focuses() if split else PackedVector3Array()
		for mat in _obstacles:
			if split:
				mat.set_shader_parameter("local_focus", focuses)
			else:
				mat.set_shader_parameter("focus", camera.target.global_position)
		items.sync(delta)
		for hud in _views:
			var driver := hud.watching if hud.watching >= 0 else hud.me
			hud.cam.kart_progress = race.slots[driver].s
			hud.cam.kart_slipping = race.slots[driver].slip > 0
			hud.queue_redraw()
	if race.state == MatchSim.State.COUNTDOWN:
		var n := ceili(race.state_timer)
		if _last_beep != n:
			_last_beep = n
			Sfx.play_ui(self, "beep", -7)
	if _waiting > 0 or (Net.mode == Net.Mode.CLIENT and not _got_snapshot):
		_banner.text = "Aguardando os pilotos…"
	elif split:
		var timer := "CHEGADA EM %d s" % ceili(race.finish_left) if race.finish_left >= 0 else RaceHud.stamp(race.clock)
		_banner.text = "%s      /      %d PILOTOS      /      %s" % [Maps.NAMES[Net.map].to_upper(), race.cars.size(), timer]
	else:
		_banner.text = ""
	if _prev_state != race.state:
		_prev_state = race.state
		if race.state == MatchSim.State.GAME_OVER:
			paused = false
			pause_panel.hide()
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			GameInput.capture_on_click = false
			Sfx.play_ui(self, "whistle", -6)
			scoreboard.show_final(race.winner)
	_update_scoreboard()


func _unhandled_input(event: InputEvent) -> void:
	if not split and not scoreboard.final_mode and event.is_action_pressed("pause"):
		_set_paused(not paused)
	elif not split and not paused and not scoreboard.final_mode:
		camera.handle_local_input(event)


func _play_again() -> void:
	if Net.mode != Net.Mode.OFFLINE:
		return
	race.restart_match()
	_prev_state = -1
	scoreboard.hide_board()
	for hud in _views:
		hud.watching = -1
	camera.target = car_nodes[local_index]
	if split:
		split.kickoff()
		_set_paused(not split.missing.is_empty())
	else:
		camera.snap()
		_set_paused(false)
	for n in car_nodes:
		n.reset_physics_interpolation()


func on_peer_left(peer_id: int) -> void:
	_ready_ids.erase(peer_id)
	if _peer_car.has(peer_id):
		race.player_left(_peer_car[peer_id])
		_peer_car.erase(peer_id)


func on_command(peer_id: int, cmd: String) -> void:
	if cmd == "kart_ready" and _peer_car.has(peer_id):
		_ready_ids[peer_id] = true


func on_events(received: Array) -> void:
	race.events.append_array(received)


func on_snapshot(data: PackedByteArray) -> void:
	var buf := StreamPeerBuffer.new()
	buf.data_array = data
	if data.is_empty() or buf.get_u8() != car_nodes.size():
		return
	var ack := 0
	for i in car_nodes.size():
		var seq := buf.get_u32()
		if i == local_index:
			ack = seq
	var old := race.cars[local_index].pos + _visual_offset
	var before := race.tick
	race.read_snapshot(buf)
	if race.tick == before:
		return
	_last_snapshot_ms = Time.get_ticks_msec()
	_got_snapshot = true
	while not _history.is_empty() and _history[0][0] <= ack:
		_history.pop_front()
	if _predicting():
		for j in range(maxi(_history.size()-12,0), _history.size()):
			race.drive(local_index, _history[j][1], RL.DT)
		_visual_offset = (old - race.cars[local_index].pos).limit_length(.48)
	else:
		_visual_offset = Vector3.ZERO


func _predicting() -> bool:
	return race.state == MatchSim.State.PLAYING and not race.cars[local_index].is_demoed and race.slots[local_index].finish < 0


func _client_tick() -> void:
	if not _got_snapshot and Time.get_ticks_msec() - _last_ready > 600:
		Net.send_host_command("kart_ready")
		_last_ready = Time.get_ticks_msec()
		return
	var c := _read_local()
	_seq += 1
	_history.append([_seq,c])
	if _history.size() > 120:
		_history.pop_front()
	var n := mini(4, _history.size())
	var buf := StreamPeerBuffer.new()
	buf.put_u32(_seq)
	buf.put_u8(n)
	for j in range(_history.size()-n, _history.size()):
		(_history[j][1] as CarControls).write(buf)
	Net.send_inputs(buf.data_array)
	if _predicting():
		race.drive(local_index, c, RL.DT)
	_visual_offset *= .84
