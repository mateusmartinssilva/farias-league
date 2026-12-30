class_name SmokeTrail
extends MultiMeshInstance3D
## Fumaça do boost. Os tufos nascem espalhados pelo caminho que o carro fez desde o quadro
## anterior, então o rastro sai contínuo e colado no escape em qualquer velocidade e FPS.

const MAX_PUFFS := 160

var source: Node3D          # ponto de onde sai a fumaça (preso no carro)
var active := false
var rate := 130.0           # tufos por segundo
var life := 0.55            # s
var size_start := 0.16     # m
var size_end := 0.34
var alpha := 0.2
var speed := 2.0            # m/s para trás do carro
var _puffs: Array = []      # [posição, velocidade, idade, ângulo, giro, tamanho]
var _was_active := false
var _last := Vector3.ZERO
var _acc := 0.0
static var _texture: Texture2D


func _ready() -> void:
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var m := StandardMaterial3D.new()
	m.albedo_texture = smoke_texture()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES   # vira para a câmera; o ângulo vem no custom data
	m.billboard_keep_scale = true
	m.vertex_color_use_as_albedo = true
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	q.material = m
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.mesh = q
	multimesh.instance_count = MAX_PUFFS
	multimesh.visible_instance_count = 0
	# a fumaça fica no mundo: sem isto ela some quando a origem sai da tela
	custom_aabb = AABB(Vector3(-100, -20, -100), Vector3(200, 60, 200))


## Bolinha suave com manchas de ruído, para o tufo não parecer uma bola lisa.
static func smoke_texture() -> Texture2D:
	if _texture == null:
		var noise := FastNoiseLite.new()
		noise.seed = 7
		noise.frequency = 0.02
		noise.fractal_octaves = 3
		var size := 96
		var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
		for y in size:
			for x in size:
				var d := Vector2(x - size * 0.5 + 0.5, y - size * 0.5 + 0.5).length() / (size * 0.5)
				var n := noise.get_noise_2d(x, y) * 0.5 + 0.5
				var a := smoothstep(1.0, 0.0, d + (n - 0.5) * 0.5) * smoothstep(1.0, 0.7, d)
				var shade := lerpf(0.75, 1.0, n)
				img.set_pixel(x, y, Color(shade, shade, shade, a))
		img.generate_mipmaps()
		_texture = ImageTexture.create_from_image(img)
	return _texture


func _process(delta: float) -> void:
	if not active and _puffs.is_empty() and not _was_active:
		return
	global_transform = Transform3D.IDENTITY
	for p in _puffs:
		p[2] += delta
		p[1] = (p[1] as Vector3).lerp(Vector3.UP * 0.5, minf(delta * 4.0, 1.0))   # freia e sobe devagar
		p[0] += p[1] * delta
		p[3] += p[4] * delta
	while not _puffs.is_empty() and _puffs[0][2] > life:
		_puffs.pop_front()
	var on := active and source != null and source.is_visible_in_tree()
	if on:
		_emit(delta)
	_was_active = on
	_draw()


func _emit(delta: float) -> void:
	var head := source.get_global_transform_interpolated()
	if not _was_active or _last.distance_to(head.origin) > 6.0:   # começou agora ou teletransporte
		_last = head.origin
		_acc = 0.0
	_acc += delta * rate
	var count := int(_acc)
	_acc -= count
	for i in count:
		var t := (i + 1.0) / count
		var dir := (head.basis.z.normalized() + Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.18)
		_puffs.append([_last.lerp(head.origin, t), dir * speed * randf_range(0.7, 1.1), delta * (1.0 - t),
			randf() * TAU, randf_range(-1.2, 1.2), randf_range(0.8, 1.2)])
	_last = head.origin
	while _puffs.size() > MAX_PUFFS:
		_puffs.pop_front()


func _draw() -> void:
	multimesh.visible_instance_count = _puffs.size()
	for i in _puffs.size():
		var p: Array = _puffs[i]
		var a := clampf(p[2] / life, 0.0, 1.0)
		var s: float = lerpf(size_start, size_end, pow(a, 0.6)) * p[5]
		multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * s), p[0]))
		multimesh.set_instance_custom_data(i, Color(p[3], 0.0, 0.0, 0.0))
		var grey := lerpf(0.97, 0.62, a)
		multimesh.set_instance_color(i, Color(grey, grey, grey * 1.03, alpha * pow(1.0 - a, 1.3)))
