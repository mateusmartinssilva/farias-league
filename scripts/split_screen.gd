extends Control
## Uma única arena e simulação. Cada câmera só renderiza os pixels do próprio jogador.
signal devices_changed

const HEADER := 64.0
const GAP := 4.0
var cameras: Array[GameCamera] = []
var views: Array[SubViewport] = []
var tiles: Array[Control] = []
var overlays: Array[PlayerOverlay] = []
var combat_huds: Array[CombatView] = []
var missing := {}
var _sim: MatchSim
var _cars: Array[Car]
var _replay := false
var _was_disabled := false
var _root_audio := true
var _suspended := false
var _focuses := PackedVector3Array()


func setup(sim: MatchSim, cars: Array[Car], ball: Node3D, players: Array, kart := false) -> void:
	_sim = sim
	_cars = cars
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	theme = UI.theme()
	var root := get_viewport()
	_was_disabled = root.disable_3d
	_root_audio = root.audio_listener_enable_3d
	root.disable_3d = true
	root.audio_listener_enable_3d = false
	_focuses.resize(6)
	for i in players.size():
		var view := SubViewport.new()
		views.append(view)
		view.world_3d = root.world_3d
		view.gui_disable_input = true
		view.audio_listener_enable_3d = i == 0
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(view)
		var cam := GameCamera.new()
		cameras.append(cam)
		cam.device = players[i].device
		cam.target = cars[i]
		cam.kart = kart
		cam.ball = ball
		# Bits 9–14 identificam o foco individual no vidro e nos obstáculos.
		cam.cull_mask = 7 | (1 << (i + 8))
		view.add_child(cam)
		cam.set_process_unhandled_input(false)
		if sim.battle_only:
			cam.ball_cam = false
		cam.make_current()
		var tile := Control.new()
		tiles.append(tile)
		tile.clip_contents = true
		tile.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(tile)
		var surface := TextureRect.new()
		surface.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		surface.stretch_mode = TextureRect.STRETCH_SCALE
		surface.texture = view.get_texture()
		surface.mouse_filter = MOUSE_FILTER_IGNORE
		tile.add_child(surface)
		surface.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		if kart:
			continue
		var overlay := PlayerOverlay.new()
		overlay.sim = sim
		overlay.index = i
		overlay.cam = cam
		overlay.cars = cars
		overlay.mouse_filter = MOUSE_FILTER_IGNORE
		tile.add_child(overlay)
		overlay.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		overlays.append(overlay)
	resized.connect(_layout)
	get_window().size_changed.connect(_layout)
	Input.joy_connection_changed.connect(_connection)
	apply_quality()
	_layout()


func build_combat(game: Node3D) -> CombatView:
	for i in tiles.size():
		var hud := CombatView.new()
		tiles[i].add_child(hud)
		if i == 0:
			hud.setup(game, _sim, _cars, i, cameras[i])
		else:
			hud.setup_hud(_sim, _cars, i, cameras[i])
		combat_huds.append(hud)
	return combat_huds[0]


func apply_quality() -> void:
	for view in views:
		Quality.apply_viewport(view)


func _exit_tree() -> void:
	get_viewport().disable_3d = _was_disabled
	get_viewport().audio_listener_enable_3d = _root_audio


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("071023"))


func _layout() -> void:
	if size.x < 1 or size.y <= HEADER:
		return
	var scale_px := Vector2(get_window().size) / size
	var count := tiles.size()
	var area := size.y - HEADER
	for i in count:
		var cols := 2 if count <= 4 or (count == 5 and i >= 3) else 3
		var rows := 1 if count == 2 or (count == 3 and i == 0) else 2
		var col := i % cols
		var row := 1 if i >= (2 if count <= 4 else 3) else 0
		if count == 3:
			col = mini(i, 1)
		elif count == 5 and row == 1:
			col = i - 3
		var extent := Vector2((size.x + GAP) / cols, (area + GAP) / rows)
		var pos := Vector2(col, row) * extent + Vector2(0, HEADER)
		tiles[i].position = pos.round()
		tiles[i].size = (pos + extent - Vector2.ONE * GAP).round() - pos.round()
		views[i].size = Vector2i((tiles[i].size * scale_px).round()).maxi(2)
	queue_redraw()


func update_views(paused: bool, replaying: bool) -> void:
	if replaying != _replay:
		_replay = replaying
		visible = not replaying
		get_viewport().disable_3d = not replaying
		get_viewport().audio_listener_enable_3d = replaying and _root_audio
		views[0].audio_listener_enable_3d = not replaying
	if _suspended != (paused or replaying):
		_suspended = paused or replaying
		for view in views:
			view.render_target_update_mode = SubViewport.UPDATE_DISABLED if _suspended else SubViewport.UPDATE_ALWAYS
	var scale_3d := get_viewport().scaling_3d_scale
	for i in cameras.size():
		var cam := cameras[i]
		cam.set_process(not paused and not replaying)
		cam.rear_allowed = not paused and not replaying and not _sim.cars[i].is_demoed
		if views[i].scaling_3d_scale != scale_3d:
			views[i].scaling_3d_scale = scale_3d
		if not replaying and not paused:
			if not overlays.is_empty():
				overlays[i].queue_redraw()
			if not combat_huds.is_empty():
				combat_huds[i].visible = _sim.state != MatchSim.State.GAME_OVER and _sim.state != MatchSim.State.GOAL
	if paused or replaying or device_index(GameInput.KEYBOARD) < 0:
		GameInput.consume_mouse_look()


func current_focuses() -> PackedVector3Array:
	_focuses.fill(Vector3(0, -1000, 0))
	for i in cameras.size():
		var target := cameras[i].target
		if not target.physics.is_demoed:
			_focuses[i] = target.global_position
	return _focuses


func on_demo(victim: int, attacker: int) -> void:
	# O jogo continua para os demais. Só a vítima acompanha ao vivo quem a eliminou.
	if attacker >= 0 and attacker != victim and not _sim.cars[attacker].is_demoed:
		cameras[victim].target = _cars[attacker]
		cameras[victim].snap()
		overlays[victim].killer = _sim.car_name[attacker]


func restore_player(i: int) -> void:
	cameras[i].target = _cars[i]
	cameras[i].snap()
	if not overlays.is_empty():
		overlays[i].killer = ""


func kickoff() -> void:
	for i in cameras.size():
		restore_player(i)


func device_index(device: int) -> int:
	for i in cameras.size():
		if cameras[i].device == device:
			return i
	return -1


func scoreboard_pressed() -> bool:
	for cam in cameras:
		if cam.device >= 0 and Input.is_joy_button_pressed(cam.device, JOY_BUTTON_BACK):
			return true
	return false


func check_devices(connected: Array) -> void:
	for cam in cameras:
		if cam.device >= 0 and not connected.has(cam.device):
			_connection(cam.device, false)


func _connection(device: int, connected: bool) -> void:
	var i := device_index(device)
	if i < 0:
		return
	if connected:
		missing.erase(i)
	else:
		missing[i] = true
	devices_changed.emit()


func claim_device(device: int) -> bool:
	if missing.is_empty() or device_index(device) >= 0:
		return false
	var i: int = missing.keys()[0]
	cameras[i].device = device
	Net.local_players[i].device = device
	missing.erase(i)
	devices_changed.emit()
	return true


class PlayerOverlay extends Control:
	const INK := Color("081426e8")
	const GOLD := Color("ffbf50")
	var sim: MatchSim
	var cam: GameCamera
	var cars: Array[Car]
	var index: int
	var killer := ""


	func _draw() -> void:
		var font := get_theme_default_font()
		var me := sim.cars[index]
		var accent: Color = Car.TEAM_COLORS[sim.car_team[index]].lightened(.22)
		var title := "J%d    %s" % [index + 1, sim.car_name[index]]
		var w := minf(268, font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 21).x + 34)
		draw_rect(Rect2(14, 12, w, 36), INK)
		draw_rect(Rect2(14, 12, 5, 36), accent)
		draw_string(font, Vector2(30, 38), title, HORIZONTAL_ALIGNMENT_LEFT, w - 23, 21, accent)
		if me.is_demoed:
			var note := "VOLTA EM %.1f s" % maxf(0, me.demo_respawn_timer)
			if not killer.is_empty():
				note = "Eliminado por %s   ·   %s" % [killer, note]
			draw_rect(Rect2(0, size.y - 56, size.x, 56), INK)
			draw_string(font, Vector2(0, size.y - 21), note, HORIZONTAL_ALIGNMENT_CENTER, size.x, 21)
			return
		var pos := size - Vector2(155, 71)
		draw_rect(Rect2(pos, Vector2(141, 58)), INK)
		draw_string(font, pos + Vector2(13, 31), "BOOST", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, GOLD)
		draw_string(font, pos + Vector2(66, 33), str(int(me.boost)), HORIZONTAL_ALIGNMENT_RIGHT, 62, 28)
		draw_rect(Rect2(pos + Vector2(13, 41), Vector2(115, 7)), Color("354159"))
		draw_rect(Rect2(pos + Vector2(13, 41), Vector2(1.15 * me.boost, 7)), GOLD)
		var rear := cam.rear_allowed and GameInput.rear_pressed(cam.device)
		if rear or (not sim.battle_only and not cam.ball_cam):
			var tag := "RETROVISOR" if rear else "CÂMERA LIVRE"
			draw_rect(Rect2(14, 49, 146, 25), INK)
			draw_string(font, Vector2(14, 67), tag, HORIZONTAL_ALIGNMENT_CENTER, 146, 15)
		if sim.twisted_metal:
			return
		var ratio := size / cam.get_viewport().get_visible_rect().size
		for i in cars.size():
			if i == index or not cars[i].visible:
				continue
			var point := cars[i].get_global_transform_interpolated().origin + Vector3.UP * 1.15
			if not cam.is_position_in_frustum(point) or cam.global_position.distance_squared_to(point) < 36:
				continue
			var p := (cam.unproject_position(point) * ratio).round() - Vector2(0, 14)
			var color: Color = Car.TEAM_COLORS[sim.car_team[i]].lightened(.3)
			var label := "J%d" % (i + 1)
			draw_rect(Rect2(p - Vector2(16, 24), Vector2(32, 22)), INK)
			draw_string(font, p - Vector2(16, 7), label, HORIZONTAL_ALIGNMENT_CENTER, 32, 16, color)
