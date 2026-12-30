extends MeshInstance3D
## Efeito local. A malha acompanha a câmera no shader e o gramado recebe uma
## máscara de pressão compartilhada pelo piso e pelas folhas. Não altera a simulação.

const SPAN := [8.0, 12.0, 16.0]
const ROWS := [68, 130, 202]
const PIXELS_PER_METER := 8
const RES := Vector2i(84, 108) * PIXELS_PER_METER
const RECOVERY := .78
const STEP := 1.0 / 24.0

static var _meshes: Dictionary = {}
var _grass := ShaderMaterial.new()
var _mask: Image
var _texture: ImageTexture
var _previous: Array[Vector2] = []
var _strokes: Array[PackedVector2Array] = []
var _elapsed := 0.0


func setup(floor_mat: ShaderMaterial, rings: bool, interactive: bool, marsh := false) -> void:
	name = "Gramado"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3(-42,-.1,-54), Vector3(84,.4,108))
	_grass.shader = preload("res://assets/shaders/grass_blades.gdshader")
	_grass.set_shader_parameter("ring_field", rings)
	if marsh:
		_grass.set_shader_parameter("marsh", true)
		_grass.set_shader_parameter("mud_map", Maps.Mud.texture())
	material_override = _grass
	if interactive:
		_mask = Image.create(RES.x, RES.y, false, Image.FORMAT_L8)
		_mask.fill(Color.BLACK)
		_texture = ImageTexture.create_from_image(_mask)
		_grass.set_shader_parameter("pressed", _texture)
		floor_mat.set_shader_parameter("pressed", _texture)
	apply_quality()


func apply_quality() -> void:
	var level := Quality.level
	if not _meshes.has(level):
		_meshes[level] = _patch(ROWS[level], SPAN[level])
	mesh = _meshes[level]
	_grass.set_shader_parameter("span", SPAN[level])


static func _patch(rows: int, span: float) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3692
	var points := PackedVector3Array()
	var uv := PackedVector2Array()
	points.resize(rows * rows * 3)
	uv.resize(points.size())
	var k := 0
	var spacing := span / rows
	for z in rows:
		for x in rows:
			# O shader abre o triângulo em direção à câmera. Y guarda a variação de altura.
			var p := Vector3((x+rng.randf())*spacing, rng.randf(), (z+rng.randf())*spacing)
			points[k] = p
			points[k+1] = p
			points[k+2] = p
			uv[k] = Vector2(-1,0)
			uv[k+1] = Vector2(1,0)
			uv[k+2] = Vector2(0,1)
			k += 3
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uv
	var patch := ArrayMesh.new()
	patch.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return patch


## Segue os carros que o jogador vê, inclusive em replay. Se um carro saltar,
## desaparecer ou reaparecer longe, não liga as marcas através do campo.
func roll(cars: Array, delta: float) -> void:
	_elapsed += delta
	if _elapsed < STEP:
		return
	_elapsed = fmod(_elapsed, STEP)
	if _previous.size() != cars.size()*2:
		_previous.resize(cars.size()*2)
		_previous.fill(Vector2.INF)
	var stroke := PackedVector2Array()
	for i in cars.size():
		var car: Node3D = cars[i]
		var t := car.global_transform
		if not car.visible or t.origin.y > .30 or t.origin.y < .0 or t.basis.y.y < .75:
			_previous[i*2] = Vector2.INF
			_previous[i*2+1] = Vector2.INF
			continue
		for j in 2:
			var p: Vector3 = t * RL.WHEEL_OFFSETS[j+2]
			var wheel := Vector2(p.x, p.z) * PIXELS_PER_METER + Vector2(RES) * .5
			var last := _previous[i*2+j]
			_previous[i*2+j] = wheel
			if not last.is_finite() or last.distance_squared_to(wheel) > 24.0*24.0:
				last = wheel
			var steps := maxi(1, ceili(last.distance_to(wheel)))
			for k in steps:
				stroke.append(last.lerp(wheel, (k+1.0)/steps))
	if stroke.is_empty() and _strokes.is_empty():
		return
	_strokes.append(stroke)
	if _strokes.size() > ceili(RECOVERY/STEP):
		_strokes.pop_front()
	_mask.fill(Color.BLACK)
	for i in _strokes.size():
		var pressure := 1.0 - (_strokes.size()-i-1)*STEP/RECOVERY
		var ink := Color(pressure,pressure,pressure)
		for point in _strokes[i]:
			var pos := Vector2i(point.round())
			if pos.x > 0 and pos.x < RES.x and pos.y > 0 and pos.y < RES.y:
				_mask.fill_rect(Rect2i(pos.x-1,pos.y-1,2,2), ink)
	_texture.update(_mask)
	while not _strokes.is_empty() and _strokes.front().is_empty():
		_strokes.pop_front()
