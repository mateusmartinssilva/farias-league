extends SceneTree
## godot --headless --path . --script res://tools/tests/exhaust_test.gd

const COUNTS := {
	"john_wick.glb": 2, "buzz_rc.glb": 2, "woody_rex.glb": 2,
	"knuckles_kart.glb": 2, "cj_tronco.glb": 2, "leon_banana.glb": 2, "goku_nuvem.glb": 1, "shrek_vespa.glb": 1,
	"flintstones.glb": 2, "toyota_supra.glb": 1, "mazda_rx7.glb": 1, "bmw_m3_gtr.glb": 2, "golf_gti.glb": 4,
	"mario_kart.glb": 2, "crash_kart.glb": 4, "bob_esponja.glb": 1, "BYD_dolphin_mini.glb": 2,
	"c4.glb": 1, "corsa_wind.glb": 1, "fox.glb": 1, "maquina_misterio.glb": 2,
	"mate.glb": 1, "octane.glb": 2, "relampago_McQueen.glb": 4,
}
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FALHA: ", label)


func _run() -> void:
	var script = load("res://scripts/car.gd")
	var settings := root.get_node("Settings")
	var cars := [script.new(), script.new()]
	for i in 2:
		cars[i].boost_style = i
		root.add_child(cars[i])
	for file in COUNTS:
		var count: int = COUNTS[file]
		var fire = cars[0]
		var smoke = cars[1]
		var sports_car: bool = file in ["toyota_supra.glb", "mazda_rx7.glb", "golf_gti.glb", "bmw_m3_gtr.glb"]
		for car in cars:
			car.set_skin(file)
			if sports_car:
				_check(not car._wheels.has(null), file + " quatro rodas")
				for w in 4:
					car.physics.w_spin[w] = .73
			car.physics.is_boosting = true
			car.physics.is_on_ground = true
			car.physics.pos = Vector3(4, 7, -9)
			car.physics.basis = Basis(Vector3.FORWARD, 1.3) * Basis(Vector3.UP, -.93)
			car.sync_from_physics()
			if sports_car:
				for w in 4:
					var wheel := car._wheels[w] as Node3D
					var base: Transform3D = car._wheel_base[w]
					_check(wheel != null and wheel.position.is_equal_approx(base.origin)
						and not wheel.basis.is_equal_approx(base.basis), file + " giro no centro da roda")
		await process_frame
		_check(fire._flames.size() == count and fire._embers.size() == count and fire._fire_trails.size() == count, file + " fogo")
		_check(smoke._smoke.size() == count and smoke._embers.is_empty() and fire._smoke.is_empty(), file + " fumaça")
		for level in [Quality.LOW, Quality.MEDIUM, Quality.HIGH]:
			settings.set_quality(level)
			var total := 0
			var puffs := 0.0
			for i in count:
				total += fire._embers[i].amount
				puffs += smoke._smoke[i].rate
			_check(total == Quality.particles(18) * mini(count, 2), file + " limite de faíscas")
			_check(puffs == Quality.particles(130) * mini(count, 2), file + " limite de fumaça")
		for i in count:
			var flame: Node3D = fire._flames[i]
			var spot: Node3D = fire._fire_trails[i].source
			var source: Node3D = smoke._smoke[i].source
			_check(flame.visible and smoke._smoke[i].active, file + " ativação")
			_check(flame.get_parent() == spot and fire._embers[i].get_parent() == spot, file + " mesma saída")
			_check(spot.global_transform.is_equal_approx(source.global_transform), file + " alinhamento")
			_check(flame.global_basis.y.normalized().dot(source.global_basis.z) > .999, file + " inclinação")
			var pos: Vector3 = fire.to_local(spot.global_position)
			if file in ["buzz_rc.glb", "woody_rex.glb"]:
				var jet := fire._skin.find_child("ToyJetLeft" if i == 0 else "ToyJetRight", true, false) as Node3D
				for clip in ["Drive", "Jump"]:
					for car in cars:
						car._anim.play(clip)
						car._anim.seek(.29, true)
						car._anim.pause()
					# A Godot atualiza o RemoteTransform3D ao propagar a transformação.
					await process_frame
					_check(jet != null and spot.global_position.distance_to(jet.global_position) < .002, file + " bocal " + clip)
					_check(spot.global_basis.z.normalized().dot(jet.global_basis.z.normalized()) > .999, file + " eixo")
					_check(spot.global_transform.is_equal_approx(source.global_transform), file + " fumaça " + clip)
			if file == "mario_kart.glb":
				_check(absf(pos.y - .2712) < .002 and absf(pos.z - .4503) < .002, "escapes Mario")
			if file == "crash_kart.glb":
				var mouth := Vector2(.3201, .405) if i < 2 else Vector2(-.0289, .4271)
				_check(Vector2(pos.y, pos.z).distance_to(mouth) < .002, "escapes Crash")
			if file == "bob_esponja.glb":
				var prop := fire._skin.find_child("Helice", true, false) as Node3D
				for t in [.12, .55]:
					fire._anim.play("Jump")
					fire._anim.seek(t, true)
					await process_frame
					_check(spot.global_position.distance_to(prop.global_position) < .012, "acompanha hélice")
		for car in cars:
			car.physics.is_boosting = false
			car.sync_from_physics()
		_check(not fire._flames[0].visible and not smoke._smoke[0].active, file + " desligar")
	for car in cars:
		car.physics.is_demoed = true
		car.sync_from_physics()
		car.queue_free()
	# Deixa o servidor de áudio liberar o motor e o propulsor antes de encerrar.
	await create_timer(.15).timeout
	print("exhaust_test: ", checks - failures, "/", checks)
	quit(0 if failures == 0 else 1)
