class_name CarPreview
extends SubViewportContainer
## Mostra uma skin girando num pequeno palco (garagem do menu e lobby).

var _viewport: SubViewport
var _turntable: Node3D
var _skin: Node3D
var _shown := ""
var _sun: DirectionalLight3D


func _init() -> void:
	stretch = true
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	add_child(_viewport)

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_CLEAR_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.6, 0.75)
	e.ambient_light_energy = 0.6
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	_viewport.add_child(env)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-40, -35, 0)
	key.light_energy = 1.4
	_viewport.add_child(key)
	_sun = key
	_apply_quality()
	Settings.quality_changed.connect(_apply_quality)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-20, 150, 0)
	rim.light_energy = 0.8
	rim.light_color = Color(0.6, 0.75, 1.0)
	_viewport.add_child(rim)

	var floor_mi := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 0.85
	disc.bottom_radius = 0.9
	disc.height = 0.05
	disc.radial_segments = 48
	floor_mi.mesh = disc
	floor_mi.position = Vector3(0, -RL.CAR_SPAWN_REST_Z - 0.025, 0)
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.12, 0.13, 0.17)
	fm.metallic = 0.6
	fm.roughness = 0.3
	floor_mi.material_override = fm
	_viewport.add_child(floor_mi)

	_turntable = Node3D.new()
	_viewport.add_child(_turntable)

	var cam := Camera3D.new()
	cam.fov = 32
	cam.position = Vector3(1.1, 0.6, 1.3)
	_viewport.add_child(cam)
	cam.look_at_from_position(cam.position, Vector3(0, 0.08, 0), Vector3.UP)


func _apply_quality() -> void:
	Quality.apply_viewport(_viewport)
	_viewport.scaling_3d_scale = 1.0   # o quadro é pequeno e só tem o carro: não compensa borrar
	Quality.apply_sun(_sun, 100.0)


func show_skin(file_name: String, color: Color) -> void:
	var key := file_name + str(color)
	if key == _shown:
		return
	_shown = key
	if _skin != null:
		_skin.queue_free()
	_skin = SkinLoader.load_skin(file_name, color)
	if _skin != null:
		_turntable.add_child(_skin)


func _process(delta: float) -> void:
	_turntable.rotate_y(delta * 0.6)
