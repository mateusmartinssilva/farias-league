extends MultiMeshInstance3D
## Um único lote de respingos para todas as câmeras. Usa a pose exibida
## (inclusive nos replays) e nunca escreve na simulação ou no sorteio dos itens.

const Mud := preload("res://scripts/marsh_mud.gd")
const LIMIT := 256
const GRAVITY := 15.0

var _rng := RandomNumberGenerator.new()
var _points := PackedVector3Array()
var _velocities := PackedVector3Array()
var _sizes := PackedFloat32Array()
var _count := 0
var _cooldown := 0.0
@onready var _game = get_parent()


func _ready() -> void:
	name = "Respingos"
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Settings.quality_changed.connect(_apply_quality)
	_apply_quality()


func _apply_quality() -> void:
	visible = Quality.level >= Quality.MEDIUM
	set_process(visible)
	_count = 0
	_cooldown = 0.
	if multimesh:
		multimesh.visible_instance_count = 0
		return
	if not visible:
		return
	_points.resize(LIMIT)
	_velocities.resize(LIMIT)
	_sizes.resize(LIMIT)
	var clay := StandardMaterial3D.new()
	clay.vertex_color_use_as_albedo = true
	clay.roughness = .67
	var clod := SphereMesh.new()
	clod.radius = 1.
	clod.height = 2.
	clod.radial_segments = 5
	clod.rings = 2
	clod.material = clay
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = clod
	batch.instance_count = LIMIT
	batch.visible_instance_count = 0
	for i in LIMIT:
		batch.set_instance_color(i, Color("653422").lerp(Color("b97848"), _rng.randf()).srgb_to_linear())
	multimesh = batch


func _process(delta: float) -> void:
	if _game.paused and Net.mode == Net.Mode.OFFLINE:
		return
	var dt := minf(delta, .065)
	_cooldown -= dt
	if _cooldown <= 0.:
		_cooldown = maxf(_cooldown + (1./26. if Quality.level == Quality.HIGH else 1./18.), 0.)
		_emit_spray()
	if _count == 0:
		return
	# Remove de trás para frente. A última gota já animada ocupa a vaga da que caiu.
	for i in range(_count - 1, -1, -1):
		_velocities[i].y -= GRAVITY * dt
		_points[i] += _velocities[i] * dt
		if _points[i].y < .01:
			_count -= 1
			_points[i] = _points[_count]
			_velocities[i] = _velocities[_count]
			_sizes[i] = _sizes[_count]
	for i in _count:
		var size := _sizes[i] * clampf(_points[i].y * 12., .35, 1.)
		var shape := Basis.from_scale(Vector3(size, size * (1. + .17 * absf(_velocities[i].y)), size))
		multimesh.set_instance_transform(i, Transform3D(shape, _points[i]))
	multimesh.visible_instance_count = _count


func _emit_spray() -> void:
	for car in _game.car_nodes:
		if not car.visible or not car.physics.is_on_ground:
			continue
		var pose: Transform3D = car.global_transform
		if pose.origin.y > .3 or pose.basis.y.y < .8:
			continue
		var velocity: Vector3 = car.physics.vel
		velocity.y = 0.
		var speed := velocity.length()
		if speed < 1.65:
			continue
		var first := 2 if velocity.dot(pose.basis.z) < 0. else 0
		for side in 2:
			var point: Vector3 = pose * RL.WHEEL_OFFSETS[first + side]
			point.y = .04
			var strength := Mud.amount(point) * minf(speed / 14., 1.)
			if strength < .08:
				continue
			var out := pose.basis.x * (1. if side else -1.)
			var drops := 2 if Quality.level == Quality.HIGH and strength > .45 else 1
			for n in drops:
				if _count >= LIMIT:
					return
				_points[_count] = point + out * _rng.randf_range(.01, .11)
				_velocities[_count] = out * _rng.randf_range(.35, 2.1) + velocity * _rng.randf_range(-.16, .09)
				_velocities[_count].y = _rng.randf_range(1.6, 4.1) * sqrt(strength)
				_sizes[_count] = _rng.randf_range(.021, .057) * (.6 + .4 * strength)
				_count += 1
