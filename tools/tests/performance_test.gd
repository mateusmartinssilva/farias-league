extends SceneTree
## Regressões de desempenho sem conexão de rede e sem alterar as preferências salvas.
## godot --path . --script res://tools/tests/performance_test.gd
## Com --headless a Godot não armazena as transformações das instâncias na GPU.

var checks := 0
var failed := 0


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		print("FALHA: ", label)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_video()
	_effects()
	_ball_trail()
	var game = load("res://scenes/game.tscn").instantiate()
	_pads(game)
	_snapshots(game)
	game.free()
	print("performance_test: ", checks - failed, "/", checks)
	quit(0 if failed == 0 else 1)


func _video() -> void:
	var settings := root.get_node("Settings")
	settings.adaptive_graphics = true
	settings.set_quality(Quality.LOW)
	var full := root.scaling_3d_scale
	_check(Quality.match_scale(Vector2i(1920, 1080), 0) <= 0.601, "limite em Full HD")
	settings.sample_match_frame(0.5)
	for i in 150:
		settings.sample_match_frame(1.0 / 60)
	_check(is_equal_approx(root.scaling_3d_scale, full), "pico isolado")
	for i in 220:
		settings.sample_match_frame(1.0 / 30)
	_check(is_equal_approx(root.scaling_3d_scale, full * 0.70), "queda sustentada")
	for i in 1800:
		settings.sample_match_frame(1.0 / 60)
	_check(is_equal_approx(root.scaling_3d_scale, full), "recuperação")
	settings.set_quality(Quality.MEDIUM)
	settings.adaptive_graphics = false
	for i in 200:
		settings.sample_match_frame(1.0 / 24)
	_check(is_equal_approx(root.scaling_3d_scale, 0.9), "opção desativada")
	settings.set_quality(Quality.HIGH)
	for i in 200:
		settings.sample_match_frame(1.0 / 24)
	_check(is_equal_approx(root.scaling_3d_scale, 1.0), "Alta manual mantém resolução nativa")
	_check(root.msaa_3d == Viewport.MSAA_DISABLED and root.screen_space_aa == Viewport.SCREEN_SPACE_AA_FXAA, "FXAA na Alta")
	settings.adaptive_graphics = true
	for i in 240:
		settings.sample_match_frame(1.0 / 60)
	_check(Quality.level == Quality.HIGH, "PC rápido mantém Alta")
	for i in 65:
		settings.sample_match_frame(1.0 / 30)
	_check(Quality.level == Quality.MEDIUM, "queda para Média")
	for i in 65:
		settings.sample_match_frame(1.0 / 30)
	_check(Quality.level == Quality.LOW and settings.quality == Quality.HIGH, "mantém a preferência")
	settings.restore_graphics()
	_check(Quality.level == Quality.HIGH and is_equal_approx(root.scaling_3d_scale, 1.0), "restaura no menu")
	for i in 150:
		settings.sample_match_frame(0.035 if i % 8 == 0 else 0.012)
	_check(Quality.level == Quality.MEDIUM, "travadas repetidas apesar da média alta")
	settings.adaptive_graphics = false
	_check(Quality.level == Quality.HIGH, "restaura ao desativar")


func _effects() -> void:
	# Car depende de Settings, disponível só depois de inicializar os autoloads.
	var car: GDScript = load("res://scripts/car.gd")
	var effects: GDScript = load("res://scripts/effects.gd")
	var scene := Node3D.new()
	root.add_child(scene)
	for team in [0, 1, 0]:
		effects.explosion(scene, Vector3.ZERO, car.TEAM_COLORS[team])
	var goals := scene.find_children("*", "CPUParticles3D", false, false)
	_check(goals[0].mesh != goals[1].mesh, "cores dos gols separadas")
	_check(goals[0].mesh == goals[2].mesh and goals[0].color_ramp == goals[2].color_ramp, "recursos do replay")
	for team in 2:
		effects.car_explosion(scene, Vector3.ZERO, car.TEAM_COLORS[team])
	var rings := scene.find_children("*", "MeshInstance3D", false, false)
	_check(rings.size() == 2 and rings[0].mesh == rings[1].mesh, "anel da demolição em cache")
	_check(rings[0].material_override != rings[1].material_override, "animações independentes")
	scene.free()


func _ball_trail() -> void:
	var scene := Node3D.new()
	root.add_child(scene)
	scene.add_child(Camera3D.new())
	var trail := BallTrail.new()
	var ball := Node3D.new()
	ball.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	scene.add_child(ball)
	trail.ball = ball
	scene.add_child(trail)
	for i in 4:
		trail._process(BallTrail.SAMPLE_DT)
	_check(trail.mesh.get_surface_count() == 0, "bola parada não gera fita")
	ball.position.x += 0.5
	trail._process(BallTrail.SAMPLE_DT)
	_check(trail.mesh.get_surface_count() == 1, "rastro na aceleração")
	for i in BallTrail.POINTS:
		trail._process(BallTrail.SAMPLE_DT)
	_check(trail.mesh.get_surface_count() == 0, "rastro some depois de frear")
	ball.position.x += 0.5
	trail._process(BallTrail.SAMPLE_DT)
	trail.clear()
	_check(trail._fast_points == 0 and trail.mesh.get_surface_count() == 0, "limpeza no reinício")
	scene.free()


func _pads(game) -> void:
	game._build_pads()
	var sim: MatchSim = game.sim
	for mode in 3:
		for k in sim.pad_timer.size():
			sim.pad_timer[k] = 1.0 if mode == 1 and k % 2 == 0 else 0.0
		game._sync_pads()
		var counts := [0, 0, 0, 0]
		for k in sim.pad_pos.size():
			var big := sim.pad_big[k]
			var group := (2 if big else 0) + int(sim.pad_timer[k] <= 0)
			_check(game._pad_active[k] == int(sim.pad_timer[k] <= 0), "estado do turbo %d" % k)
			if DisplayServer.get_name() != "headless":
				var mm: MultiMesh = game._pad_groups[group]
				var wanted := sim.pad_pos[k] + Vector3.UP * (0.75 if big else 0.06)
				_check(mm.get_instance_transform(counts[group]).origin.is_equal_approx(wanted), "posição do turbo %d" % k)
			counts[group] += 1
		for group in 4:
			_check(game._pad_groups[group].visible_instance_count == counts[group], "quantidade de turbos")


func _packet(host: MatchSim, tick: int) -> PackedByteArray:
	host.tick = tick
	host.cars[0].pos = Vector3(tick, 1, 0)
	host.cars[0].w_spin[0] = tick
	var packet := StreamPeerBuffer.new()
	packet.put_u8(host.cars.size())
	for i in host.cars.size():
		packet.put_u32(tick - i)
	host.write_snapshot(packet)
	return packet.data_array


func _snapshots(game) -> void:
	var host := MatchSim.new()
	game.local_index = 1
	for i in 4:
		host.add_car(i % 2)
		game.sim.add_car(i % 2)
		game._psim.add_car(i % 2)
		game._display.append(CarPhysics.new())
	host.restart_match()
	host.state = MatchSim.State.PLAYING
	game._psim.cars[1] = game._pred
	game._pball = game._psim.ball
	for seq in range(1, 11):
		game._history.append([seq, CarControls.new()])
	for tick in [4, 6, 8, 8, 2]:
		game.on_snapshot(_packet(host, tick))
	_check(game.sim.tick == 8 and game._snaps.size() == 3, "pacotes repetidos ou antigos")
	_check(game._corr_n == 0 and game._pending_ack == 7, "uma correção pendente")
	game._reconcile()
	_check(game._corr_n == 1 and game._pending_ack == -1, "uma correção por lote")
	_check(game._history.size() == 3 and game._history[0][0] == 8, "somente comandos não confirmados")
	_check(game._psim.tick == 3, "três passos de previsão da bola")
	for t in [0.0, 4.0, 5.5, 6.0, 7.0, 8.0, 12.0]:
		game._render_tick = t
		game._interpolate()
		_check(is_equal_approx(game._display[0].pos.x, clampf(t, 4, 8)), "interpolação em %s" % t)
	for t in range(10, 112, 2):
		game.on_snapshot(_packet(host, t))
	_check(game._snaps.size() == 40 and game._latest_tick == 110, "histórico limitado")
