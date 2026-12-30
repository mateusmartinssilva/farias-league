extends SceneTree
## godot --headless --path . --script res://tools/tests/skin_fit_test.gd

const Exhaust := preload("res://scripts/exhaust.gd")
const CARS := [
	"john_wick.glb", "buzz_rc.glb", "woody_rex.glb",
	"BYD_dolphin_mini.glb", "bmw_m3_gtr.glb", "bob_esponja.glb", "c4.glb",
	"corsa_wind.glb", "crash_kart.glb", "flintstones.glb", "fox.glb", "golf_gti.glb",
	"maquina_misterio.glb", "mario_kart.glb", "mate.glb", "mazda_rx7.glb",
	"octane.glb", "relampago_McQueen.glb", "toyota_supra.glb",
	"cj_tronco.glb", "knuckles_kart.glb", "leon_banana.glb", "goku_nuvem.glb", "shrek_vespa.glb",
]
# Centro da primeira ponteira nas coordenadas originais de cada malha.
const SPORTS := {
	"bmw_m3_gtr.glb": Vector3(.8952, .1899, .1809),
	"toyota_supra.glb": Vector3(-.2344, .1340, .9862),
	"mazda_rx7.glb": Vector3(.2415, .1482, .9388),
	"golf_gti.glb": Vector3(-.2010, .0724, .9203),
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
	for file in CARS:
		var skin := SkinLoader.load_skin(file, Color.BLUE)
		_check(skin != null, file + " carregamento")
		if skin == null:
			continue
		root.add_child(skin)
		var bounds := SkinLoader._model_aabb(skin, Transform3D.IDENTITY)
		var center := bounds.get_center()
		_check(absf(center.x) < .002 and absf(center.z - RL.HITBOX_OFFSET.z) < .002, file + " centralizado")
		_check(absf(bounds.position.y + RL.CAR_SPAWN_REST_Z) < .002, file + " no chão")
		_check(absf(bounds.size.z / RL.HITBOX_SIZE.z - 1.0) <= .081, file + " comprimento")
		_check(bounds.size.x >= .62 and bounds.size.x <= .871, file + " largura")
		var height := bounds.size.y
		if file == "bob_esponja.glb":   # o mastro e a bandeira passam do teto
			var body := skin.find_child("Corpo", true, false) as MeshInstance3D
			height = (body.global_transform * body.mesh.get_aabb()).end.y + RL.CAR_SPAWN_REST_Z
		_check(height >= .519 and height <= .821, file + " altura")
		if file in ["knuckles_kart.glb", "cj_tronco.glb", "leon_banana.glb", "goku_nuvem.glb", "shrek_vespa.glb",
				"buzz_rc.glb", "woody_rex.glb"]:
			# Referência do kart com piloto. Não inclua bandeiras ou mastros de outros carros.
			_check(absf(bounds.size.z - 1.205) < .01, file + " comprimento de kart")
			_check(absf(bounds.size.x - .820) < .055, file + " largura de kart")
			_check(absf(height - .707) < .10, file + " altura com piloto")
		if file in SPORTS:
			_check_sports(file, skin, bounds)
		var other := SkinLoader.load_skin(file, Color.ORANGE)
		_check(SkinLoader._model_aabb(other, Transform3D.IDENTITY).is_equal_approx(bounds), file + " cache")
		other.free()
		skin.free()
	print("skin_fit_test: ", checks - failures, "/", checks)
	quit(0 if failures == 0 else 1)


func _check_sports(file: String, skin: Node3D, bounds: AABB) -> void:
	_check(absf(bounds.size.x - .67) < .002 and absf(bounds.size.y - .525) < .002, file + " proporções")
	var body := skin.find_child("BMW" if file == "bmw_m3_gtr.glb" else "Body", true, false) as Node3D
	var ports := Exhaust.ports(file, skin)
	_check(not ports.is_empty() and ports[0].position.distance_to(body.to_global(SPORTS[file])) < .002, file + " ponteira")
	var source := SkinLoader._load_model(SkinLoader.skin_path(file))
	for wheel in SkinLoader.find_wheels(skin):
		_check(wheel is MeshInstance3D, file + " roda")
		if wheel is MeshInstance3D:
			var original := source.find_child(wheel.name, true, false) as Node3D
			_check(is_equal_approx(wheel.position.z, original.position.z), file + " eixo " + wheel.name)
			var tire: AABB = wheel.global_transform * wheel.mesh.get_aabb()
			_check(absf(tire.position.y + RL.CAR_SPAWN_REST_Z) < .002, file + " apoio " + wheel.name)
			_check(absf(tire.size.y / tire.size.z - 1.0) < .02, file + " pneu redondo " + wheel.name)
	source.free()
