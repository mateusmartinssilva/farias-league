extends SceneTree
## Os modelos visuais respeitam a mesma esfera e o gramado reage sem mover o carro.
const Turf := preload("res://scripts/turf.gd")
var checks := 0
var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, reason: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		print("FALHA: ", reason)


func _run() -> void:
	_check(BallLooks.valid("inexistente") == "original", "bola desconhecida")
	for id in ["original", "robot", "trionda", "original"]:
		var model := BallLooks.create(id)
		root.add_child(model)
		var radius := 0.0
		var center := AABB()
		for node in model.find_children("*", "MeshInstance3D", true, false):
			var part := node as MeshInstance3D
			for v in part.mesh.get_faces():
				var p := part.global_transform * v
				radius = maxf(radius, p.length())
				center = center.expand(p)
		_check(absf(radius - BallLooks.RADIUS) < .08, id + " raio %.3f" % radius)
		_check(center.get_center().length() < .06, id + " centro")
		_check(model.find_children("*", "CollisionObject3D", true, false).is_empty(), id + " cosmética")
		model.free()

	var initial := Quality.level
	var field := Turf.new()
	var maps = load("res://scripts/maps.gd")
	var mat := ShaderMaterial.new()
	maps.apply_arena("farias", mat)
	field.setup(mat, false, true)
	root.add_child(field)
	var last_count := 0
	for level in [Quality.LOW, Quality.MEDIUM, Quality.HIGH]:
		Quality.level = level
		field.apply_quality()
		var count := (field.mesh as ArrayMesh).surface_get_array_len(0)
		_check(count > last_count, "densidade do gramado")
		last_count = count
		var mesh := field.mesh
		field.apply_quality()
		_check(mesh == field.mesh, "reuso das folhas")
	Quality.level = initial
	var car := Node3D.new()
	root.add_child(car)
	car.position = Vector3(0, RL.CAR_SPAWN_REST_Z, 0)
	var prev := car.transform
	var mark := Turf.RES / 2 + Vector2i(-2, 3)
	field.roll([car], Turf.STEP)
	_check(car.transform == prev, "sem efeito físico")
	_check(field._mask.get_pixelv(mark).r > .9, "contato no solo")
	car.position.z = -1.0
	field.roll([car], Turf.STEP)
	_check(field._mask.get_pixelv(mark + Vector2i(0, -4)).r > .9, "traço contínuo")
	car.position.z = -15.0
	field.roll([car], Turf.STEP)
	_check(field._mask.get_pixelv(mark + Vector2i(0, -44)).r == 0.0, "sem traço ao renascer")
	car.position.y = 4.0
	for i in 24:
		field.roll([car], Turf.STEP)
	_check(field._strokes.is_empty() and field._mask.get_pixelv(mark).r == 0.0, "salto e recuperação")
	car.free()
	field.free()
	print("cosmetics_test: ", checks - failed, "/", checks)
	quit(0 if failed == 0 else 1)
