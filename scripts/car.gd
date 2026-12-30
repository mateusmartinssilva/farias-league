class_name Car
extends Node3D
## Nó visual de um carro. A física fica em CarPhysics (dentro da MatchSim); aqui só desenhamos.

enum Boost { FIRE, SMOKE }   # efeito do propulsor, escolhido na garagem

const Exhaust = preload("res://scripts/exhaust.gd")
const FLAME_SHADER = preload("res://assets/shaders/boost_flame.gdshader")
const TEAM_COLORS := [Color(0.1, 0.4, 1.0), Color(1.0, 0.45, 0.05)]

var physics: CarPhysics = CarPhysics.new()
var team := 0
var skin_file := SkinLoader.DEFAULT_SKIN
var boost_style := Boost.FIRE
var player_name := ""
var show_name := true
var is_local := false

var _skin: Node3D
var _wick: SkinLoader.Wick
var _rex := false
var _rex_step := -1
var _rex_sound: AudioStreamPlayer3D
var _wheels := [null, null, null, null]
var _wheel_base := []
var _anim: AnimationPlayer        # só nas skins que têm animação
var _jump_time := 0.0             # quanto falta para a animação de pulo poder ser trocada
var _hitbox_mesh: MeshInstance3D
var _boost_root: Node3D
var _flames: Array[Node3D] = []
var _boost_light: OmniLight3D
var _name_label: Label3D
var _was_demoed := false
var _engine: AudioStreamPlayer3D
var _boost_snd: AudioStreamPlayer3D
var _brake_snd: AudioStreamPlayer3D
var _brake_level := 0.0     # 0..1, sobe e desce suave conforme o quanto está freando
var _trail_particles: CPUParticles3D
var _embers: Array[CPUParticles3D] = []
var _fire_trails: Array[FireTrail] = []
var _smoke: Array[SmokeTrail] = []
static var _soft_tex: Texture2D
var _prev_jump := [false, false, false]   # has_jumped, has_double_jumped, has_flipped


func _ready() -> void:
	_build_hitbox_debug()
	_name_label = Label3D.new()
	_name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_label.no_depth_test = not physics.port
	_name_label.font_size = 48
	_name_label.pixel_size = 0.006
	_name_label.outline_size = 12
	_name_label.modulate = TEAM_COLORS[team].lightened(0.4)
	_name_label.position = Vector3(0, 1.1, 0)
	_name_label.text = player_name
	_name_label.visible = show_name and player_name != ""
	_name_label.set_meta("want", _name_label.visible)
	add_child(_name_label)
	set_skin(skin_file)
	_build_sounds()
	_build_supersonic_trail()
	_trail_particles.amount = Quality.particles(80)
	Settings.quality_changed.connect(_on_quality_changed)


func set_skin(file_name: String) -> void:
	skin_file = file_name
	if _skin != null:
		_skin.queue_free()
		_skin = null
	var actual := file_name
	_skin = SkinLoader.load_skin(file_name, TEAM_COLORS[team])
	if _skin == null and file_name != SkinLoader.DEFAULT_SKIN:
		actual = SkinLoader.DEFAULT_SKIN
		_skin = SkinLoader.load_skin(actual, TEAM_COLORS[team])
	if _skin == null:
		actual = ""
		_skin = _fallback_skin()
	add_child(_skin)
	_rex = actual == "woody_rex.glb"
	_rex_step = -1
	if _rex_sound:
		_rex_sound.stop()
		_rex_sound.queue_free()
		_rex_sound = null
	if _rex:
		_rex_sound = AudioStreamPlayer3D.new()
		_rex_sound.stream = Sfx.get_stream("wick_step")
		_rex_sound.bus = "Engine"
		_rex_sound.unit_size = 10.0 if is_local else 3.5
		_rex_sound.max_distance = 35.0
		_rex_sound.max_polyphony = 2
		_rex_sound.volume_db = -8.0
		add_child(_rex_sound)
	_wick = _skin as SkinLoader.Wick
	if _wick:
		_wick.attach_car(is_local)
	_wheels = SkinLoader.find_wheels(_skin)
	_anim = SkinLoader.find_animation(_skin)
	_wheel_base = []
	for w in _wheels:
		_wheel_base.append((w as Node3D).transform if w is Node3D else Transform3D.IDENTITY)
	_apply_skin_quality()
	_build_exhaust(actual)


func _on_quality_changed() -> void:
	_apply_skin_quality()
	_trail_particles.amount = Quality.particles(80)
	_apply_exhaust_quality()


## O LOD da Godot continua dependendo da distância. Preserve o carro local
## e antecipe a simplificação dos demais nas qualidades mais leves.
func _apply_skin_quality() -> void:
	if is_local:
		return
	var bias := 1.0
	if Quality.level == Quality.LOW:
		bias = 0.4
	elif Quality.level == Quality.MEDIUM:
		bias = 0.75
	for mi in _skin.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).lod_bias = bias


## Troca a cor do time com o carro já montado (modo "Quem toma gol sai").
func set_team(t: int) -> void:
	if t == team:
		return
	team = t
	SkinLoader.apply_team_color(_skin, TEAM_COLORS[team])
	_name_label.modulate = TEAM_COLORS[team].lightened(0.4)
	_trail_particles.color_ramp = _trail_gradient()


func _fallback_skin() -> Node3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = RL.HITBOX_SIZE
	mi.mesh = bm
	mi.position = RL.HITBOX_OFFSET
	bm.material = StandardMaterial3D.new()
	bm.material.resource_name = "Paint"
	var root := Node3D.new()
	root.add_child(mi)
	SkinLoader.apply_team_color(root, TEAM_COLORS[team])
	return root


func _build_hitbox_debug() -> void:
	_hitbox_mesh = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = RL.HITBOX_SIZE
	_hitbox_mesh.mesh = bm
	_hitbox_mesh.position = RL.HITBOX_OFFSET
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1, 1, 0, 0.25)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.no_depth_test = true
	_hitbox_mesh.material_override = m
	_hitbox_mesh.visible = false
	add_child(_hitbox_mesh)


## As referências e a orientação são calculadas uma só vez por troca de skin.
func _build_exhaust(file: String) -> void:
	if _boost_root != null:
		_boost_root.hide()
		_boost_root.queue_free()
		_flames.clear()
		_embers.clear()
		_fire_trails.clear()
		_smoke.clear()
		_boost_light = null
	_boost_root = Node3D.new()
	_boost_root.name = "Exhaust"
	var ports := Exhaust.ports(file, _skin)
	var mount: Node3D
	match file:
		"bob_esponja.glb":
			# A hélice acompanha a suspensão, sem girar os efeitos com as pás.
			mount = _skin.find_child("Corpo", true, false) as Node3D
		"john_wick.glb":
			# Os dois propulsores acompanham o mesmo movimento das costas.
			mount = _skin.find_child("WickSpine", true, false) as Node3D
		"woody_rex.glb":
			mount = _skin.find_child("Rex", true, false) as Node3D
	add_child(_boost_root)
	if mount != null:
		# Só o marcador fica na skin, para as chamas não alterarem suas dimensões.
		var follow := RemoteTransform3D.new()
		mount.add_child(follow)
		follow.transform = mount.global_transform.affine_inverse() * global_transform
		follow.remote_path = follow.get_path_to(_boost_root)
	var light_pos := Vector3.ZERO
	var total_radius := 0.0
	for port in ports:
		var spot := Node3D.new()
		spot.transform = Transform3D(Basis.looking_at(-port.axis, Vector3.UP), port.position)
		_boost_root.add_child(spot)
		if boost_style == Boost.SMOKE:
			_add_smoke(spot, port)
		else:
			_make_flame(spot, port)
			_add_embers(spot, port)
			light_pos += (port.position + port.axis * port.length * .58) * port.radius
			total_radius += port.radius
	if total_radius > 0.0:
		_boost_light = OmniLight3D.new()
		_boost_light.light_color = Color(1.0, 0.55, 0.2)
		_boost_light.omni_range = 3.5
		_boost_light.light_energy = 0.0
		_boost_light.shadow_enabled = false
		_boost_light.position = light_pos / total_radius
		_boost_root.add_child(_boost_light)
	_apply_exhaust_quality()


func _apply_exhaust_quality() -> void:
	# Divide a emissão entre as saídas sem multiplicar o custo nos carros com quatro.
	var count := _embers.size() + _smoke.size()
	var budget := Quality.particles(130 if boost_style == Boost.SMOKE else 18) * mini(count, 2)
	for i in count:
		var share := floori(float(budget) / count) + (1 if i < budget % count else 0)
		if boost_style == Boost.SMOKE:
			_smoke[i].rate = share
		else:
			_embers[i].amount = share
	if _boost_light != null:
		_boost_light.visible = Quality.level != Quality.LOW and physics.is_boosting and not physics.is_demoed


func _add_smoke(spot: Node3D, port: Exhaust.Outlet) -> void:
	var smoke := SmokeTrail.new()
	smoke.source = spot
	smoke.size_start = clampf(port.radius * 3.4, .048, .18)
	smoke.size_end = port.length * .6
	smoke.speed = port.length * 3.6
	_boost_root.add_child(smoke)
	_smoke.append(smoke)


func _make_flame(spot: Node3D, port: Exhaust.Outlet) -> void:
	var cone := CylinderMesh.new()
	cone.top_radius = port.radius * .12
	cone.bottom_radius = port.radius
	cone.height = port.length
	cone.radial_segments = 16
	cone.rings = 12
	cone.cap_top = false
	var mat := ShaderMaterial.new()
	mat.shader = FLAME_SHADER
	mat.set_shader_parameter("height", port.length)
	mat.set_shader_parameter("radius", port.radius)
	mat.set_shader_parameter("seed", randf() * 100.0)
	var m := MeshInstance3D.new()
	m.mesh = cone
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.position.y = port.length * .5
	var pivot := Node3D.new()
	pivot.rotation.x = PI * .5  # +Y do cilindro aponta para +Z da ponteira.
	pivot.visible = false
	pivot.add_child(m)
	spot.add_child(pivot)
	_flames.append(pivot)


func _build_sounds() -> void:
	_engine = AudioStreamPlayer3D.new()
	_engine.stream = Sfx.get_stream("engine")
	_engine.bus = "Engine"
	_engine.unit_size = 5.0 if not is_local else 14.0
	_engine.volume_db = -8.0
	_engine.autoplay = _wick == null and not _rex
	add_child(_engine)
	_boost_snd = AudioStreamPlayer3D.new()
	_boost_snd.stream = Sfx.get_stream("boost")
	_boost_snd.bus = "Engine"
	_boost_snd.unit_size = 6.0 if not is_local else 14.0
	_boost_snd.volume_db = 3.0
	add_child(_boost_snd)
	_brake_snd = AudioStreamPlayer3D.new()
	_brake_snd.stream = Sfx.get_stream("brake")
	_brake_snd.bus = "Engine"
	_brake_snd.unit_size = 5.0 if not is_local else 12.0
	_brake_snd.volume_db = -80.0
	add_child(_brake_snd)


## Bolinha suave (centro claro, borda transparente) para as partículas não ficarem quadradas.
static func soft_texture() -> Texture2D:
	if _soft_tex == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.8), Color(1, 1, 1, 0)])
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 64
		t.height = 64
		_soft_tex = t
	return _soft_tex


func _particle_material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = soft_texture()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_color = color
	return m


func _build_supersonic_trail() -> void:
	# Rastro supersônico (linhas claras saindo de trás das rodas traseiras)
	_trail_particles = CPUParticles3D.new()
	var q2 := QuadMesh.new()
	q2.size = Vector2(0.035, 0.035)
	q2.material = _particle_material(Color.WHITE)
	_trail_particles.mesh = q2
	_trail_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail_particles.lifetime = 0.35
	_trail_particles.local_coords = false
	_trail_particles.emitting = false
	_trail_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_POINTS
	_trail_particles.emission_points = PackedVector3Array([Vector3(-0.3, 0, 0), Vector3(0.3, 0, 0)])
	_trail_particles.direction = Vector3(0, 0, 1)
	_trail_particles.spread = 0.0
	_trail_particles.initial_velocity_min = 0.0
	_trail_particles.initial_velocity_max = 0.0
	_trail_particles.gravity = Vector3.ZERO
	_trail_particles.color_ramp = _trail_gradient()
	_trail_particles.position = Vector3(0, -0.08, (RL.WHEEL_OFFSETS[2] as Vector3).z + 0.1)
	add_child(_trail_particles)


func _trail_gradient() -> Gradient:
	var g := Gradient.new()
	var tc: Color = TEAM_COLORS[team].lightened(0.5)
	g.set_color(0, Color(tc.r, tc.g, tc.b, 0.45))
	g.set_color(1, Color(tc.r, tc.g, tc.b, 0.0))
	return g


func _add_embers(spot: Node3D, port: Exhaust.Outlet) -> void:
	var fire := CPUParticles3D.new()
	var fq := QuadMesh.new()
	fq.size = Vector2.ONE * clampf(port.radius * .72, .014, .028)
	fq.material = _particle_material(Color.WHITE)
	fire.mesh = fq
	fire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fire.lifetime = .38
	fire.local_coords = false
	fire.emitting = false
	fire.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	fire.emission_sphere_radius = port.radius * .78
	fire.direction = Vector3.BACK
	fire.spread = 9.0
	fire.initial_velocity_min = port.length * 2.8
	fire.initial_velocity_max = port.length * 5.6
	fire.gravity = Vector3(0, 3.0, 0)   # fogo sobe
	fire.scale_amount_min = 0.7
	fire.scale_amount_max = 1.3
	var fc := Curve.new()
	fc.add_point(Vector2(0, 0.5))
	fc.add_point(Vector2(0.25, 1.0))
	fc.add_point(Vector2(1, 0.15))
	fire.scale_amount_curve = fc
	var fg := Gradient.new()
	fg.offsets = PackedFloat32Array([0.0, 0.3, 0.7, 1.0])
	fg.colors = PackedColorArray([Color(1.0, 0.85, 0.4, 1.0), Color(1.0, 0.5, 0.1, 0.9),
		Color(0.8, 0.14, 0.02, 0.35), Color(0.2, 0.03, 0.01, 0.0)])
	fire.color_ramp = fg
	spot.add_child(fire)
	_embers.append(fire)
	var trail := FireTrail.new()
	trail.source = spot
	trail.width = clampf(port.radius * 1.3, .018, .065)
	_boost_root.add_child(trail)
	_fire_trails.append(trail)


func _update_audio_and_effects() -> void:
	var active := not physics.is_demoed
	var speed := physics.vel.length()
	var sp := clampf(speed / RL.CAR_MAX_SPEED, 0.0, 1.0)
	var engine_on := active and _wick == null and not _rex
	if _engine.playing != engine_on:
		_engine.playing = engine_on
	# Motor (arquivo alto e constante): tom e volume sobem com a velocidade e o acelerador
	var thr := absf(physics.last_controls.throttle)
	_engine.pitch_scale = 0.75 + sp * 0.75 + thr * 0.08 + (0.1 if not physics.is_on_ground else 0.0)
	_engine.volume_db = lerpf(-24.0, -13.0, clampf(sp * 0.8 + thr * 0.25, 0.0, 1.0))
	# Boost: o arquivo some no final, então repete só o trecho do meio
	var boosting := active and physics.is_boosting
	# nitro_car: ignição em ~0.65 s, trecho constante de 1.0 a 4.4 s repetido em loop
	if boosting and not _boost_snd.playing:
		_boost_snd.play(0.62)
	elif boosting and _boost_snd.get_playback_position() > 4.4:
		_boost_snd.seek(1.0)
	elif not boosting and _boost_snd.playing:
		_boost_snd.stop()
	# Freio: começa baixo e aumenta conforme o quanto freia (gatilho/tecla) e a velocidade;
	# powerslide derrapando de lado também chia.
	var brake_target := 0.0
	if active and physics.is_on_ground and speed > 1.5:
		var fwd_speed := physics.vel.dot(physics.forward())
		var c := physics.last_controls
		if c.throttle * fwd_speed < 0.0:
			brake_target = absf(c.throttle) * clampf(absf(fwd_speed) / 12.0, 0.2, 1.0)
		var lateral := absf(physics.vel.dot(physics.basis.x))
		if c.handbrake and lateral > 2.0:
			brake_target = maxf(brake_target, clampf((lateral - 2.0) / 10.0, 0.0, 0.8))
	var dt := get_physics_process_delta_time()
	var rate := 1.6 if brake_target > _brake_level else 4.0   # sobe devagar, solta mais rápido
	_brake_level = move_toward(_brake_level, brake_target, rate * dt)
	if _brake_level > 0.01:
		if not _brake_snd.playing:
			_brake_snd.play(0.15)
		elif _brake_snd.get_playback_position() > 1.35:
			_brake_snd.seek(0.25)
		_brake_snd.volume_db = linear_to_db(_brake_level) - 8.0
		_brake_snd.pitch_scale = 0.9 + _brake_level * 0.15
	elif _brake_snd.playing:
		_brake_snd.stop()
	for s in _smoke:
		s.active = boosting
	for f in _embers:
		f.emitting = boosting
	for tr in _fire_trails:
		tr.active = boosting
		tr.hot = physics.is_supersonic
	_trail_particles.emitting = active and physics.is_supersonic
	# Sons de pulo / pulo duplo / flip (borda de subida)
	if active and is_inside_tree():
		if physics.has_jumped and not _prev_jump[0]:
			Sfx.play_at(get_parent(), "jump", global_position, -6.0, randf_range(0.95, 1.05))
		if physics.has_double_jumped and not _prev_jump[1]:
			Sfx.play_at(get_parent(), "jump", global_position, -6.0, 1.2)
		if physics.has_flipped and not _prev_jump[2]:
			Sfx.play_at(get_parent(), "dodge", global_position, -3.0, randf_range(0.95, 1.05))
	_prev_jump[0] = physics.has_jumped
	_prev_jump[1] = physics.has_double_jumped
	_prev_jump[2] = physics.has_flipped


## Skins animadas: "Idle" parado, "Drive" andando ou no ar e "Jump" ao pular ou dar flip.
## Chamado antes dos sons, que guardam o estado anterior do pulo em _prev_jump.
func _update_animation() -> void:
	if _wick:
		# Em uma partida offline pausada a arena ainda sincroniza a última posição.
		if Net.mode == Net.Mode.OFFLINE and get_parent().get("paused") == true:
			return
		_wick.drive(physics, get_physics_process_delta_time())
		return
	if _anim == null or physics.is_demoed:
		if _rex:
			_rex_sound.stop()
			_rex_step = -1
		return
	if _rex:
		if Net.mode == Net.Mode.OFFLINE and get_parent().get("paused") == true:
			_anim.speed_scale = 0.0
			_rex_step = -1
			return
		_update_rex_stride()
	_jump_time -= get_physics_process_delta_time()
	var jumped: bool = (physics.has_jumped and not _prev_jump[0]) or (physics.has_double_jumped and not _prev_jump[1]) \
			or (physics.has_flipped and not _prev_jump[2])
	if jumped and _anim.has_animation("Jump"):
		_jump_time = 0.4
		if _rex:
			_anim.speed_scale = 1.0
		_anim.stop(true)
		_anim.play("Jump", 0.1)
		return
	if _anim.current_animation == "Jump" and (_jump_time > 0.0 or not physics.is_on_ground):
		return
	var clip := "Idle" if physics.is_on_ground and physics.vel.length() < 1.0 else "Drive"
	if _anim.current_animation != clip and _anim.has_animation(clip):
		_anim.play(clip, 0.25)


func _update_rex_stride() -> void:
	# O ciclo de corrida de dois segundos contém quatro passadas de cada pé.
	if _anim.current_animation != "Drive" or not physics.is_on_ground:
		_anim.speed_scale = 1.0
		_rex_step = -1
		return
	_anim.speed_scale = clampf(.48 + physics.vel.length() * .065, .5, 1.85)
	var step := floori(_anim.current_animation_position * 4.0)
	if step != _rex_step and _rex_step >= 0 and is_visible_in_tree():
		_rex_sound.pitch_scale = .68 if step % 2 else .74
		_rex_sound.play()
	_rex_step = step


func toggle_hitbox() -> void:
	_hitbox_mesh.visible = not _hitbox_mesh.visible


## Copia o estado da física para o nó (chamado depois de cada tick).
func sync_from_physics() -> void:
	# nome some quando a câmera está colada no carro (não tapa a tela)
	if _name_label.get_meta("want", false):
		var cam := get_viewport().get_camera_3d()
		_name_label.visible = cam == null or cam.global_position.distance_to(global_position) > 7.0
	var demoed := physics.is_demoed
	visible = not demoed
	global_transform = physics.get_transform()
	if _was_demoed and not demoed:
		reset_physics_interpolation()
	_was_demoed = demoed
	for i in 4:
		var w = _wheels[i]
		if w == null:
			continue
		var turn := Basis(Vector3.RIGHT, -physics.w_spin[i])
		if i < 2:
			turn = Basis(Vector3.UP, -physics.w_steer[i]) * turn
		if w is SkinLoader.WheelBone:
			(w as SkinLoader.WheelBone).turn(turn)
		else:
			var base: Transform3D = _wheel_base[i]
			(w as Node3D).transform = Transform3D(turn * base.basis, base.origin)
	_update_animation()
	_update_audio_and_effects()
	var on := physics.is_boosting and not physics.is_demoed
	for flame in _flames:
		flame.visible = on
		if on:
			var s := randf_range(0.94, 1.06) * (1.25 if physics.is_supersonic else 1.0)
			flame.scale = Vector3(1.0, s, 1.0)
	if _boost_light != null:
		_boost_light.visible = on and Quality.level != Quality.LOW
		if _boost_light.visible:
			_boost_light.light_energy = randf_range(1.0, 1.5)
