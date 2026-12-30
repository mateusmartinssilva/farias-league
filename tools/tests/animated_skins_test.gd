extends SceneTree
## godot --headless --path . --script res://tools/tests/animated_skins_test.gd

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
	var car_script = load("res://scripts/car.gd")
	var controls := {"bob_esponja.glb": "Helice", "mario_kart.glb": "Mario_Cabeca", "crash_kart.glb": "Crash",
			"flintstones.glb": "Fred_Cabeca", "knuckles_kart.glb": "Knuckles",
			"cj_tronco.glb": "CJ", "leon_banana.glb": "Leon", "goku_nuvem.glb": "Goku_Cabeca",
			"shrek_vespa.glb": "Shrek", "buzz_rc.glb": "Buzz_Cabeca", "woody_rex.glb": "Rex"}
	for file in controls:
		_check(file in SkinLoader.list_skins(), "garagem " + file)
		# A segunda instância usa as malhas do cache e seu próprio AnimationPlayer.
		var cars := []
		for team in 2:
			var car = car_script.new()
			car.skin_file = file
			car.team = team
			root.add_child(car)
			cars.append(car)
			var first_wheel := 2 if file == "flintstones.glb" else 0
			if file in ["goku_nuvem.glb", "woody_rex.glb"]:
				first_wheel = 4
			var end_wheel := 3 if file == "shrek_vespa.glb" else 4
			var ready: bool = car._anim != null and not car._wheels.slice(first_wheel, end_wheel).has(null)
			_check(ready, file + " animações e rodas")
			if not ready:
				continue
			var bounds := SkinLoader._model_aabb(car._skin, Transform3D.IDENTITY)
			_check(absf(bounds.position.y + RL.CAR_SPAWN_REST_Z) < 0.002, file + " no chão")
			_check(absf(bounds.size.z / RL.HITBOX_SIZE.z - 1.0) < 0.08, file + " comprimento")
			var part := car._skin.find_child(controls[file], true, false) as Node3D
			_check(part != null, file + " peça móvel")
			if part == null:
				continue
			var anim: AnimationPlayer = car._anim
			car.physics.is_on_ground = true
			car.sync_from_physics()
			_check(anim.current_animation == "Idle", file + " parado")
			if file == "woody_rex.glb":
				_check(not car._engine.playing and car._rex_sound.stream != null, "passos do Rex")
				_check(not car._wheels.any(func(w): return w != null), "Rex sem rodas")
				_check(car._skin.find_child("Aceno", true, false) != null, "mão do Woody")
			car.physics.vel = Vector3.FORWARD * 12
			for i in 4:
				car.physics.w_spin[i] = .7
			car.sync_from_physics()
			_check(anim.current_animation == "Drive", file + " em movimento")
			if file == "woody_rex.glb":
				car.sync_from_physics()
				var pace := anim.speed_scale
				car.physics.vel = Vector3.FORWARD * 20
				car.sync_from_physics()
				_check(anim.speed_scale > pace, "cadência do Rex")
			for i in range(first_wheel, end_wheel):
				_check(not car._wheels[i].basis.is_equal_approx(car._wheel_base[i].basis), file + " giro")
			car.physics.is_on_ground = false
			car.physics.has_jumped = true
			car.sync_from_physics()
			_check(anim.current_animation == "Jump", file + " salto")
			if file == "woody_rex.glb":
				_check(anim.speed_scale == 1.0, "duração do salto do Rex")
			for clip in ["Idle", "Drive", "Jump"]:
				_check(anim.has_animation(clip), file + " " + clip)
				if not anim.has_animation(clip):
					continue
				var a := anim.get_animation(clip)
				_check((a.loop_mode == Animation.LOOP_LINEAR) == (clip != "Jump"), file + " repetição")
				anim.stop()
				anim.play(clip)
				anim.seek(0.0, true)
				var first := _pose(part, str(controls[file]) + "_Cabeca")
				var bob := car._skin.find_child("Bob_Cabeca", true, false) as Node3D if file == "bob_esponja.glb" else null
				var bob_start := bob.transform if bob else Transform3D.IDENTITY
				var nod := false
				var moved := false
				for t in [.13, .26, .4, .59, .8]:
					anim.seek(t * a.length, true)
					moved = moved or not first.is_equal_approx(_pose(part, str(controls[file]) + "_Cabeca"))
					if bob and not bob.transform.is_equal_approx(bob_start):
						nod = true
					if file == "crash_kart.glb":
						var wheel := car._skin.find_child("SteeringWheel", true, false) as Node3D
						_check(wheel != null and _pose(part, "Crash_Luvas").is_equal_approx(wheel.transform),
								"mãos do Crash no volante " + clip)
					elif file in ["mario_kart.glb", "flintstones.glb"]:
						var grip := car._skin.find_child("*_Luvas", true, false) as Node3D
						var steering := car._skin.find_child("SteeringWheel", true, false) as Node3D
						_check(grip != null and steering != null and grip.transform.is_equal_approx(steering.transform),
								"luvas no volante " + clip)
				_check(moved, file + " movimento " + clip)
				if file == "bob_esponja.glb":
					_check(nod, "Bob dirigindo " + clip)
		_check(cars[0]._anim != cars[1]._anim, file + " animações independentes")
		for car in cars:
			if file == "woody_rex.glb":
				car.set_skin("buzz_rc.glb")
				car.sync_from_physics()
				_check(car._rex_sound == null and car._engine.playing, "troca do Rex para o RC")
			car.free()
	print("animated_skins_test: ", checks - failures, "/", checks)
	quit(0 if failures == 0 else 1)


func _pose(part: Node3D, bone: String) -> Transform3D:
	if not part.get_parent() is Skeleton3D:
		return part.transform
	var rig := part.get_parent() as Skeleton3D
	if rig == null or rig.find_bone(bone) == -1:
		return Transform3D.IDENTITY
	return rig.get_bone_pose(rig.find_bone(bone))
