class_name GameCamera
extends Camera3D
## Câmera no estilo da câmera padrão do Rocket League, com ball cam alternável.
## Os valores vêm do autoload Settings (tela de configurações). Padrões do RL:
## FOV 110, distância 270, altura 100, ângulo -3, rigidez 0.45, giro 2.5, transição 1.2.

const NEAR_DEFAULT := 0.05
const SURFACE_MARGIN := 0.3
const CAR_RADIUS := 0.95   # inclui o deslocamento da hitbox em relação à origem
const STICK_YAW_RATE := TAU / 2.5   # uma volta por segundo com o giro padrão e o eixo no máximo
const BLUE_GOAL := 1 << 1
const ORANGE_GOAL := 1 << 2
# Deslocamento em metros (distância, altura) sobre a câmera configurada.
# Cada piloto alterna entre as vistas padrão, alta e próxima.
const KART_VIEWS := [Vector2.ZERO, Vector2(.8, 1.3), Vector2(-.6, -.38)]

var target: Car
var ball: Node3D
var device := GameInput.ANY_DEVICE
var ball_cam := true
var rear_allowed := true
var kart := false
var _kart_view := 0
var _kart_offset := Vector2.ZERO
var _kart_size := 1.0
var _kart_y := 0.0
var _kart_speed := 0.0
var kart_slipping := false
var kart_track
var kart_progress := 0.0
var _kart_climb := 0.0

var _dir := Vector3.FORWARD
var _air_heading := Vector3.FORWARD   # direção da câmera do carro no ar (só gira com o yaw)
var _up := Vector3.UP
var _look_yaw := 0.0
var _look_pitch := 0.0
var _ball_focus := 1.0
var _wall_pitch := 0.0
var _mouse_idle := 0.0
var _initialized := false
var _shake := 0.0


func _ready() -> void:
	keep_aspect = Camera3D.KEEP_WIDTH   # no RL o FOV é horizontal
	ball_cam = Settings.ball_cam_default
	fov = _horizontal_fov(get_viewport().get_visible_rect().size)
	near = NEAR_DEFAULT
	far = 400.0
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func _horizontal_fov(size: Vector2) -> float:
	if device == GameInput.ANY_DEVICE or size.y <= 0.0:
		return Settings.cam_fov
	# Na divisão vertical, 110° em meia tela deixa o carro pequeno demais.
	# Passe de 90° em 8:9 ao ajuste normal sem sair do intervalo do menu.
	var width := clampf(inverse_lerp(8.0 / 9.0, 1.45, size.x / size.y), 0.0, 1.0)
	return maxf(60.0, Settings.cam_fov * lerpf(90.0 / 110.0, 1.0, width))


func snap() -> void:
	_initialized = false


## Tremida rápida (gol, demolição, batida forte). amount ~0.1 a 0.5.
func shake(amount: float) -> void:
	if Settings.cam_shake:
		_shake = maxf(_shake, amount)


func _unhandled_input(event: InputEvent) -> void:
	# Para solo e rede, preserve o tratamento normal depois da interface.
	if not kart and device == GameInput.ANY_DEVICE and event.is_action_pressed("ball_cam"):
		ball_cam = not ball_cam


## A raiz da partida repassa os eventos do kart e das telas divididas.
func handle_local_input(event: InputEvent) -> void:
	if device != GameInput.ANY_DEVICE and not (
			(device == GameInput.KEYBOARD and event is InputEventKey)
			or (device >= 0 and event is InputEventJoypadButton and event.device == device)):
		return
	if kart:
		if event.is_action_pressed("kart_camera"):
			_kart_view = (_kart_view + 1) % KART_VIEWS.size()
	elif ball != null and event.is_action_pressed("ball_cam"):
		ball_cam = not ball_cam


func _process(delta: float) -> void:
	if target == null:
		return
	if target.physics.is_demoed:
		GameInput.consume_mouse_look(device)
		snap()
		return
	var size := get_viewport().get_visible_rect().size
	fov = _horizontal_fov(size)
	if kart:
		_follow_kart(delta)
		return
	var cam_distance := Settings.cam_distance * RL.UU
	var cam_height := Settings.cam_height * RL.UU
	var stiffness := Settings.cam_stiffness
	var t := target.get_global_transform_interpolated()
	var car_pos := t.origin
	var car_up := t.basis.y
	var grounded := target.physics.is_on_ground

	# Na ball cam, projetar a bola no plano da parede faz a câmera olhar ao longo
	# do vidro. Mantenha o horizonte nivelado para poder recuar para fora do campo.
	var tracking_ball := ball_cam and ball != null and ball.visible
	var desired_up := car_up if grounded and not tracking_ball else Vector3.UP
	_up = _slerp_dir(_up, desired_up, 1.0 - exp(-4.0 * delta)) if _initialized else desired_up

	var port := target.physics.port
	var wall := _wall_weight(car_pos, port)
	var desired_pitch := 0.0
	var turn_weight := 1.0
	var heading := _track_air_heading(t.basis, grounded, delta)
	var desired_dir := heading
	var ball_pos := Vector3.ZERO
	if tracking_ball:
		ball_pos = ball.get_global_transform_interpolated().origin
		var to_ball := ball_pos - car_pos
		var flat := to_ball.slide(_up)
		var distance := flat.length()
		# Gire o braço em torno do carro para que a bola não fique escondida
		# atrás dele quando estiver mais baixa ou mais alta na parede.
		var elevation := atan2(to_ball.dot(_up), maxf(distance, cam_distance))
		# Comece a enquadrar a bola alta na aproximação da parede.
		wall = maxf(wall, _wall_weight(ball_pos) * smoothstep(0.15, 0.55, elevation))
		desired_pitch = wall * clampf(elevation, -0.6, 1.05)
		# Bola quase em cima do carro: a direção horizontal até ela fica instável e a câmera
		# rodopiava. Perto assim, a câmera quase não gira; longe (> 2.5 m) segue a bola inteira.
		turn_weight = clampf((distance - 0.5) / 2.0, 0.0, 1.0)
		desired_dir = flat
	else:
		desired_dir = desired_dir.slide(_up)
	if desired_dir.length_squared() < 1e-6:
		desired_dir = target.physics.vel.slide(_up)
		if desired_dir.length_squared() < 1e-6:
			desired_dir = _dir.slide(_up)
		if desired_dir.length_squared() < 1e-6:
			desired_dir = Vector3.FORWARD.slide(_up) if absf(_up.z) < 0.9 else Vector3.RIGHT.slide(_up)
	desired_dir = desired_dir.normalized()

	if not _initialized:
		_dir = desired_dir
		_wall_pitch = desired_pitch
		_initialized = true
	else:
		var rate := lerpf(6.0, 20.0, stiffness) * (Settings.cam_transition if ball_cam else 1.0)
		var blend := 1.0 - exp(-rate * delta)
		_wall_pitch = lerpf(_wall_pitch, desired_pitch, blend)
		# No salto ou ao passar por baixo da bola o rumo pode inverter.
		# Gire no plano da câmera, inclusive se as direções forem opostas.
		_dir = _dir.slide(_up).normalized()
		if _dir.is_zero_approx():
			_dir = desired_dir
		var yaw := _dir.signed_angle_to(desired_dir, _up) * turn_weight * blend
		yaw = lerpf(yaw, clampf(yaw, -6.0 * delta, 6.0 * delta), wall)
		_dir = _dir.rotated(_up, yaw)

	# O retrovisor muda só o enquadramento deste quadro. A câmera normal
	# continua acompanhando o carro ou a bola, com o ângulo livre preservado.
	var rear := rear_allowed and GameInput.rear_pressed(device)
	var view_up := _up
	var dir: Vector3
	if rear:
		GameInput.consume_mouse_look(device)
		view_up = car_up if grounded else Vector3.UP
		dir = -heading.slide(view_up).normalized()
		if dir.is_zero_approx():
			dir = -_air_heading
		wall = _wall_weight(car_pos, port)
	else:
		_update_orbit(delta)
		dir = Basis(_up, _look_yaw) * _dir
	var right := dir.cross(view_up).normalized()
	if not rear:
		dir = Basis(right, _look_pitch) * dir

	# Distância cresce um pouco com a velocidade quando a câmera não é rígida
	var speed := target.physics.vel.length()
	var dist := cam_distance * (1.0 + (1.0 - stiffness) * 0.25 * clampf(speed / RL.CAR_MAX_SPEED, 0.0, 1.0))
	var half_vertical := atan(tan(deg_to_rad(fov) * 0.5) * size.y / size.x)
	# Com zoom alto e FOV estreito, deixe espaço para o comprimento do carro na vertical.
	var fit_distance := CAR_RADIUS / sin(half_vertical * 0.85)
	dist = lerpf(dist, maxf(dist, fit_distance), wall)
	var cam_pos := car_pos - dir * dist + view_up * cam_height

	# Olhando para cima, a câmera não desce abaixo de uma altura mínima acima do carro:
	# ela para ali e só inclina a visão para cima (não entra no chão nem no carro).
	const MIN_CAM_HEIGHT := 0.45
	var h_above := (cam_pos - car_pos).dot(view_up)
	if h_above < MIN_CAM_HEIGHT:
		cam_pos += view_up * (MIN_CAM_HEIGHT - h_above)

	var follow_ball := not rear and tracking_ball and _ball_focus > 0.0
	var pitch := 0.0 if rear else _wall_pitch * _ball_focus
	cam_pos = car_pos + (cam_pos - car_pos).rotated(right, pitch)
	# Se o chão impedir a descida, ganhe campo de visão recuando na horizontal.
	if follow_ball and cam_pos.y < SURFACE_MARGIN:
		cam_pos -= _dir * (SURFACE_MARGIN - cam_pos.y) * 1.6 * wall * _ball_focus
	cam_pos = _limit_position(car_pos, cam_pos, port)

	var look_dir: Vector3
	var angle_dir := Basis(right, deg_to_rad(Settings.cam_angle)) * dir
	if follow_ball:
		var to_ball := (ball_pos - cam_pos).normalized()
		# Limita o quanto a ball cam olha para cima/baixo, como no RL
		var elev := asin(clampf(to_ball.dot(view_up), -1.0, 1.0))
		var max_elev := deg_to_rad(40.0 + 20.0 * wall)
		var min_elev := deg_to_rad(-25.0 - 30.0 * wall)
		if elev > max_elev or elev < min_elev:
			var h := (to_ball - view_up * to_ball.dot(view_up)).normalized()
			var e := clampf(elev, min_elev, max_elev)
			to_ball = h * cos(e) + view_up * sin(e)
		look_dir = angle_dir.slerp(to_ball, 0.85 * _ball_focus).normalized()
	else:
		look_dir = angle_dir

	if wall > 0.0:
		# Reserve espaço para a carroceria também em telas largas e com FOV menor.
		var to_car := (car_pos - cam_pos).normalized()
		var turn := to_car.angle_to(look_dir)
		var limit := half_vertical * lerpf(0.75, 0.58, smoothstep(0.2, 2.0, car_pos.y))
		var car_angle := asin(CAR_RADIUS / maxf(cam_pos.distance_to(car_pos), CAR_RADIUS))
		limit = minf(limit, maxf(half_vertical - car_angle, 0.0))
		if turn > limit:
			look_dir = _slerp_dir(look_dir, to_car, wall * (1.0 - limit / turn))

	if _shake > 0.0:
		cam_pos += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * _shake * 0.15
		_shake = maxf(0.0, _shake - delta * 1.5)

	global_position = cam_pos
	# Do lado de fora, corte a primeira fileira e os LEDs antes que escondam
	# o carro. O plano de corte sempre fica aquém da carroceria.
	var outside := -_wall_distance(cam_pos, port) if port or not _in_goal(car_pos) else 0.0
	var depth := (car_pos - cam_pos).dot(look_dir)
	near = maxf(NEAR_DEFAULT, minf(outside - 0.65, depth - 1.0))
	# Só esta câmera deixa de desenhar a moldura que ficou entre ela e o carro.
	var hidden_goal := 0
	if not port and outside > 0.0 and absf(cam_pos.z) > RL.ARENA_HALF_Z and absf(cam_pos.x) < RL.GOAL_HALF_WIDTH + 5.0:
		hidden_goal = BLUE_GOAL if cam_pos.z > 0.0 else ORANGE_GOAL
	cull_mask = (cull_mask | BLUE_GOAL | ORANGE_GOAL) & ~hidden_goal
	if absf(look_dir.dot(view_up)) < 0.999:
		look_at(cam_pos + look_dir, view_up)


## Pista aberta, sem limites ou goleiras da arena. Recua na transformação gigante.
func _follow_kart(delta: float) -> void:
	var t := target.get_global_transform_interpolated()
	# O relevo inclina o modelo, mas o eixo de órbita permanece horizontal.
	var fwd := Vector3(-t.basis.z.x, 0.0, -t.basis.z.z).normalized()
	var up := Vector3.UP
	var rear := rear_allowed and GameInput.rear_pressed(device)
	# O impulso vertical do salto não altera o rumo nem o recuo.
	var planar := target.physics.vel.slide(up)
	var speed := planar.length()
	var heading := fwd
	if speed > 1.0:
		var velocity := planar / speed
		var blend := smoothstep(1.0, 5.0, speed) * smoothstep(0.0, .65, fwd.dot(velocity))
		heading = fwd.lerp(velocity, .28 * blend).normalized()
	if kart_slipping and _initialized:
		# A banana roda o carro por uma volta completa sem arrastar a câmera.
		heading = _dir
	if not _initialized:
		_initialized = true
		_dir = heading
		_kart_y = t.origin.y
		_kart_speed = speed
		_kart_size = t.basis.x.length()
		_kart_climb = 0.0
	_kart_y = lerpf(_kart_y, t.origin.y, 1.0 - exp(-delta * 11.0))
	_kart_speed = lerpf(_kart_speed, speed, 1.0 - exp(-delta * 6.0))
	var focus := Vector3(t.origin.x, _kart_y, t.origin.z)
	var angle := _dir.signed_angle_to(heading, up)
	_dir = _dir.rotated(up, angle * (1.0 - exp(-delta * (10 + 10 * Settings.cam_stiffness)))).normalized()
	_kart_size = lerpf(_kart_size, t.basis.x.length(), 1.0 - exp(-delta * 14.0))
	var factor := 1.0 + (_kart_size - 1.0) * .53
	var dir := -fwd
	if rear:
		GameInput.consume_mouse_look(device)
	else:
		_update_orbit(delta)
		dir = _dir.rotated(up, _look_yaw)
	_kart_offset = _kart_offset.lerp(KART_VIEWS[_kart_view], 1.0 - exp(-delta * 9.0))
	var dist := maxf(2.15, Settings.cam_distance * RL.UU) + .32 + .018 * _kart_speed + _kart_offset.x
	var height := maxf(.85, Settings.cam_height * RL.UU) + .38 + _kart_offset.y
	var pitch := 0.0 if rear else _look_pitch
	var eye := focus - dir * dist * factor + up * maxf(.5, height - pitch * 1.7) * factor
	# Nos viadutos a câmera segue o perfil da pista do piloto, inclusive no retrovisor.
	if kart_track:
		var ahead := Vector2(t.origin.x + dir.x * 2.65, t.origin.z + dir.z * 2.65)
		var ground: float = kart_track.height_at(Vector2(t.origin.x, t.origin.z), kart_progress)
		var climb: float = kart_track.height_at(ahead, kart_progress) - ground
		_kart_climb = lerpf(_kart_climb, clampf(climb, -.85, .85), 1.0 - exp(-delta * 8.0))
		var at := Vector2(eye.x, eye.z)
		var floor_y: float = kart_track.height_at(at, kart_progress)
		var ceiling: float = kart_track.camera_ceiling(at, kart_progress)
		eye.y = maxf(floor_y + .88, minf(eye.y - _kart_climb * .34, ceiling))
		focus.y += _kart_climb * .56
	if _shake > 0:
		eye += Vector3(randf_range(-1,1), randf_range(-1,1), 0) * _shake * .15
		_shake = maxf(0, _shake - delta * 1.5)
	global_position = eye
	look_at(focus + dir * (2.65 * factor) + up * (.23 + pitch * 1.4) * factor, up)


func _update_orbit(delta: float) -> void:
	var swivel := Settings.cam_swivel
	# Olhar em volta (analógico direito ou mouse)
	var stick := GameInput.read_look_stick(device)
	var mouse := GameInput.consume_mouse_look(device) * 0.004
	if Settings.invert_look_y:
		stick.y = -stick.y
		mouse.y = -mouse.y
	# Mouse fornece deslocamento, analógico fornece velocidade. Ao cruzar ±180°
	# trocamos somente a representação do ângulo, sem limitar o giro.
	var stick_turn := clampf(stick.x, -1.0, 1.0) * STICK_YAW_RATE * swivel * delta
	_look_yaw = wrapf(_look_yaw - mouse.x - stick_turn, -PI, PI)
	if mouse.length_squared() > 0.0:
		_mouse_idle = 0.0
		_look_pitch = clampf(_look_pitch - mouse.y, -0.6, 0.6)
	else:
		_mouse_idle += delta
	var k := 1.0 - exp(-swivel * 3.0 * delta)
	var recenter := stick.length_squared() == 0.0 and _mouse_idle > 0.6
	if stick.length_squared() > 0.0:
		_look_pitch = lerpf(_look_pitch, -clampf(stick.y, -1, 1) * 0.6, k)
	elif recenter:
		_look_yaw = lerpf(_look_yaw, 0.0, k)
		_look_pitch = lerpf(_look_pitch, 0.0, k)

	# Durante uma volta, passar pela direção da bola não deve puxar a câmera
	# de volta. Retome o foco gradualmente só quando o jogador soltar o controle.
	var centered := 1.0 - smoothstep(0.0, 0.6, absf(_look_yaw))
	if recenter:
		_ball_focus = lerpf(_ball_focus, centered, k)
	else:
		_ball_focus = minf(_ball_focus, centered)


## Na meia altura da arena não há rampas nem abertura dos gols. Assim a
## distância horizontal acompanha inclusive os cantos arredondados.
static func _wall_distance(p: Vector3, port := false) -> float:
	return ArenaSDF.dist(Vector3(p.x, RL.ARENA_HEIGHT * 0.5, p.z), port, -1)


static func _wall_weight(p: Vector3, port := false) -> float:
	return 1.0 - smoothstep(1.0, 5.0, _wall_distance(p, port))


static func _in_goal(p: Vector3) -> bool:
	return absf(p.z) > RL.ARENA_HALF_Z - RL.ARENA_FILLET and absf(p.x) < RL.GOAL_HALF_WIDTH and p.y < RL.GOAL_HEIGHT


static func _limit_position(car_pos: Vector3, cam_pos: Vector3, port := false) -> Vector3:
	# As laterais e o fundo têm face só para dentro. O chão, o teto e a
	# estrutura atrás de cada gol continuam sólidos para a câmera.
	cam_pos.y = clampf(cam_pos.y, SURFACE_MARGIN, RL.ARENA_HEIGHT - SURFACE_MARGIN)
	if port:
		return cam_pos
	if not _in_goal(car_pos):
		# Não entre na rede por trás ao passar junto à trave.
		if _in_goal(cam_pos) and absf(cam_pos.z) > RL.ARENA_HALF_Z:
			if absf(car_pos.x) >= RL.GOAL_HALF_WIDTH:
				cam_pos.x = signf(car_pos.x) * RL.GOAL_HALF_WIDTH
			elif car_pos.y >= RL.GOAL_HEIGHT:
				cam_pos.y = RL.GOAL_HEIGHT
		return cam_pos
	# Dentro do gol, preserve a distância à rede.
	var offset := cam_pos - car_pos
	while ArenaSDF.dist(cam_pos) < SURFACE_MARGIN and offset.length() > 1.2:
		offset *= 0.9
		cam_pos = car_pos + offset
	for i in 4:
		var d := ArenaSDF.dist(cam_pos)
		if d >= SURFACE_MARGIN:
			break
		cam_pos += ArenaSDF.normal(cam_pos) * (SURFACE_MARGIN - d)
	return cam_pos


## Direção da câmera do carro (ball cam desligada). No chão segue o bico do carro. No ar, como no
## RL, só o giro em volta do eixo vertical gira a câmera: flip e air roll não fazem ela dar a volta
## (antes, no meio de um flip frontal o bico apontava para trás e a câmera girava 180°).
func _track_air_heading(b: Basis, grounded: bool, delta: float) -> Vector3:
	var fwd := -b.z
	if grounded or not _initialized:
		var f := fwd - Vector3.UP * fwd.y
		if f.length_squared() > 0.04:
			_air_heading = f.normalized()
		return fwd
	var yaw_rate := target.physics.ang_vel.y
	_air_heading = (Basis(Vector3.UP, yaw_rate * delta) * _air_heading)
	_air_heading.y = 0.0
	# Com o carro mais ou menos nivelado, corrige devagar para o bico (sem acumular erro)
	var f := fwd - Vector3.UP * fwd.y
	if b.y.y > 0.5 and f.length_squared() > 0.25:
		_air_heading = _slerp_dir(_air_heading.normalized(), f.normalized(), 1.0 - exp(-3.0 * delta))
	if _air_heading.length_squared() < 1e-6:
		_air_heading = _dir
	_air_heading = _air_heading.normalized()
	return _air_heading


static func _slerp_dir(a: Vector3, b: Vector3, w: float) -> Vector3:
	if a.dot(b) < -0.999:
		return b
	return a.slerp(b, w).normalized()
