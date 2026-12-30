class_name Effects
## Só as geometrias e curvas comuns são compartilhadas. Emissores e animações
## são independentes, inclusive quando a mesma explosão aparece no replay.

static var _goals := {}
static var _quads := {}
static var _debris: BoxMesh
static var _shockwave: TorusMesh
static var _scale_curve: Curve
static var _fire: Gradient
static var _smoke: Gradient
static var _sparks: Gradient


static func prepare() -> void:
	if _debris != null:
		return
	for color in Car.TEAM_COLORS:
		_goals[color] = _goal_resources(color)
	_debris = BoxMesh.new()
	_debris.size = Vector3(0.14, 0.05, 0.2)
	var dm := StandardMaterial3D.new()
	dm.albedo_color = Color(0.12, 0.12, 0.13)
	dm.roughness = 0.6
	_debris.material = dm
	_shockwave = TorusMesh.new()
	_shockwave.inner_radius = 0.85
	_shockwave.outer_radius = 1.0
	_shockwave.rings = 32
	_scale_curve = Curve.new()
	_scale_curve.add_point(Vector2(0, 0.4))
	_scale_curve.add_point(Vector2(0.3, 1.0))
	_scale_curve.add_point(Vector2(1, 1.2))
	_fire = Gradient.new()
	_fire.offsets = PackedFloat32Array([0.0, 0.15, 0.45, 1.0])
	_fire.colors = PackedColorArray([Color(1, 0.85, 0.5, 0.85), Color(1, 0.6, 0.15, 0.8), Color(0.85, 0.25, 0.04, 0.5), Color(0.3, 0.05, 0.0, 0)])
	_smoke = Gradient.new()
	_smoke.offsets = PackedFloat32Array([0.0, 0.2, 1.0])
	_smoke.colors = PackedColorArray([Color(0.15, 0.12, 0.1, 0.0), Color(0.12, 0.1, 0.09, 0.75), Color(0.2, 0.2, 0.2, 0.0)])
	_sparks = Gradient.new()
	_sparks.set_color(0, Color(1, 0.85, 0.4, 1))
	_sparks.set_color(1, Color(1, 0.3, 0.05, 0))
	for additive in [false, true]:
		_quads[additive] = _make_quad(additive)


static func _goal_resources(color: Color) -> Array:
	var mesh := SphereMesh.new()
	mesh.radius = 0.25
	mesh.height = 0.5
	mesh.radial_segments = 8
	mesh.rings = 4
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 4.0
	m.vertex_color_use_as_albedo = true
	mesh.material = m
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(color.r, color.g, color.b, 0))
	return [mesh, grad]


static func explosion(parent: Node, pos: Vector3, color: Color, size: float = 1.0) -> void:
	prepare()
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = Quality.particles(int(160 * size))
	p.lifetime = 1.4
	p.explosiveness = 0.95
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 6.0 * size
	p.initial_velocity_max = 22.0 * size
	p.gravity = Vector3(0, -6, 0)
	p.damping_min = 2.0
	p.damping_max = 4.0
	p.scale_amount_min = 0.2 * size
	p.scale_amount_max = 0.6 * size
	var resources: Array = _goals[color] if _goals.has(color) else _goal_resources(color)
	p.mesh = resources[0]
	p.color_ramp = resources[1]
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	# Clarão
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = 8.0 * size
	light.omni_range = 18.0 * size
	parent.add_child(light)
	light.global_position = pos
	var tw := light.create_tween()
	tw.tween_property(light, "light_energy", 0.0, 1.0)
	tw.tween_callback(light.queue_free)
	p.get_tree().create_timer(p.lifetime + 0.5).timeout.connect(p.queue_free)


## Explosão de carro destruído (demolição): bola de fogo, fumaça escura subindo,
## pedaços voando, fagulhas, onda de choque no chão na cor do time e clarão.
static func car_explosion(parent: Node, pos: Vector3, team_color: Color) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	prepare()
	# Bola de fogo
	var fire := _burst(parent, pos, 30, 0.7, 0.95, 1.5, 6.0, Vector3(0, 2.0, 0), 0.8, 1.8, true)
	fire.color_ramp = _fire
	# Fumaça escura que sobe devagar
	var smoke := _burst(parent, pos + Vector3(0, 0.4, 0), 28, 2.2, 0.7, 0.8, 3.0, Vector3(0, 2.5, 0), 1.2, 3.2, false)
	smoke.color_ramp = _smoke
	# Fagulhas
	var sparks := _burst(parent, pos, 70, 0.9, 1.0, 8.0, 20.0, Vector3(0, -9.0, 0), 0.06, 0.12, true)
	sparks.color_ramp = _sparks
	# Pedaços do carro (caixinhas escuras girando com gravidade)
	var debris := CPUParticles3D.new()
	debris.mesh = _debris
	debris.one_shot = true
	debris.amount = 16
	debris.lifetime = 1.6
	debris.explosiveness = 1.0
	debris.direction = Vector3.UP
	debris.spread = 70.0
	debris.initial_velocity_min = 5.0
	debris.initial_velocity_max = 11.0
	debris.gravity = Vector3(0, -9.8, 0)
	debris.angular_velocity_min = -720.0
	debris.angular_velocity_max = 720.0
	debris.scale_amount_min = 0.6
	debris.scale_amount_max = 1.4
	debris.particle_flag_rotate_y = true
	_start(parent, debris, pos)
	# Onda de choque no chão (anel na cor do time)
	var ring := MeshInstance3D.new()
	ring.mesh = _shockwave
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	rm.albedo_color = team_color.lightened(0.3)
	ring.material_override = rm
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(ring)
	ring.global_position = pos
	ring.scale = Vector3(0.3, 0.15, 0.3)
	var tw := ring.create_tween().set_parallel(true)
	tw.tween_property(ring, "scale", Vector3(6.0, 0.6, 6.0), 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(rm, "albedo_color:a", 0.0, 0.55)
	tw.chain().tween_callback(ring.queue_free)
	# Clarão
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.6, 0.25)
	light.light_energy = 10.0
	light.omni_range = 14.0
	parent.add_child(light)
	light.global_position = pos + Vector3(0, 1.0, 0)
	var lt := light.create_tween()
	lt.tween_property(light, "light_energy", 0.0, 0.7)
	lt.tween_callback(light.queue_free)


static func _make_quad(additive: bool) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	var m := StandardMaterial3D.new()
	m.albedo_texture = Car.soft_texture()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	q.material = m
	return q


static func _burst(parent: Node, pos: Vector3, amount: int, life: float, explosive: float,
		v_min: float, v_max: float, gravity: Vector3, size_min: float, size_max: float, additive: bool) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.mesh = _quads[additive]
	p.one_shot = true
	p.amount = Quality.particles(amount)
	p.lifetime = life
	p.explosiveness = explosive
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.4
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = v_min
	p.initial_velocity_max = v_max
	p.damping_min = 2.0
	p.damping_max = 5.0
	p.gravity = gravity
	p.scale_amount_min = size_min
	p.scale_amount_max = size_max
	p.scale_amount_curve = _scale_curve
	_start(parent, p, pos)
	return p


static func _start(parent: Node, p: CPUParticles3D, pos: Vector3) -> void:
	p.emitting = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	p.get_tree().create_timer(p.lifetime + 0.6).timeout.connect(p.queue_free)
