extends Node
## Rixa dos Pilotos. Um único palco para todos os controles.
## Na LAN só o host aceita escolhas, simula golpes, cria itens e decide o vencedor.
const Sim := preload("res://scripts/brawl_sim.gd")
const View := preload("res://scripts/brawl_view.gd")
const Hud := preload("res://scripts/brawl_hud.gd")
const Picker := preload("res://scripts/brawl_picker.gd")
const ANY := -2
var session = Net
var sim := Sim.new()
var view: View
var hud: Hud
var picker: Picker
var canvas := Control.new()
var overlay: ColorRect
var countdown := 3.
var names := []
var ids := []
var confirmed := []
var bots := []
var local := []
var devices := {}
var peers := {}
var _stick := {}
var _keys := {}
var _seen := {}
var _taps := {}
var _tick := 0
var _serial := 0
var _ack := []
var _leaving := false
var _round_id := 0
var _menu_lock := 0.
var _last_sent := -1

func _ready() -> void:
	GameInput.capture_on_click = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(canvas)
	canvas.theme = UI.theme()
	canvas.size = Vector2(1600,900)
	_center()
	get_viewport().size_changed.connect(_center)
	if session.mode != Net.Mode.OFFLINE:
		session.game = self
		session.host_left.connect(_leave)
		var ordered: Array = session.players.keys()
		ordered.sort_custom(func(a,b):return session.players[a].car < session.players[b].car)
		for peer in ordered:
			peers[peer] = names.size()
			_seat(session.players[peer].name,ANY if peer == session.my_id() else null)
	elif not session.local_players.is_empty():
		for p in session.local_players: _seat(p.name,p.device)
		Input.joy_connection_changed.connect(_device_changed)
	else:
		_seat(session.local_name,ANY)
		for j in clampi(session.bot_match.get("opponents",3),1,5):
			_seat("Bot %d"%(j+1),null,true)
		sim.difficulty = clampi(session.bot_match.get("level",1),0,2)
	if local.is_empty():
		_leave.call_deferred()
		return
	_select()

func _exit_tree() -> void:
	if session.game == self: session.game = null
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _center() -> void:
	canvas.position = ((get_viewport().get_visible_rect().size-canvas.size)*.5).round()

func _seat(title: String, device, bot := false) -> void:
	var i := names.size()
	if device != null:
		devices[i] = device
		local.append(i)
	names.append(title)
	ids.append(i%4)
	confirmed.append(bot)
	bots.append(bot)
	_ack.append(0)

func _select() -> void:
	_close()
	if view:
		view.queue_free()
		hud.queue_free()
		view = null
		hud = null
	_keys.clear()
	_seen.clear()
	_taps.clear()
	for i in ids.size():
		confirmed[i] = bots[i]
	Settings.play_menu_music()
	picker = Picker.new()
	canvas.add_child(picker)
	picker.picked.connect(func(id): _choose(local[0],id,false))
	picker.confirmed_local.connect(func(): _choose(local[0],ids[local[0]],true))
	picker.cancelled.connect(func(): _cancel(local[0]))
	_refresh()

func _refresh() -> void:
	if picker: picker.refresh(names,View.COLORS,ids,confirmed,local,bots)

func _choose(slot: int, id: int, lock: bool) -> void:
	if not picker or (confirmed[slot] and id != ids[slot]): return
	ids[slot] = wrapi(id,0,View.PILOTS.size())
	confirmed[slot] = lock
	_refresh()
	if session.mode == Net.Mode.CLIENT:
		_serial += 1
		session.send_host_command("pilot %d %d %d %d"%[_round_id,_serial,ids[slot],int(lock)])
	else:
		_maybe_start()

func _cancel(slot: int) -> void:
	if confirmed[slot]:
		_choose(slot,ids[slot],false)
	else:
		_leave()

func _maybe_start() -> void:
	if not picker: return
	if not confirmed.has(false):
		_begin()
	if session.is_host(): _broadcast()

func _begin() -> void:
	if picker:
		picker.queue_free()
		picker = null
	_close()
	Settings.stop_menu_music()
	countdown = 3.
	_last_sent = -1
	sim.temple = session.map == Maps.TEMPLE
	sim.setup(ids,randi() if session.mode == Net.Mode.OFFLINE else session.match_seed+_round_id)
	view = View.new()
	view.temple = sim.temple
	add_child(view)
	view.start(ids)
	hud = Hud.new()
	canvas.add_child(hud)
	hud.setup(names,ids)
	view.sync(sim,.2,false)

func _rematch() -> void:
	if session.mode == Net.Mode.CLIENT: return
	_round_id += 1
	_select()
	if session.is_host(): _broadcast()

func _leave() -> void:
	if _leaving: return
	_leaving = true
	if session.is_host():
		session.back_to_lobby()
	else:
		session.leave()
		get_tree().change_scene_to_file("res://scenes/menu.tscn")

func _device_changed(device: int, connected: bool) -> void:
	if connected or device not in devices.values(): return
	if view and not overlay: _menu(false)
	if picker:
		confirmed[devices.find_key(device)] = false
		_refresh()

func _input(event: InputEvent) -> void:
	if _leaving or local.is_empty(): return
	var keyboard := event is InputEventKey
	var pad := event is InputEventJoypadButton
	var analog := event is InputEventJoypadMotion
	if not keyboard and not pad and not analog: return
	if not analog and (not event.pressed or event.is_echo()): return
	var k: int = (event.keycode if event.keycode else event.physical_keycode) if keyboard else 0
	var b: int = event.button_index if pad else -1
	var slot: int = local[0]
	if devices[local[0]] != ANY:
		var found = devices.find_key(-1 if keyboard else event.device)
		slot = -1 if found == null else int(found)
	var cancel := k == KEY_ESCAPE or b == JOY_BUTTON_B
	if overlay:
		if cancel or b == JOY_BUTTON_START:
			if sim.winner < 0: _close()
			else: _leave()
			get_viewport().set_input_as_handled()
		return
	if not picker:
		if k == KEY_ESCAPE or b == JOY_BUTTON_START:
			_menu(false)
			get_viewport().set_input_as_handled()
		return
	if slot < 0:
		if k == KEY_ESCAPE: _leave()
		return
	var direction := 0
	if analog:
		if event.axis != JOY_AXIS_LEFT_X: return
		var axis: float = event.axis_value
		if absf(axis)<.36: _stick[event.device]=0
		if absf(axis)<.63 or _stick.get(event.device,0)==signi(int(axis*10)): return
		direction = 1 if axis>0. else -1
		_stick[event.device] = direction
	elif k in [KEY_A,KEY_LEFT] or b == JOY_BUTTON_DPAD_LEFT: direction = -1
	elif k in [KEY_D,KEY_RIGHT] or b == JOY_BUTTON_DPAD_RIGHT: direction = 1
	if cancel:
		_cancel(slot)
	elif direction:
		_choose(slot,ids[slot]+direction,false)
	elif k in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE] or b in [JOY_BUTTON_A,JOY_BUTTON_START]:
		_choose(slot,ids[slot],true)
	else: return
	get_viewport().set_input_as_handled()

func _read(device: int) -> int:
	var mask := 0
	if device < 0:
		if Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A): mask |= Sim.LEFT
		if Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D): mask |= Sim.RIGHT
		if Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_W): mask |= Sim.UP
		if Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_S): mask |= Sim.DOWN
		if Input.is_key_pressed(KEY_SPACE): mask |= Sim.JUMP
		if Input.is_key_pressed(KEY_J) or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT): mask |= Sim.ATTACK
		if Input.is_key_pressed(KEY_K) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT): mask |= Sim.SPECIAL
		if Input.is_key_pressed(KEY_SHIFT): mask |= Sim.GUARD
		if Input.is_key_pressed(KEY_E): mask |= Sim.GRAB
	if device == -1: return mask
	var pads: Array = Input.get_connected_joypads() if device == ANY else [device]
	for joy: int in pads:
		var x := Input.get_joy_axis(joy,JOY_AXIS_LEFT_X)
		var y := Input.get_joy_axis(joy,JOY_AXIS_LEFT_Y)
		if x < -.38 or Input.is_joy_button_pressed(joy,JOY_BUTTON_DPAD_LEFT): mask |= Sim.LEFT
		if x > .38 or Input.is_joy_button_pressed(joy,JOY_BUTTON_DPAD_RIGHT): mask |= Sim.RIGHT
		if y < -.48 or Input.is_joy_button_pressed(joy,JOY_BUTTON_DPAD_UP): mask |= Sim.UP
		if y > .48 or Input.is_joy_button_pressed(joy,JOY_BUTTON_DPAD_DOWN): mask |= Sim.DOWN
		if Input.is_joy_button_pressed(joy,JOY_BUTTON_A): mask |= Sim.JUMP
		if Input.is_joy_button_pressed(joy,JOY_BUTTON_X): mask |= Sim.ATTACK
		if Input.is_joy_button_pressed(joy,JOY_BUTTON_Y): mask |= Sim.SPECIAL
		if Input.is_joy_button_pressed(joy,JOY_BUTTON_LEFT_SHOULDER): mask |= Sim.GUARD
		if Input.is_joy_button_pressed(joy,JOY_BUTTON_RIGHT_SHOULDER): mask |= Sim.GRAB
	return mask

func _process(dt: float) -> void:
	if _leaving or not view: return
	_menu_lock = maxf(0.,_menu_lock-dt)
	if overlay and session.mode == Net.Mode.OFFLINE: return
	view.sync(sim,dt,session.mode == Net.Mode.CLIENT)
	hud.sync(sim,countdown)
	if sim.winner >= 0 and (not overlay or not overlay.has_meta("won")):
		_close()
		_menu(true)

func _physics_process(dt: float) -> void:
	if _leaving: return
	_tick += 1
	if picker or sim.winner >= 0:
		if session.is_host() and _tick%15 == 0: _broadcast()
		return
	if overlay and session.mode == Net.Mode.OFFLINE: return
	if session.mode == Net.Mode.CLIENT:
		var value := 0 if overlay or _menu_lock>0. else _read(ANY)
		if value != _last_sent or _tick%3 == 0:
			var data := PackedByteArray()
			data.resize(2)
			data.encode_u16(0,value)
			session.send_inputs(data)
			_last_sent = value
		return
	countdown = maxf(-1.,countdown-dt)
	if countdown <= 0.:
		var inputs := []
		for i in ids.size():
			if bots[i]: inputs.append(-1)
			elif i in devices: inputs.append(0 if overlay or _menu_lock>0. else _read(devices[i]))
			else:
				inputs.append((_keys.get(i,0) | _taps.get(i,0)) if _tick-_seen.get(i,0) < 32 else 0)
				_taps[i] = 0
		sim.step(inputs,dt)
		if not sim.events.is_empty():
			view.effects(sim.events)
			if session.is_host(): session.send_events(sim.events)
	if session.is_host() and (_tick%3 == 0 or sim.winner >= 0):
		_broadcast()

func on_remote_inputs(peer: int, data: PackedByteArray) -> void:
	if not peers.has(peer) or data.size()!=2 or not view: return
	var slot: int = peers[peer]
	var value := data.decode_u16(0) & 511
	if countdown <= 0.:
		_taps[slot] = _taps.get(slot,0) | (value & ~int(_keys.get(slot,0)))
	_keys[slot] = value
	_seen[slot] = _tick

func on_command(peer: int, cmd: String) -> void:
	if not picker or not peers.has(peer) or cmd.length()>64: return
	var args := cmd.split(" ")
	if args.size()!=5 or args[0]!="pilot": return
	for i in range(1,5):
		if not args[i].is_valid_int(): return
	var slot: int = peers[peer]
	if int(args[1]) != _round_id or int(args[2]) <= _ack[slot] or int(args[3]) not in range(4): return
	_ack[slot] = int(args[2])
	_choose(slot,int(args[3]),int(args[4])==1)

func on_peer_left(peer: int) -> void:
	if not peers.has(peer): return
	var i: int = peers[peer]
	peers.erase(peer)
	bots[i] = true
	confirmed[i] = true
	_refresh()
	_maybe_start()

func _broadcast() -> void:
	var seats := PackedByteArray()
	for i in ids.size():
		seats.append(ids[i] | (4 if confirmed[i] else 0) | (8 if bots[i] else 0))
	session.send_snapshot(var_to_bytes([_round_id,seats,PackedInt32Array(_ack),countdown,sim.snapshot() if view else []]))

func on_snapshot(bytes: PackedByteArray) -> void:
	if _leaving or bytes.size()>4096: return
	var packet = bytes_to_var(bytes)
	if not packet is Array or packet.size()!=5 or not packet[1] is PackedByteArray or not packet[2] is PackedInt32Array: return
	if packet[1].size()!=ids.size() or packet[2].size()!=ids.size() or not packet[4] is Array or packet[0]<_round_id: return
	if packet[0] != _round_id:
		_round_id = packet[0]
		if not picker: _select()
	for i in ids.size():
		if i in local and packet[2][i] < _serial and packet[4].is_empty(): continue
		ids[i] = packet[1][i]&3
		confirmed[i] = bool(packet[1][i]&4)
		bots[i] = bool(packet[1][i]&8)
	if packet[4].is_empty():
		_refresh()
		return
	if picker: _begin()
	if not sim.apply_snapshot(packet[4]): return
	countdown = packet[3]

func on_events(events: Array) -> void:
	if view: view.effects(events)

func _close() -> void:
	if overlay:
		overlay.queue_free()
		overlay = null
		_menu_lock = .15

func _menu(done: bool) -> void:
	if overlay: return
	overlay = ColorRect.new()
	if done: overlay.set_meta("won",true)
	overlay.color = Color("030a1c99")
	overlay.position = -Vector2(6400,3600)
	overlay.size = Vector2(14400,8100)
	canvas.add_child(overlay)
	var panel := PanelContainer.new()
	overlay.add_child(panel)
	panel.position = Vector2(6400+400,3600+244)
	panel.custom_minimum_size = Vector2(800,412)
	panel.add_theme_stylebox_override("panel",UI._box(Color("081225f7"),UI.ACCENT,0,0,8,0.,12,4))
	var list := VBoxContainer.new()
	panel.add_child(list)
	list.alignment = BoxContainer.ALIGNMENT_CENTER
	list.add_theme_constant_override("separation",15)
	var heading := "PAUSA" if session.mode == Net.Mode.OFFLINE else "A LUTA CONTINUA NA REDE"
	if done:
		heading = "VITÓRIA DE P%d   /   %s"%[sim.winner+1,str(names[sim.winner]).to_upper()]
	list.add_child(UI.label("RIXA DOS PILOTOS     /     "+Maps.NAMES[session.map].to_upper(),19,UI.ACCENT))
	list.add_child(UI.label(heading,32,View.COLORS[sim.winner] if done else UI.TEXT))
	var lines := "Mover   WASD / Analógico      Pular   Espaço / A      Defesa   Shift / LB\nAtacar   J / X      Especial   K / Y      Item ou agarrão   E / RB\nUse ↑ + especial para voltar. Com ↓ + pulo, desça da plataforma."
	if done:
		var winner: Dictionary = sim.fighters[sim.winner]
		lines = "%s     /     %d eliminações     /     %d vidas restantes"%[View.PILOTS[winner.id],winner.kos,winner.lives]
		if session.mode == Net.Mode.CLIENT: lines += "\nAguarde o host iniciar a revanche ou voltar ao lobby."
	list.add_child(UI.label(lines,20,UI.TEXT_DIM))
	var first: Button
	if not done: first = UI.button("CONTINUAR",_close)
	elif session.mode != Net.Mode.CLIENT: first = UI.button("ESCOLHER PILOTOS E JOGAR DE NOVO",_rematch)
	if first: list.add_child(first)
	var back := UI.button("VOLTAR AO LOBBY" if session.is_host() else "SAIR PARA O MENU",_leave)
	list.add_child(back)
	(first if first else back).grab_focus()
