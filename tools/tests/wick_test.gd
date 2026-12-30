extends SceneTree
## godot --headless --path . --script res://tools/tests/wick_test.gd
const FILE := "john_wick.glb"
var count := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	count += 1
	if not ok:
		print("FALHA ", label)
		failures += 1


func _jumps(pose: SkinLoader.Wick) -> void:
	for trial in ["curto", "longo", "duplo", "giro"]:
		var physics := CarPhysics.new()
		physics.reset(Transform3D(Basis.IDENTITY, Vector3.UP * RL.CAR_SPAWN_REST_Z))
		var input := CarControls.new()
		var lift := 0.0
		var fall := 0.0
		var crouch := 0.0
		var impulse_count := 0
		var moved := false
		for frame in range(-30, 420):
			input.jump = frame >= 0 and frame < (1 if trial == "curto" else 26)
			if frame == 55 and trial in ["duplo", "giro"]:
				input.jump = true
				input.pitch = -1.0 if trial == "giro" else 0.0
			else:
				input.pitch = 0.0
			physics.step(input, RL.DT)
			var before := physics.get_transform()
			var vel := physics.vel
			var age := pose._kick_age
			pose.drive(physics, RL.DT)
			moved = moved or before != physics.get_transform() or physics.vel != vel
			if pose._kick_age < age:
				impulse_count += 1
			var action: Vector4 = pose._material.get_shader_parameter("leap")
			if pose._air == 1.0:
				lift = maxf(lift, pose._spine.rotation.x)
				fall = minf(fall, pose._spine.rotation.x)
			crouch = maxf(action.w, crouch)
		_check(not moved, trial + " preserva a física")
		_check(impulse_count == (2 if trial in ["duplo", "giro"] else 1), trial + " impulsos")
		_check(lift > .12 and fall < -.03, trial + " inclinação na subida e na descida")
		# No giro o teto ou a lateral podem tocar a arena antes das patas.
		if trial != "giro":
			_check(crouch > .4, trial + " amortecimento do pouso")
		_check(pose._air == 0.0 and pose._spine.position.is_zero_approx(), trial + " repouso")


func _run() -> void:
	_check(FILE in SkinLoader.list_skins() and SkinLoader.display_name(FILE) == "John Wick", "garagem")
	var preview := SkinLoader.load_skin(FILE, Color.BLUE)
	root.add_child(preview)
	_check(preview is SkinLoader.Wick, "controlador")
	var idle := preview as SkinLoader.Wick
	_check(idle._steps == null and idle._material != null, "prévia silenciosa")
	var clock := idle._time
	await process_frame
	await process_frame
	_check(idle._time > clock, "movimento em repouso")
	var car_script = load("res://scripts/car.gd")
	var cars := []
	for i in 2:
		var car = car_script.new()
		car.skin_file = FILE
		car.team = i
		car.boost_style = i
		car.is_local = i == 0
		root.add_child(car)
		cars.append(car)
		var pose: SkinLoader.Wick = car._wick
		_check(pose != null and not pose.is_processing(), "sincronização com a física")
		_check(pose._body.mesh == idle._body.mesh and pose._material != idle._material, "malha em cache e pose independente")
		_check(pose._steps.stream != null and not car._engine.playing, "som das patas")
		car.physics.is_on_ground = true
		car.physics.pos = Vector3(2, .17, 1)
		car.physics.basis = Basis(Vector3.UP, .67)
		car.sync_from_physics()
		_check(pose._run == 0.0 and pose._air == 0.0 and pose._boost == 0.0, "parado")
		car.physics.vel = car.physics.forward() * 13.0
		car.physics.is_boosting = true
		for tick in 40:
			car.sync_from_physics()
		_check(pose._run == 1.0 and pose._boost == 1.0 and pose._phase > 0.0, "corrida e boost")
		_check(idle._run == 0.0 and idle._boost == 0.0, "garagem independente")
		for tick in 5:
			car.sync_from_physics()
			await process_frame
			for j in 2:
				var marker := pose.find_child("WickJetLeft" if j == 0 else "WickJetRight", true, false) as Node3D
				var spot: Node3D = car._fire_trails[j].source if i == 0 else car._smoke[j].source
				_check(spot.global_position.distance_to(marker.global_position) < .001, "posição do bocal durante a passada")
				_check(spot.global_basis.z.normalized().dot(marker.global_basis.z.normalized()) > .999, "eixo do bocal")
		car.physics.is_on_ground = false
		car.physics.is_boosting = false
		for tick in 32:
			car.sync_from_physics()
		_check(pose._air == 1.0 and pose._run == 0.0 and pose._boost == 0.0, "recolher patas no ar")
		var flight: Vector4 = pose._material.get_shader_parameter("leap")
		for tick in 20:
			car.sync_from_physics()
		var later: Vector4 = pose._material.get_shader_parameter("leap")
		_check(later.z > flight.z and pose._air == 1.0, "movimento contínuo no ar mesmo sem sinal de pulo")
		car.physics.is_demoed = true
		car.sync_from_physics()
		_check(not car.visible and pose._phase == 0.0 and not pose._steps.playing, "eliminação")
		_check(pose._flight == 0.0 and pose._kick == 0.0 and pose._impact == 0.0, "limpar salto na eliminação")
		car.physics.is_demoed = false
		car.physics.is_on_ground = true
		car.physics.vel = Vector3.ZERO
		car.sync_from_physics()
		_check(car.visible and pose._air == 0.0 and pose._run == 0.0, "retorno")
	_jumps(cars[0]._wick)
	_check(cars[0]._wick._material != cars[1]._wick._material, "dois jogadores")
	for car in cars:
		car.set_skin(SkinLoader.DEFAULT_SKIN)
		car.sync_from_physics()
		_check(car._wick == null and car._engine.playing, "troca para carro com motor")
		car.queue_free()
	preview.queue_free()
	await create_timer(.13).timeout
	print("wick_test: ", count - failures, "/", count)
	quit(0 if failures == 0 else 1)
