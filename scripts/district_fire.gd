class_name DistrictFire
extends Node3D
## Incêndios do Distrito 13. As fachadas fornecem a base de cada foco.
## Três lotes de geometria, animados só pela GPU e sem luzes por janela.

const FLOW := preload("res://assets/shaders/district_fire.gdshader")
const SPARKS := 24
enum Layer { SMOKE, FLAME, EMBER }

var _batches: Array[MultiMeshInstance3D] = []
var _count := 0


static var _texture: Texture2D


static func _flow_texture() -> Texture2D:
	if _texture != null:
		return _texture
	var noise := FastNoiseLite.new()
	noise.seed = 1313
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	noise.frequency = .075
	var image := noise.get_seamless_image(128, 128, false, false, .25)
	image.generate_mipmaps()
	_texture = ImageTexture.create_from_image(image)
	return _texture


func build(fires: Array[Vector3]) -> void:
	for old in _batches:
		old.queue_free()
	_batches.clear()
	_count = fires.size()
	if _count == 0:
		return
	var texture := _flow_texture()
	var bounds := AABB(fires[0], Vector3.ZERO)
	for p in fires:
		bounds = bounds.expand(p)
	bounds = bounds.grow(25.0).expand(bounds.end + Vector3.UP * 38.0)
	var smoke := _batch(Layer.SMOKE, _count, texture, bounds)
	var flames := _batch(Layer.FLAME, 3 * _count, texture, bounds)
	var sparks := _batch(Layer.EMBER, SPARKS * _count, texture, bounds)
	var rng := RandomNumberGenerator.new()
	rng.seed = 91813
	for i in _count:
		var p := fires[i]
		var front := Vector3(0, 0, -signf(p.z)) if absf(p.z) > 60.0 else Vector3(-signf(p.x), 0, 0)
		var side := Vector3.UP.cross(front)
		var basis := Basis(side, Vector3.UP, front)
		var wind := side.dot(Vector3(1, 0, .7))
		var width := rng.randf_range(6.4, 9.4)
		var height := rng.randf_range(7.9, 12.0)
		var phase := rng.randf_range(.0, 100.0)
		# Leve defasagem entre o fluxo das chamas e a coluna que nasce acima.
		smoke.set_instance_transform(i, Transform3D(basis, p))
		smoke.set_instance_custom_data(i, Color(width, height, phase, wind))
		flames.set_instance_transform(i, Transform3D(basis, p + front * .25))
		flames.set_instance_custom_data(i, Color(width, height, phase, wind))
		# Os focos secundários vêm depois dos principais. Alterar a qualidade
		# reduz ou expande o lote sem remover incêndios nem reconstruir o mapa.
		for j in 2:
			var k := i + (j + 1) * _count
			var offset := side * width * (.22 if j == 0 else -.22) + front * .73
			flames.set_instance_transform(k, Transform3D(basis, p + offset))
			flames.set_instance_custom_data(k, Color(width * .47, height * rng.randf_range(.47, .8), phase + 19 * (j + 1), wind))
		for j in SPARKS:
			var k := i + j * _count
			sparks.set_instance_transform(k, Transform3D(basis, p + front * .9))
			sparks.set_instance_custom_data(k, Color(width, height, rng.randf_range(0, 100), wind))
	apply_quality()


func apply_quality() -> void:
	if _batches.is_empty():
		return
	for batch in _batches:
		(batch.material_override as ShaderMaterial).set_shader_parameter("fine_detail", Quality.level != Quality.LOW)
	_batches[Layer.FLAME].multimesh.visible_instance_count = _count * (Quality.level + 1)
	_batches[Layer.EMBER].multimesh.visible_instance_count = _count * [4, 12, SPARKS][Quality.level]


func _batch(layer: Layer, amount: int, texture: Texture2D, bounds: AABB) -> MultiMesh:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.subdivide_depth = 9 if layer == Layer.SMOKE else (4 if layer == Layer.FLAME else 0)
	var material := ShaderMaterial.new()
	material.shader = FLOW
	material.render_priority = -5 + layer
	material.set_shader_parameter("layer_id", layer)
	material.set_shader_parameter("flow", texture)
	var mm := MultiMesh.new()
	mm.mesh = quad
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.instance_count = amount
	mm.custom_aabb = bounds
	var batch := MultiMeshInstance3D.new()
	batch.multimesh = mm
	batch.material_override = material
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	batch.name = ["Fumaca", "Chamas", "Brasas"][layer]
	_batches.append(batch)
	add_child(batch)
	return mm
