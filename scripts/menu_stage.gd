class_name MenuStage
extends SubViewportContainer
## Fundo 3D dos menus: a arena de verdade, com os carros no círculo central e a câmera
## girando devagar. Na garagem a câmera chega perto do carro do jogador.

const ARENA_SCENE := preload("res://assets/models/arena.glb")
const ARENA_SHADER := preload("res://assets/shaders/arena.gdshader")

var _viewport: SubViewport
var _cam: Camera3D
var _ball: Node3D
var _cars_root: Node3D
var _cars: Array[Node3D] = []
var _focus := false
var _angle := 0.6
var _cam_pos := Vector3.ZERO
var _cam_target := Vector3.ZERO
var _ring_mat: StandardMaterial3D
var _ring: MeshInstance3D
var _env: Environment
var _standard_env: Environment
var _world: WorldEnvironment
var _sun: DirectionalLight3D
var _display_light: OmniLight3D
var _field: Node3D
var _port: MeshInstance3D
const Turf := preload("res://scripts/turf.gd")
var _turf: Turf
var _arena_mat: ShaderMaterial
var _glass_mat: ShaderMaterial
var _stadium: Stadium
var _map := ""


func _init() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.audio_listener_enable_3d = false
	add_child(_viewport)
	_build_world()
	_apply_quality()
	Settings.quality_changed.connect(_apply_quality)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _apply_quality() -> void:
	Quality.apply_viewport(_viewport)
	Quality.apply_environment(_env)
	Quality.apply_sun(_sun, 60.0)
	Quality.apply_arena(_arena_mat, _glass_mat)
	if _turf:
		_turf.apply_quality()


func _build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.01, 0.015, 0.03)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.55, 0.7)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_intensity = 0.8
	env.fog_enabled = true
	env.fog_light_color = Color(0.05, 0.08, 0.16)
	env.fog_density = 0.006
	var we := WorldEnvironment.new()
	we.environment = env
	_viewport.add_child(we)
	_env = env
	_standard_env = env
	_world = we

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 25, 0)
	sun.light_energy = 1.1
	_viewport.add_child(sun)
	_sun = sun
	_display_light = OmniLight3D.new()
	_display_light.position = Vector3(.25, 2.3, 2.15)
	_display_light.light_energy = 4.5
	_display_light.omni_range = 5.5
	_display_light.visible = false
	_viewport.add_child(_display_light)
	# Luzes coloridas dos dois lados (azul e laranja)
	for side in [1.0, -1.0]:
		var l := OmniLight3D.new()
		l.light_color = Car.TEAM_COLORS[0] if side > 0 else Car.TEAM_COLORS[1]
		l.light_energy = 3.0
		l.omni_range = 18.0
		l.position = Vector3(side * 7.0, 3.5, side * 4.0)
		_viewport.add_child(l)

	var arena := ARENA_SCENE.instantiate() as Node3D
	_field = arena
	_viewport.add_child(arena)
	var mat := ShaderMaterial.new()
	mat.shader = ARENA_SHADER
	mat.set_shader_parameter("half_x", RL.ARENA_HALF_X)
	mat.set_shader_parameter("half_z", RL.ARENA_HALF_Z)
	mat.set_shader_parameter("height", RL.ARENA_HEIGHT)
	var glass := ShaderMaterial.new()
	glass.shader = preload("res://assets/shaders/arena_glass.gdshader")
	glass.set_shader_parameter("half_z", RL.ARENA_HALF_Z)
	glass.set_shader_parameter("height", RL.ARENA_HEIGHT)
	_arena_mat = mat
	_glass_mat = glass
	set_map(Maps.FARIAS)
	for mi in arena.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).material_override = mat
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_ball = Node3D.new()
	_viewport.add_child(_ball)
	set_ball(Net.local_ball)
	_place_ball()

	# Base giratória com anel brilhante embaixo do carro
	var disc := MeshInstance3D.new()
	var dm := CylinderMesh.new()
	dm.top_radius = 1.15
	dm.bottom_radius = 1.2
	dm.height = 0.08
	dm.radial_segments = 64
	disc.mesh = dm
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(0.05, 0.06, 0.09)
	dmat.metallic = 0.0
	dmat.roughness = 0.85
	disc.material_override = dmat
	disc.position = Vector3(0, 0.04, 0)
	_viewport.add_child(disc)
	_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.16
	tm.outer_radius = 1.2
	tm.rings = 64
	_ring.mesh = tm
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.albedo_color = Car.TEAM_COLORS[0] * 1.2
	_ring.material_override = _ring_mat
	_ring.position = Vector3(0, 0.08, 0)
	_viewport.add_child(_ring)
	_cars_root = Node3D.new()
	_viewport.add_child(_cars_root)
	_cam = Camera3D.new()
	_cam.fov = 55
	_cam.far = 300
	_viewport.add_child(_cam)


func set_ball(id: String) -> void:
	for old in _ball.get_children():
		_ball.remove_child(old)
		old.queue_free()
	_ball.add_child(BallLooks.create(id))
	_ball.rotation = Vector3(.15, 1.5 if id == "trionda" else .65, 0)


func _place_ball() -> void:
	if _focus:
		_ball.scale = Vector3.ONE * .54
		_ball.position = Vector3(-1.48, BallLooks.RADIUS * .54, .67)
	else:
		_ball.scale = Vector3.ONE
		_ball.position = Vector3(-3.2, BallLooks.RADIUS, -2.2)


func show_ball(enabled: bool) -> void:
	_ball.visible = enabled


## Troca o estádio do fundo (o lobby mostra o mapa escolhido pelo host).
func set_map(id: String) -> void:
	if id == _map:
		return
	_map = id
	if _stadium != null:
		_stadium.queue_free()
	_stadium = Maps.create_stadium(id)
	_viewport.add_child(_stadium)
	_field.visible = id != Maps.PORT
	if id == Maps.PORT and not _port:
		_port = PortSurface.create()
		_port.material_override = _arena_mat
		_viewport.add_child(_port)
	if _port:
		_port.visible = id == Maps.PORT
	Maps.apply_arena(id, _arena_mat)
	_glass_mat.set_shader_parameter("half_z", PortLayout.HZ if id == Maps.PORT else RL.ARENA_HALF_Z)
	_glass_mat.set_shader_parameter("glass_bottom", 1.05 if id == Maps.MARSH else (1.45 if Maps.is_industrial(id) else 4.6))
	_env = _standard_env.duplicate() as Environment
	Maps.apply_sky(id, _env)
	if _turf:
		_turf.queue_free()
		_turf = null
	if Maps.is_industrial(id):
		_sun.rotation_degrees = Vector3(-50, 25, 0)
		_sun.light_color = Color.WHITE
		_sun.light_energy = 1.1
	else:
		Maps.light_pitch(id, _sun)
		_turf = Turf.new()
		_turf.setup(_arena_mat, id == Maps.CHAMPIONS, false, id == Maps.MARSH)
		_viewport.add_child(_turf)
	_world.environment = _env
	Quality.apply_environment(_env)


## Mostra carros no centro. entries: [{"skin": String, "team": int}, ...]; o primeiro é o do jogador.
func set_cars(entries: Array) -> void:
	for c in _cars:
		c.queue_free()
	_cars.clear()
	var n := entries.size()
	for i in n:
		var e: Dictionary = entries[i]
		var skin := SkinLoader.load_skin(e.get("skin", SkinLoader.DEFAULT_SKIN), Car.TEAM_COLORS[e.get("team", 0)])
		if skin == null:
			continue
		var holder := Node3D.new()
		holder.add_child(skin)
		var x := (i - (n - 1) * 0.5) * 2.4
		holder.position = Vector3(x, RL.CAR_SPAWN_REST_Z + 0.08, 0)
		if i == 0 and _ring_mat:
			_ring_mat.albedo_color = (Car.TEAM_COLORS[e.get("team", 0)] as Color) * 1.2
		holder.rotation.y = deg_to_rad(-25.0 if n == 1 else -10.0 + i * 5.0)
		if n == 1 and _focus:
			holder.rotation.y = PI + .06
		_cars_root.add_child(holder)
		_cars.append(holder)


## true = câmera perto do primeiro carro (garagem).
func set_focus(on: bool) -> void:
	if on and not _focus and _cars.size() == 1:
		_cars[0].rotation.y = PI + .06
	_focus = on
	_display_light.visible = on
	_place_ball()


func _process(delta: float) -> void:
	var target: Vector3
	var pos: Vector3
	if _focus and _cars.size() > 0:
		_cars[0].rotate_y(delta * 0.38)
		_ball.rotate_y(delta * .52)
		target = _cars[0].position + Vector3(0, 0.25, 0)
		pos = target + Vector3(2.1, 0.9, 2.5)
	else:
		# Carro girando devagar na base; a câmera dá a volta devagar e deixa o carro
		# à direita do menu lateral.
		if _cars.size() > 0:
			_cars[0].rotate_y(delta * 0.25)
		_angle += delta * 0.05
		target = Vector3(-0.3, 0.4, -0.3)
		pos = Vector3(sin(_angle) * 3.6, 1.15 + sin(_angle * 0.7) * 0.15, cos(_angle) * 3.6)
	if _cam_pos == Vector3.ZERO:
		_cam_pos = pos
		_cam_target = target
	var right := (target - pos).cross(Vector3.UP).normalized()
	if _focus:
		# O painel da garagem fica à direita: desloca o carro para a esquerda da tela
		target += right * .41
	else:
		# O menu fica à esquerda: carro um pouco à direita do centro
		target -= right * 0.75
	var k := 1.0 - exp(-2.5 * delta)
	_cam_pos = _cam_pos.lerp(pos, k)
	_cam_target = _cam_target.lerp(target, k)
	_cam.look_at_from_position(_cam_pos, _cam_target, Vector3.UP)
