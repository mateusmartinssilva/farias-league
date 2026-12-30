extends SceneTree
## godot --headless --path . --script res://tools/tests/car_quality_test.gd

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
	var settings := root.get_node("Settings")
	var car_script = load("res://scripts/car.gd")
	var local = car_script.new()
	local.is_local = true
	local.skin_file = "octane.glb"
	local.boost_style = car_script.Boost.SMOKE
	root.add_child(local)
	var remote = car_script.new()
	remote.skin_file = local.skin_file
	root.add_child(remote)
	var paint := _paint(local._skin)
	_check(paint != null and paint == _paint(remote._skin), "pintura compartilhada no mesmo time")
	var original: Node3D = remote._skin
	var wheels: Array = remote._wheels.duplicate()
	var bounds := SkinLoader._model_aabb(original, Transform3D.IDENTITY)
	remote.set_team(1)
	_check(_paint(remote._skin) != paint and _paint(local._skin) == paint, "pinturas separadas por time")
	_check(_paint(remote._skin).albedo_color.is_equal_approx(car_script.TEAM_COLORS[1]), "cor do time")
	remote.physics.is_boosting = true
	for level in [Quality.HIGH, Quality.LOW, Quality.MEDIUM, Quality.HIGH]:
		settings.set_quality(level)
		remote.sync_from_physics()
		_check(remote._skin == original and remote._wheels == wheels, "preserva carro e rodas")
		_check(SkinLoader._model_aabb(original, Transform3D.IDENTITY).is_equal_approx(bounds), "preserva encaixe")
		_check(local._smoke.size() == 2 and local._smoke[0].rate == Quality.particles(130), "fumaça")
		_check(remote._embers.size() == 2 and remote._embers[0].amount == Quality.particles(18), "fogo")
		_check(remote._trail_particles.amount == Quality.particles(80), "supersônico")
		_check(remote._boost_light.visible == (level != Quality.LOW), "luz do boost")
		for mi in local._skin.find_children("*", "MeshInstance3D", true, false):
			_check(is_equal_approx(mi.lod_bias, 1.0), "detalhe do jogador")
		for mi in remote._skin.find_children("*", "MeshInstance3D", true, false):
			_check(mi.lod_bias > 0.0 and (mi.lod_bias < 1.0) == (level != Quality.HIGH), "detalhe remoto")
	remote.physics.is_boosting = false
	remote.sync_from_physics()
	_check(not remote._boost_light.visible, "luz desligada sem boost")
	remote.set_skin("mate.glb")
	var anim: AnimationPlayer = remote._anim
	remote.set_team(0)
	_check(anim != null and remote._anim == anim and anim.has_animation("Drive"), "preserva animação")
	local.free()
	remote.free()
	print("car_quality_test: ", checks - failures, "/", checks)
	quit(0 if failures == 0 else 1)


func _paint(skin: Node3D) -> StandardMaterial3D:
	for mi in skin.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var material: Material = mi.get_surface_override_material(i)
			if material != null:
				return material as StandardMaterial3D
	return null
