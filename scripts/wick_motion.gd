extends Node3D
## Visual do John Wick, inclusive no lobby e na garagem. A física continua no CarPhysics.
## A malha e a textura vêm do cache de skins. Cada piloto recebe sua própria fase de passada.

const MOTION := preload("res://assets/shaders/wick_motion.gdshader")
const CONTACTS := [.002, .374, .521, .855]

var _body: MeshInstance3D
var _spine: Node3D
var _material: ShaderMaterial
var _time := 0.0
var _phase := 0.0
var _run := 0.0
var _boost := 0.0
var _air := 0.0
var _steps: AudioStreamPlayer3D

# Relógios visuais locais. Replays e carros remotos também fornecem contato e velocidade.
var _flight := 0.0
var _kick_age := 1.0
var _kick := 0.0
var _climb := 0.0
var _impact := 0.0
var _land_age := 1.0
var _last_velocity := Vector3.ZERO
var _second_jump := false


func setup() -> void:
	_body = find_child("WickBody", true, false) as MeshInstance3D
	_spine = find_child("WickSpine", true, false) as Node3D
	if not _body or not _spine or not _body.mesh or not _body.mesh.get_surface_count():
		return
	var source := _body.mesh.surface_get_material(0) as StandardMaterial3D
	if not source or not source.albedo_texture:
		return
	_material = ShaderMaterial.new()
	_material.shader = MOTION
	_material.set_shader_parameter("tex", source.albedo_texture)
	_body.material_override = _material
	_body.extra_cull_margin = .24
	_pose()


func attach_car(local: bool) -> void:
	# Durante as partidas a pose vem do estado repassado pelo carro, inclusive em replays.
	set_process(false)
	_steps = AudioStreamPlayer3D.new()
	_steps.bus = "Engine"
	_steps.stream = Sfx.get_stream("wick_step")
	_steps.max_polyphony = 3
	_steps.unit_size = 10.0 if local else 3.2
	_steps.max_distance = 32.0
	_steps.max_db = -6.0
	add_child(_steps)


func _process(delta: float) -> void:
	# Sem carro, mostra apenas a respiração, o olhar e o movimento da cauda.
	_time += delta
	_pose()


func drive(car: CarPhysics, dt: float) -> void:
	if car.is_demoed:
		_run = 0.0
		_air = 0.0
		_boost = 0.0
		_phase = 0.0
		_flight = 0.0
		_kick_age = 1.0
		_kick = 0.0
		_climb = 0.0
		_impact = 0.0
		_land_age = 1.0
		_last_velocity = Vector3.ZERO
		_second_jump = false
		if _steps.playing:
			_steps.stop()
		_pose()
		return
	_time += dt
	var speed := car.vel.slide(car.basis.y).length()
	var ground := car.is_on_ground
	var effort := smoothstep(.18, 4.8, speed) if ground else 0.0
	_run = move_toward(_run, effort, dt * 7.5)
	_update_jump(car, dt)
	_boost = move_toward(_boost, 1.0 if car.is_boosting else 0.0, dt * 5.0)
	var rate := clampf(.9 + .117 * speed + .32 * _boost, .9, 3.82)
	var previous := _phase
	var step := rate * dt * _run
	_phase = fposmod(_phase + step, 1.0)
	_pose()
	if not ground or _run < .24 or not is_visible_in_tree():
		return
	# Cruza o instante do apoio uma única vez, inclusive na passagem de 1 para 0.
	for i in CONTACTS.size():
		var distance := fposmod(CONTACTS[i] - previous, 1.0)
		if distance > 0.0 and distance <= step:
			_steps.pitch_scale = 1.06 if i % 2 == 0 else .92
			_steps.volume_db = (-11.0 if i % 2 == 0 else -8.0) + linear_to_db(_run)
			_steps.play()
			break


func _update_jump(car: CarPhysics, dt: float) -> void:
	var second := car.has_double_jumped or car.has_flipped
	_kick_age += dt
	_land_age += dt
	if not car.is_on_ground:
		# O impulso extra acontece sem encostar no chão. Uma queda da parede
		# já começa em voo, sem simular um empurrão das patas.
		var launch := _flight == 0.0 and (car.has_jumped or car.vel.dot(car.basis.y) > 1.0)
		if launch or (second and not _second_jump):
			_kick_age = 0.0
		_flight += dt
		_air = move_toward(_air, 1.0, dt * 11.0)
		# Durante um giro a própria orientação do carro já inclina o conjunto.
		var vertical := clampf(car.vel.y / 3.2, -1.0, 1.0) * smoothstep(.25, .9, car.basis.y.y)
		_climb = move_toward(_climb, vertical, dt * 8.0)
	else:
		if _flight > .07:
			# Use a velocidade anterior ao impacto, inclusive ao pousar em uma parede.
			_impact = smoothstep(.45, 4.5, -_last_velocity.dot(car.basis.y))
			_land_age = 0.0
		_flight = 0.0
		_air = move_toward(_air, 0.0, dt * 15.0)
		_climb = move_toward(_climb, 0.0, dt * 7.0)
	# Um duplo muito rápido prolonga o gesto atual, sem voltar à pose inicial.
	if _kick_age < .15 and not car.is_on_ground:
		_kick = move_toward(_kick, 1.0, dt * 8.5)
	else:
		_kick = move_toward(_kick, 0.0, dt * 3.8)
	_second_jump = second
	_last_velocity = car.vel


func _pose() -> void:
	if not _material:
		return
	var angle := TAU * _phase
	var lift := _run * (.005 - .013 * cos(2.0 * angle) - .003 * cos(angle))
	var pitch := _run * (.058 * sin(angle + .21) - .015) - .045 * _boost
	var kick := smoothstep(0.0, 1.0, _kick)
	var crouch := (1.0 - _air) * _impact * smoothstep(0.0, .065, _land_age) * (1.0 - smoothstep(.065, .225, _land_age))
	var rebound := _impact * smoothstep(.16, .24, _land_age) * (1.0 - smoothstep(.24, .35, _land_age))
	var cycle := _time * 8.5
	var lean := _air * (.145 * _climb + .125 * kick + .028 * sin(cycle)) - .055 * crouch
	lift += _air * (.012 * kick + .006 * sin(cycle - .8)) - .034 * crouch + .006 * rebound
	# Gire perto do dorso, mantendo piloto e bocais juntos sem mover o corpo físico.
	_spine.rotation.x = pitch + lean
	_spine.position.z = -.235 * _body.scale.y * sin(lean)
	_spine.position.y = lift * _body.scale.y
	_material.set_shader_parameter("leap", Vector4(kick, _climb, cycle, crouch))
	_material.set_shader_parameter("gait", Vector4(_time, _run, _boost, _phase))
	_material.set_shader_parameter("posture", Vector3(lift, (pitch + lean) * _body.scale.x / _body.scale.y, _air))
