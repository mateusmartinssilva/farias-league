class_name ChampionsStadium
extends Stadium
## Mapa Champions Field: o estádio vem pronto de assets/maps/champions.glb, já na escala do campo
## (gerado por tools/maps/make_champions.py). Aqui entram os materiais, a torcida nos assentos e o
## placar nos telões atrás dos gols.
##
## Modelo original: "Champions Field - Rocket League Stadium", de Prabhu Ram, CC-BY 4.0.

const SCENE := "res://assets/maps/champions.glb"
const PICTURES := "res://assets/maps/champions_pictures.png"
const CROWD := "res://assets/maps/champions_crowd.json"


func _build() -> void:
	# load() e não preload(): quem joga em outro mapa não gasta memória com este
	var model := (load(SCENE) as PackedScene).instantiate() as Node3D
	add_child(model)
	var solid := StandardMaterial3D.new()
	solid.vertex_color_use_as_albedo = true
	solid.roughness = 0.85
	solid.cull_mode = BaseMaterial3D.CULL_DISABLED
	var glow := _unshaded()
	glow.vertex_color_use_as_albedo = true
	glow.albedo_color = Color(1.6, 1.6, 1.6)
	var pictures := _unshaded()
	pictures.albedo_texture = load(PICTURES)
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var kind := str(mi.name).get_slice("_", 0)
		match kind:
			"glow":
				mi.material_override = glow
			"pictures":
				mi.material_override = pictures
			"scoreboard":
				_attach_board(mi, _unshaded())
			_:
				mi.material_override = solid
	set_board(0, 0, "5:00")
	_seat_crowd()


func _unshaded() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _seat_crowd() -> void:
	var cm: Array = (load(CROWD) as JSON).data   # x, y, z de cada lugar, em centímetros
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var xforms: Array[Transform3D] = []
	for i in range(0, cm.size(), 3):
		var pos := Vector3(cm[i], cm[i + 1], cm[i + 2]) * 0.01
		var face := Vector3(-pos.x, 0, -pos.z)
		xforms.append(Transform3D(Basis.looking_at(face, Vector3.UP).scaled(Vector3.ONE * rng.randf_range(0.95, 1.15)), pos))
	_spawn_crowd(xforms, _person_mesh(), rng, _person_mesh(true))
