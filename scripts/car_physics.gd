class_name CarPhysics
extends RefCounted
## Física do carro, sem VehicleBody3D. Reproduz o Car.cpp + btVehicleRL.cpp do RocketSim:
## 4 raios de suspensão, atrito lateral por roda, força que gruda nas superfícies,
## e a hitbox Octane como caixa rígida contra a arena.
##
## A ordem de cada tick segue o RocketSim:
##   1. raios das rodas + cálculo dos impulsos de atrito (com os valores do tick anterior)
##   2. _UpdateWheels: acelerador/freio, direção, coeficientes de atrito, força de grude
##   3. (Fase 2) pulo, flip, controle no ar, boost
##   4. auto-endireitar
##   5. aplica suspensão e atrito, integra (gravidade), colide a hitbox, integra a posição

const NUM_WHEELS := 4
const KART_CRUISE := 10.7
const KART_TOP := 16.5
const KART_JUMP_DURATION := .65
const KART_JUMP_HEIGHT := 1.1

# ---------------------------------------------------------------- Estado público
const Mud := preload("res://scripts/marsh_mud.gd")
var port := false
var marsh := false
var _near_box := -1
var pos := Vector3.ZERO
var basis := Basis.IDENTITY
var vel := Vector3.ZERO
var ang_vel := Vector3.ZERO
var boost := RL.BOOST_SPAWN_AMOUNT
var is_on_ground := false
var num_wheels_contact := 0
var handbrake_val := 0.0
var is_supersonic := false
var supersonic_time := 0.0
var world_contact := false
var world_contact_normal := Vector3.UP
var last_controls := CarControls.new()

# Pulo / flip / boost (Car.cpp)
var is_jumping := false
var has_jumped := false
var jump_time := 0.0
var kart_height := 0.0
var has_double_jumped := false
var has_flipped := false
var is_flipping := false
var flip_time := 0.0
var flip_rel_torque := Vector2.ZERO   # x = lateral (roll), y = frente/trás (pitch)
var air_time := 0.0
var air_time_since_jump := 0.0
var is_auto_flipping := false
var auto_flip_timer := 0.0
var auto_flip_torque_scale := 0.0
var is_boosting := false
var boosting_time := 0.0
var time_since_boosted := 0.0
var infinite_boost := false

# Demolição (controlado pela partida)
var is_demoed := false
var demo_respawn_timer := 0.0
var car_contact_cooldown := 0.0

# ---------------------------------------------------------------- Estado das rodas
var w_contact: Array[bool] = [false, false, false, false]
var w_hardpoint := PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
var w_axle := PackedVector3Array([Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT])
var w_contact_point := PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
var w_normal := PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
var w_susp_len := PackedFloat64Array([0.0, 0.0, 0.0, 0.0])
var w_susp_rel_vel := PackedFloat64Array([0.0, 0.0, 0.0, 0.0])
var w_clipped_inv := PackedFloat64Array([1.0, 1.0, 1.0, 1.0])
var w_extra_pushback := PackedFloat64Array([0.0, 0.0, 0.0, 0.0])
var w_steer := PackedFloat64Array([0.0, 0.0, 0.0, 0.0])
var w_engine := PackedFloat64Array([0.0, 0.0, 0.0, 0.0])
var w_brake := PackedFloat64Array([0.0, 0.0, 0.0, 0.0])
var w_lat_friction := PackedFloat64Array([1.0, 1.0, 1.0, 1.0])
var w_long_friction := PackedFloat64Array([1.0, 1.0, 1.0, 1.0])
var w_impulse := PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
var w_spin := PackedFloat64Array([0.0, 0.0, 0.0, 0.0])  # só visual (rad)

# ---------------------------------------------------------------- Interno
var _force := Vector3.ZERO       # força central acumulada no tick (N)
var _ang_accel := Vector3.ZERO   # aceleração angular acumulada no tick (rad/s²)
var _inv_inertia := Vector3.ONE  # inverso do tensor de inércia (local, diagonal)
var _hit_points := PackedVector3Array()
var _flip_heading := Vector3.FORWARD


func _init() -> void:
	# Inércia de caixa da Bullet: m/12 * (soma dos quadrados dos outros dois lados)
	var s := RL.HITBOX_SIZE
	var k := RL.CAR_MASS / 12.0
	var ix := k * (s.y * s.y + s.z * s.z)   # eixo lateral (pitch)
	var iy := k * (s.x * s.x + s.z * s.z)   # eixo vertical (yaw)
	var iz := k * (s.x * s.x + s.y * s.y)   # eixo longitudinal (roll)
	_inv_inertia = Vector3(1.0 / ix, 1.0 / iy, 1.0 / iz)
	# Pontos de amostragem da hitbox (cantos, meio das arestas e centro das faces)
	var h := s * 0.5
	for x in [-1, 0, 1]:
		for y in [-1, 0, 1]:
			for z in [-1, 0, 1]:
				if x == 0 and y == 0 and z == 0:
					continue
				_hit_points.append(RL.HITBOX_OFFSET + Vector3(h.x * x, h.y * y, h.z * z))


func reset(t: Transform3D, boost_amount: float = RL.BOOST_SPAWN_AMOUNT) -> void:
	pos = t.origin
	basis = t.basis.orthonormalized()
	_reset_flip_heading()
	vel = Vector3.ZERO
	ang_vel = Vector3.ZERO
	boost = boost_amount
	handbrake_val = 0.0
	is_supersonic = false
	supersonic_time = 0.0
	world_contact = false
	is_jumping = false
	has_jumped = false
	jump_time = 0.0
	kart_height = 0.0
	has_double_jumped = false
	has_flipped = false
	is_flipping = false
	flip_time = 0.0
	air_time = 0.0
	air_time_since_jump = 0.0
	is_auto_flipping = false
	auto_flip_timer = 0.0
	is_boosting = false
	boosting_time = 0.0
	time_since_boosted = 0.0
	is_demoed = false
	demo_respawn_timer = 0.0
	car_contact_cooldown = 0.0
	last_controls = CarControls.new()
	for i in NUM_WHEELS:
		w_steer[i] = 0.0
		w_engine[i] = 0.0
		w_brake[i] = 0.0
		w_impulse[i] = Vector3.ZERO


func get_transform() -> Transform3D:
	return Transform3D(basis, pos)


func forward() -> Vector3:
	return -basis.z


func _reset_flip_heading() -> void:
	var flat := forward().slide(Vector3.UP)
	if flat.length_squared() < 1e-6:
		flat = Vector3.UP.cross(basis.x)
	_flip_heading = flat.normalized()


## Ao passar pela vertical, a projeção do bico troca de sinal. No ar,
## mantenha o sentido contínuo do salto, acompanhando as curvas de A/D.
func _update_flip_heading() -> void:
	var flat := forward().slide(Vector3.UP)
	if flat.length_squared() < 0.04:
		return   # quase vertical, use o último rumo estável
	if not is_on_ground and flat.dot(_flip_heading) < 0.0:
		flat = -flat
	_flip_heading = flat.normalized()


# ---------------------------------------------------------------- Corpo rígido
func _inv_i(v: Vector3) -> Vector3:
	return basis * (_inv_inertia * (v * basis))


func apply_impulse(j: Vector3, rel: Vector3) -> void:
	vel += j / RL.CAR_MASS
	ang_vel += _inv_i(rel.cross(j))


func _impulse_denom(rel: Vector3, n: Vector3) -> float:
	return 1.0 / RL.CAR_MASS + n.dot(_inv_i(rel.cross(n)).cross(rel))


# ---------------------------------------------------------------- Tick
## O salto é uma parábola relativa ao piso da faixa atual, inclusive nas pontes.
## O tempo basta para reconstituir a mesma altura e velocidade em cada cliente.
func set_kart_jump_time(elapsed: float) -> void:
	# O tempo recebido via rede é float32. Pouse no mesmo tick que o host.
	jump_time = elapsed if elapsed < KART_JUMP_DURATION - .000001 else 0.0
	var t := jump_time / KART_JUMP_DURATION
	kart_height = 4.0 * KART_JUMP_HEIGHT * t * (1.0 - t)
	has_jumped = jump_time > 0.0
	vel.y = 4.0 * KART_JUMP_HEIGHT * (1.0 - 2.0 * t) / KART_JUMP_DURATION if has_jumped else 0.0
	is_on_ground = not has_jumped
	num_wheels_contact = NUM_WHEELS if is_on_ground else 0
	w_contact.fill(is_on_ground)


## Mantenha a direção e o turbo no plano da pista durante o salto.
func step_kart(input: CarControls, dt: float, grass: bool) -> void:
	var c := input.copy()
	c.clamp_fix()
	var jumping := has_jumped or (c.jump and not last_controls.jump)
	var floor_y := pos.y - kart_height
	vel.y = 0.0
	c.pitch = 0
	c.yaw = 0
	c.roll = 0
	is_on_ground = true
	num_wheels_contact = NUM_WHEELS
	_force = Vector3.ZERO
	for i in NUM_WHEELS:
		w_contact[i] = true
		w_normal[i] = Vector3.UP
		w_hardpoint[i] = pos + basis * (RL.WHEEL_OFFSETS[i] as Vector3)
		w_contact_point[i] = Vector3(w_hardpoint[i].x, pos.y - RL.CAR_SPAWN_REST_Z, w_hardpoint[i].z)
		w_axle[i] = Basis(Vector3.UP, -w_steer[i]) * basis.x
	var speed := vel.dot(forward())
	_calc_friction_impulses()
	_update_wheels(c, dt, NUM_WHEELS, speed, true)
	_apply_friction_impulses(dt)
	_update_boost(c, dt)
	# O turbo continua permitindo ultrapassar, mas cresce e recua sem degraus.
	vel += _force * (.64 * dt / RL.CAR_MASS)
	vel.y = 0.0
	ang_vel = Vector3.UP * clampf(ang_vel.y, -RL.CAR_MAX_ANG_SPEED, RL.CAR_MAX_ANG_SPEED)
	if grass:
		# Resistência gradual, inclusive com boost. Nada de freada instantânea na borda.
		vel *= exp(-1.25 * dt)
		var cap := 6.6 if is_boosting else 5.1
		if vel.length_squared() > cap * cap:
			vel = vel.move_toward(vel.normalized() * cap, 10.0 * dt)
	elif not is_boosting and vel.length_squared() > KART_CRUISE * KART_CRUISE:
		vel = vel.move_toward(vel.normalized() * KART_CRUISE, 4.2 * dt)
	vel = vel.limit_length(KART_TOP)
	pos += vel * dt
	basis = (Basis(Vector3.UP, ang_vel.y * dt) * basis).orthonormalized()
	_update_supersonic(dt)
	_update_visual_spin(dt, speed)
	set_kart_jump_time(jump_time + dt if jumping else 0.0)
	pos.y = floor_y + kart_height
	last_controls = c


func step(c: CarControls, dt: float) -> void:
	c.clamp_fix()
	if port:
		_near_box = PortLayout.nearby(pos)
	_force = Vector3.ZERO
	_ang_accel = Vector3.ZERO

	# 1. updateVehicleFirst
	for i in NUM_WHEELS:
		_raycast_wheel(i, dt)
	_calc_friction_impulses()

	num_wheels_contact = 0
	for i in NUM_WHEELS:
		if w_contact[i]:
			num_wheels_contact += 1
	is_on_ground = num_wheels_contact >= 3
	_update_flip_heading()

	var forward_speed := vel.dot(forward())
	var jump_pressed := c.jump and not last_controls.jump

	# 2. rodas
	_update_wheels(c, dt, num_wheels_contact, forward_speed)

	# 3. ar, pulo, flip
	if num_wheels_contact < 3:
		_update_air_torque(c, num_wheels_contact == 0)
	else:
		is_flipping = false
	_update_jump(c, dt, jump_pressed)
	_update_auto_flip(dt, jump_pressed)
	_update_double_jump_or_flip(c, dt, jump_pressed)

	# 4. auto-endireitar (com acelerador e contato parcial)
	if c.throttle != 0.0 and ((num_wheels_contact > 0 and num_wheels_contact < 4) or world_contact):
		_update_auto_roll(num_wheels_contact)
	world_contact = false

	# 5. updateVehicleSecond
	_update_suspension(dt)
	_apply_friction_impulses(dt)
	_update_boost(c, dt)

	# Integração das velocidades (forças + gravidade)
	vel += (_force / RL.CAR_MASS + Vector3(0.0, RL.GRAVITY, 0.0)) * dt
	ang_vel += _ang_accel * dt

	_solve_world_contacts()

	# Limites do RL
	if vel.length_squared() > RL.CAR_MAX_SPEED * RL.CAR_MAX_SPEED:
		vel = vel.normalized() * RL.CAR_MAX_SPEED
	if ang_vel.length_squared() > RL.CAR_MAX_ANG_SPEED * RL.CAR_MAX_ANG_SPEED:
		ang_vel = ang_vel.normalized() * RL.CAR_MAX_ANG_SPEED

	# Integração da posição e rotação
	pos += vel * dt
	var w := ang_vel.length()
	if w > 1e-7:
		basis = (Basis(ang_vel / w, w * dt) * basis).orthonormalized()
	_depenetrate()

	_update_supersonic(dt)
	_update_visual_spin(dt, forward_speed)
	last_controls = c.copy()


# ---------------------------------------------------------------- Rodas
func _raycast_wheel(i: int, dt: float) -> void:
	var front := i < 2
	var radius := RL.WHEEL_RADIUS_FRONT if front else RL.WHEEL_RADIUS_BACK
	var rest := RL.SUSPENSION_REST_FRONT if front else RL.SUSPENSION_REST_BACK
	var travel := RL.SUSPENSION_TRAVEL
	var up := basis.y
	var hp: Vector3 = pos + basis * (RL.WHEEL_OFFSETS[i] as Vector3)
	w_hardpoint[i] = hp
	# Eixo da roda com o ângulo de direção (direita positiva = gira para a direita)
	w_axle[i] = Basis(up, -w_steer[i]) * basis.x

	var dir := -up
	var ray_len := rest + travel + radius - RL.SUSPENSION_SUBTRACTION
	var t := ArenaSDF.raycast(hp, dir, ray_len, port, _near_box)
	if t < 0.0:
		w_contact[i] = false
		w_susp_len[i] = rest + travel
		w_susp_rel_vel[i] = 0.0
		w_normal[i] = up
		w_clipped_inv[i] = 1.0
		w_extra_pushback[i] = 0.0
		return

	var cp := hp + dir * t
	var n := ArenaSDF.normal(cp, port, _near_box)
	w_contact[i] = true
	w_contact_point[i] = cp
	w_normal[i] = n
	var trace_len := (hp - cp).dot(up)
	w_susp_len[i] = clampf(trace_len - radius, rest - travel, rest + travel)

	var denom := n.dot(up)
	var rel := cp - pos
	var v_at := vel + ang_vel.cross(rel)
	var proj_vel := n.dot(v_at)
	if denom > 0.1:
		w_susp_rel_vel[i] = proj_vel / denom
		w_clipped_inv[i] = 1.0 / denom
	else:
		w_susp_rel_vel[i] = 0.0
		w_clipped_inv[i] = 10.0

	# Empurrão extra quando a suspensão "bate no fim" (resolveSingleCollision da Bullet)
	w_extra_pushback[i] = 0.0
	var thresh := rest + radius - RL.SUSPENSION_SUBTRACTION
	if trace_len < thresh:
		var delta := trace_len - thresh
		var pos_err := RL.SOLVER_ERP * -delta / dt
		var vel_err := -proj_vel
		var ni := (pos_err + vel_err) / _impulse_denom(rel, n)
		w_extra_pushback[i] = maxf(ni, 0.0) / NUM_WHEELS


func _calc_friction_impulses() -> void:
	var friction_scale := RL.CAR_MASS / 3.0
	for i in NUM_WHEELS:
		if not w_contact[i]:
			w_impulse[i] = Vector3.ZERO
			continue
		var n := w_normal[i]
		var axle := w_axle[i]
		axle = (axle - n * axle.dot(n)).normalized()
		var fwd := n.cross(axle).normalized()
		var cp := w_contact_point[i]
		var rel := cp - pos
		var v_at := vel + ang_vel.cross(rel)

		# Atrito lateral (resolveSingleBilateral da Bullet)
		var side_impulse := -RL.BILATERAL_CONTACT_DAMPING * axle.dot(v_at) / _impulse_denom(rel, axle)

		var rolling := 0.0
		if w_engine[i] == 0.0:
			if w_brake[i] != 0.0:
				var rv := v_at.dot(fwd)
				rolling = clampf(-rv * RL.ROLLING_FRICTION_SCALE_MAGIC, -w_brake[i], w_brake[i])
		else:
			rolling = w_engine[i] / friction_scale

		var total := fwd * rolling * w_long_friction[i] + axle * side_impulse * w_lat_friction[i]
		w_impulse[i] = total * friction_scale


func _update_wheels(c: CarControls, dt: float, num_contact: int, forward_speed: float, kart := false) -> void:
	var abs_speed := absf(forward_speed)

	# Powerslide analógico
	if c.handbrake:
		handbrake_val += RL.POWERSLIDE_RISE_RATE * dt
	else:
		handbrake_val -= RL.POWERSLIDE_FALL_RATE * dt
	handbrake_val = clampf(handbrake_val, 0.0, 1.0)

	var real_throttle := c.throttle
	var real_brake := 0.0
	if c.boost and boost > 0.0:
		real_throttle = 1.0

	# Acelerador / freio
	var drive_scale := RL.curve(RL.DRIVE_SPEED_TORQUE_CURVE, abs_speed)
	if kart:
		drive_scale = .70 * RL.curve(RL.DRIVE_SPEED_TORQUE_CURVE, abs_speed * (14.1 / KART_CRUISE))
	var engine_throttle := real_throttle
	if not c.handbrake:
		if absf(real_throttle) >= RL.THROTTLE_DEADZONE:
			if abs_speed > RL.STOPPING_FORWARD_VEL and signf(real_throttle) != signf(forward_speed):
				real_brake = 1.0
				if abs_speed > RL.BRAKING_NO_THROTTLE_SPEED_THRESH:
					engine_throttle = 0.0
		else:
			engine_throttle = 0.0
			real_brake = 1.0 if abs_speed < RL.STOPPING_FORWARD_VEL else RL.COASTING_BRAKE_FACTOR
	if num_contact < 3:
		drive_scale /= 4.0
	var engine_force := engine_throttle * RL.THROTTLE_FORCE * drive_scale
	var brake_force := real_brake * RL.BRAKE_FORCE
	for i in NUM_WHEELS:
		w_engine[i] = engine_force
		w_brake[i] = brake_force

	# Direção
	var steer_angle := RL.curve(RL.STEER_ANGLE_CURVE, abs_speed)
	if handbrake_val > 0.0:
		steer_angle += (RL.curve(RL.POWERSLIDE_STEER_ANGLE_CURVE, abs_speed) - steer_angle) * handbrake_val
	steer_angle *= c.steer
	w_steer[0] = steer_angle
	w_steer[1] = steer_angle

	# Coeficientes de atrito
	var any_contact := false
	var up_sum := Vector3.ZERO
	for i in NUM_WHEELS:
		if not w_contact[i]:
			continue
		any_contact = true
		up_sum += w_normal[i]
		var n := w_normal[i]
		var lat_dir := w_axle[i]
		var long_dir := lat_dir.cross(n)
		var cross_vec := ang_vel.cross(w_hardpoint[i] - pos) + vel
		var base_friction := absf(cross_vec.dot(lat_dir))
		var slip := 0.0
		if base_friction > RL.LAT_SLIP_MIN_SPEED:
			slip = base_friction / (absf(cross_vec.dot(long_dir)) + base_friction)
		var lat := RL.curve(RL.LAT_FRICTION_CURVE, slip)
		var lon := 1.0
		if handbrake_val > 0.0:
			lat *= (RL.curve(RL.HANDBRAKE_LAT_FRICTION_CURVE, slip) - 1.0) * handbrake_val + 1.0
			lon *= (RL.curve(RL.HANDBRAKE_LONG_FRICTION_CURVE, slip) - 1.0) * handbrake_val + 1.0
		if real_throttle == 0.0:
			var ns := RL.curve(RL.NON_STICKY_FRICTION_CURVE, n.y)
			lat *= ns
			lon *= ns
		if marsh:
			var mud := Mud.amount(w_contact_point[i])
			# Menos aderência traseira para deslizar em curva, sem impulso artificial.
			lat *= 1.0 - mud * (.62 if i < 2 else .88)
			lon *= 1.0 - .21 * mud
		w_lat_friction[i] = lat
		w_long_friction[i] = lon

	# Força que gruda o carro na superfície (chão, parede, teto)
	if any_contact:
		var up_dir := up_sum.normalized()
		var full_stick := real_throttle != 0.0 or abs_speed > RL.STOPPING_FORWARD_VEL
		var sticky := RL.STICKY_FORCE_BASE
		if full_stick:
			sticky += 1.0 - absf(up_dir.y)
		_force += up_dir * sticky * RL.GRAVITY * RL.CAR_MASS


func _upwards_dir_from_wheels() -> Vector3:
	var s := Vector3.ZERO
	for i in NUM_WHEELS:
		if w_contact[i]:
			s += w_normal[i]
	if s.length_squared() < 1e-9:
		return basis.y
	return s.normalized()


func _update_suspension(dt: float) -> void:
	for i in NUM_WHEELS:
		if not w_contact[i]:
			continue
		var front := i < 2
		var rest := RL.SUSPENSION_REST_FRONT if front else RL.SUSPENSION_REST_BACK
		var scale := RL.SUSPENSION_FORCE_SCALE_FRONT if front else RL.SUSPENSION_FORCE_SCALE_BACK
		var force := (rest - w_susp_len[i]) * RL.SUSPENSION_STIFFNESS * w_clipped_inv[i]
		var damp := RL.WHEELS_DAMPING_COMPRESSION if w_susp_rel_vel[i] < 0.0 else RL.WHEELS_DAMPING_RELAXATION
		var f := (force - damp * w_susp_rel_vel[i]) * scale
		if f <= 0.0:
			continue  # o RL nunca puxa o carro para baixo pela suspensão
		var j := w_normal[i] * (f * dt + w_extra_pushback[i])
		apply_impulse(j, w_contact_point[i] - pos)


func _apply_friction_impulses(dt: float) -> void:
	var up := basis.y
	for i in NUM_WHEELS:
		if w_impulse[i] == Vector3.ZERO:
			continue
		var off := w_contact_point[i] - pos
		var rel := off - up * up.dot(off)  # aplicado na altura do centro de massa
		apply_impulse(w_impulse[i] * dt, rel)


# ---------------------------------------------------------------- Ar / pulo / flip / boost
# Eixos físicos no referencial da Godot (sinal positivo = convenção do RL):
#   pitch +1 = nariz para cima  -> rotação positiva em torno de +X (direita)
#   yaw   +1 = vira à direita   -> rotação positiva em torno de -Y
#   roll  +1 = gira à direita   -> rotação positiva em torno da frente (-Z)
func _update_air_torque(c: CarControls, update_air_control: bool) -> void:
	var pitch_axis := basis.x
	var yaw_axis := -basis.y
	var roll_axis := forward()

	var do_air_control := false
	if is_flipping:
		is_flipping = has_flipped and flip_time < RL.FLIP_TORQUE_TIME

	if is_flipping:
		if flip_rel_torque != Vector2.ZERO:
			# Cancelamento do flip: puxar o pitch para o lado oposto reduz o giro
			var pitch_scale := 1.0
			if flip_rel_torque.y != 0.0 and c.pitch != 0.0:
				if signf(flip_rel_torque.y) == signf(c.pitch):
					pitch_scale = 1.0 - minf(absf(c.pitch), 1.0)
					do_air_control = true
			# flip_rel_torque.y > 0 = flip para frente = nariz para baixo
			_ang_accel += pitch_axis * (-flip_rel_torque.y * pitch_scale * RL.FLIP_TORQUE_Y)
			_ang_accel += roll_axis * (flip_rel_torque.x * RL.FLIP_TORQUE_X)
		else:
			do_air_control = true  # "stall": flip sem direção libera o controle no ar
	else:
		do_air_control = true

	do_air_control = do_air_control and not is_auto_flipping and update_air_control
	if do_air_control:
		var pitch_torque_scale := 1.0
		var torque := Vector3.ZERO
		if c.pitch != 0.0 or c.yaw != 0.0 or c.roll != 0.0:
			if is_flipping:
				pitch_torque_scale = 0.0
			elif has_flipped and flip_time < RL.FLIP_TORQUE_TIME + RL.FLIP_PITCHLOCK_EXTRA_TIME:
				pitch_torque_scale = 0.0
			torque = pitch_axis * (c.pitch * pitch_torque_scale * RL.CAR_AIR_CONTROL_TORQUE.x) \
				+ yaw_axis * (c.yaw * RL.CAR_AIR_CONTROL_TORQUE.y) \
				+ roll_axis * (c.roll * RL.CAR_AIR_CONTROL_TORQUE.z)
		var damp_pitch := pitch_axis.dot(ang_vel) * RL.CAR_AIR_CONTROL_DAMPING.x * (1.0 - absf(c.pitch * pitch_torque_scale))
		var damp_yaw := yaw_axis.dot(ang_vel) * RL.CAR_AIR_CONTROL_DAMPING.y * (1.0 - absf(c.yaw))
		var damp_roll := roll_axis.dot(ang_vel) * RL.CAR_AIR_CONTROL_DAMPING.z
		var damping := pitch_axis * damp_pitch + yaw_axis * damp_yaw + roll_axis * damp_roll
		_ang_accel += (torque - damping) * RL.CAR_TORQUE_SCALE

	if c.throttle != 0.0:
		_force += forward() * c.throttle * RL.THROTTLE_AIR_ACCEL * RL.CAR_MASS


func _update_jump(c: CarControls, dt: float, jump_pressed: bool) -> void:
	if is_on_ground and not is_jumping:
		if has_jumped and jump_time < RL.JUMP_MIN_TIME + RL.JUMP_RESET_TIME_PAD:
			pass  # ainda saindo do chão
		else:
			has_jumped = false
			jump_time = 0.0

	if is_jumping:
		is_jumping = jump_time < RL.JUMP_MIN_TIME or (c.jump and jump_time < RL.JUMP_MAX_TIME)
	elif is_on_ground and jump_pressed:
		is_jumping = true
		jump_time = 0.0
		vel += basis.y * RL.JUMP_IMMEDIATE_FORCE

	if is_jumping:
		has_jumped = true
		var accel := RL.JUMP_ACCEL
		if jump_time < RL.JUMP_MIN_TIME:
			accel *= RL.JUMP_PRE_MIN_ACCEL_SCALE
		_force += basis.y * accel * RL.CAR_MASS

	if is_jumping or has_jumped:
		jump_time += dt


func _update_double_jump_or_flip(c: CarControls, dt: float, jump_pressed: bool) -> void:
	var tick_scale := dt / RL.DT
	if is_on_ground:
		has_double_jumped = false
		has_flipped = false
		air_time = 0.0
		air_time_since_jump = 0.0
		flip_time = 0.0
	else:
		air_time += dt
		if has_jumped and not is_jumping:
			air_time_since_jump += dt
		else:
			air_time_since_jump = 0.0

		if jump_pressed and air_time_since_jump < RL.DOUBLEJUMP_MAX_DELAY:
			var input_mag := absf(c.yaw) + absf(c.pitch) + absf(c.roll)
			var is_flip_input := input_mag >= RL.DODGE_DEADZONE
			var can_use := not has_double_jumped and not has_flipped
			if is_auto_flipping:
				can_use = false
			if can_use:
				if is_flip_input:
					flip_time = 0.0
					has_flipped = true
					is_flipping = true
					# x = frente (pitch para baixo), y = lado (direita)
					var dodge := Vector2(-c.pitch, c.yaw + c.roll)
					if absf(c.yaw + c.roll) < 0.1 and absf(c.pitch) < 0.1:
						dodge = Vector2.ZERO
					else:
						dodge = dodge.normalized()
					flip_rel_torque = Vector2(dodge.y / tick_scale, dodge.x / tick_scale)
					if absf(dodge.x) < 0.1:
						dodge.x = 0.0
					if absf(dodge.y) < 0.1:
						dodge.y = 0.0
					if dodge.length_squared() > 1e-8:
						var forward_speed := vel.dot(_flip_heading)
						var forward_ratio := absf(forward_speed) / RL.CAR_MAX_SPEED
						var backwards: bool
						if absf(forward_speed) < 100.0 * RL.UU:
							backwards = dodge.x < 0.0
						else:
							backwards = (dodge.x >= 0.0) != (forward_speed >= 0.0)
						var iv := dodge * RL.FLIP_INITIAL_VEL_SCALE
						var max_x := RL.FLIP_BACKWARD_IMPULSE_MAX_SPEED_SCALE if backwards else RL.FLIP_FORWARD_IMPULSE_MAX_SPEED_SCALE
						iv.x *= (max_x - 1.0) * forward_ratio + 1.0
						iv.y *= (RL.FLIP_SIDE_IMPULSE_MAX_SPEED_SCALE - 1.0) * forward_ratio + 1.0
						if backwards:
							iv.x *= RL.FLIP_BACKWARD_IMPULSE_SCALE_X
						var right := _flip_heading.cross(Vector3.UP)
						vel += _flip_heading * iv.x + right * iv.y
				else:
					vel += basis.y * RL.JUMP_IMMEDIATE_FORCE
					has_double_jumped = true

	if is_flipping:
		flip_time += dt
		if flip_time <= RL.FLIP_TORQUE_TIME:
			if flip_time >= RL.FLIP_Z_DAMP_START and (vel.y < 0.0 or flip_time < RL.FLIP_Z_DAMP_END):
				vel.y *= pow(1.0 - RL.FLIP_Z_DAMP_120, tick_scale)
	elif has_flipped:
		flip_time += dt


func _update_auto_flip(dt: float, jump_pressed: bool) -> void:
	if jump_pressed and world_contact and world_contact_normal.y > RL.CAR_AUTOFLIP_NORMZ_THRESH:
		var roll := atan2(-basis.x.y, basis.y.y)
		var abs_roll := absf(roll)
		if abs_roll > RL.CAR_AUTOFLIP_ROLL_THRESH:
			auto_flip_timer = RL.CAR_AUTOFLIP_TIME * (abs_roll / PI)
			# Gira pelo caminho mais curto até ficar de rodas para baixo
			auto_flip_torque_scale = -1.0 if roll > 0.0 else 1.0
			is_auto_flipping = true
			vel += -basis.y * RL.CAR_AUTOFLIP_IMPULSE
	if is_auto_flipping:
		if auto_flip_timer <= 0.0:
			is_auto_flipping = false
			auto_flip_timer = 0.0
		else:
			ang_vel += forward() * RL.CAR_AUTOFLIP_TORQUE * auto_flip_torque_scale * dt
			auto_flip_timer -= dt


func _update_boost(c: CarControls, dt: float) -> void:
	var has_boost := boost > 0.0
	if has_boost:
		if is_boosting:
			is_boosting = c.boost or boosting_time < RL.BOOST_MIN_TIME
		else:
			is_boosting = c.boost
	else:
		is_boosting = false

	if is_boosting:
		boosting_time += dt
	else:
		boosting_time = 0.0

	if is_boosting:
		if not infinite_boost:
			boost = maxf(boost - RL.BOOST_USED_PER_SECOND * dt, 0.0)
		var accel := RL.BOOST_ACCEL_GROUND if is_on_ground else RL.BOOST_ACCEL_AIR
		_force += forward() * accel * RL.CAR_MASS
		time_since_boosted = 0.0
	else:
		time_since_boosted += dt
	boost = minf(boost, RL.BOOST_MAX)


# ---------------------------------------------------------------- Auto-endireitar
func _update_auto_roll(num_contact: int) -> void:
	var ground_up := _upwards_dir_from_wheels() if num_contact > 0 else world_contact_normal
	var ground_down := -ground_up
	var fwd := forward()
	var right := basis.x
	var cross_right := fwd.cross(ground_up)
	var cross_forward := ground_up.cross(cross_right)
	var right_factor := 1.0 - clampf(right.dot(cross_right), 0.0, 1.0)
	var forward_factor := 1.0 - clampf(fwd.dot(cross_forward), 0.0, 1.0)
	# Lado direito levantado -> gira para a direita. Nariz levantado -> abaixa o nariz.
	var torque_right := fwd * (1.0 if right.dot(ground_up) >= 0.0 else -1.0) * right_factor
	var torque_forward := right * (-1.0 if fwd.dot(ground_up) >= 0.0 else 1.0) * forward_factor
	_force += ground_down * RL.CAR_AUTOROLL_FORCE * RL.CAR_MASS
	_ang_accel += (torque_right + torque_forward) * RL.CAR_AUTOROLL_TORQUE


# ---------------------------------------------------------------- Hitbox x arena
## A caixa inteira cabe na faixa vertical da parte plana da arena?
## O raio cobre qualquer rotação no plano XZ, inclusive nos cantos arredondados.
## Na vertical usamos a projeção exata da caixa para também testar o carro no chão.
func _clear_of_arena() -> bool:
	const MARGIN := 0.001
	const HALF := RL.HITBOX_SIZE * 0.5
	var center := pos + basis * RL.HITBOX_OFFSET
	var extent_y := Vector3(basis.x.y, basis.y.y, basis.z.y).abs().dot(HALF) + MARGIN
	if center.y <= extent_y or center.y >= RL.ARENA_HEIGHT - extent_y:
		return false
	if _near_box >= 0 and PortLayout.clearance(center, _near_box) <= HALF.length() + MARGIN:
		return false
	return ArenaSDF.inside_flat_area(center, HALF.length() + MARGIN, port)


func _solve_world_contacts() -> void:
	if _clear_of_arena():
		return
	var pts := PackedVector3Array()
	var nrm := PackedVector3Array()
	for lp in _hit_points:
		var wp := pos + basis * lp
		if ArenaSDF.dist(wp, port, _near_box) < 0.0:
			pts.append(wp)
			nrm.append(ArenaSDF.normal(wp, port, _near_box))
	if pts.is_empty():
		return
	world_contact = true
	var nsum := Vector3.ZERO
	for n in nrm:
		nsum += n
	world_contact_normal = nsum.normalized() if nsum.length_squared() > 1e-9 else Vector3.UP

	for it in 6:
		for k in pts.size():
			var r := pts[k] - pos
			var n := nrm[k]
			var vn := (vel + ang_vel.cross(r)).dot(n)
			if vn >= 0.0:
				continue
			var e := RL.CARWORLD_RESTITUTION if (it == 0 and vn < -1.0) else 0.0
			var jn := -(1.0 + e) * vn / _impulse_denom(r, n)
			apply_impulse(n * jn, r)
			var v := vel + ang_vel.cross(r)
			var vt := v - n * v.dot(n)
			var vtl := vt.length()
			if vtl > 1e-4:
				var t := vt / vtl
				var jt := minf(vtl / _impulse_denom(r, t), RL.CARWORLD_FRICTION * jn)
				apply_impulse(-t * jt, r)


func _depenetrate() -> void:
	if _clear_of_arena():
		return
	for it in 4:
		var deepest := 0.0
		var dn := Vector3.UP
		for lp in _hit_points:
			var wp := pos + basis * lp
			var d := ArenaSDF.dist(wp, port, _near_box)
			if d < deepest:
				deepest = d
				dn = ArenaSDF.normal(wp, port, _near_box)
		if deepest > -0.0005:
			return
		pos += dn * -deepest


# ---------------------------------------------------------------- Diversos
func _update_supersonic(dt: float) -> void:
	var sp2 := vel.length_squared()
	if is_supersonic and supersonic_time < RL.SUPERSONIC_MAINTAIN_MAX_TIME:
		is_supersonic = sp2 >= RL.SUPERSONIC_MAINTAIN_MIN_SPEED * RL.SUPERSONIC_MAINTAIN_MIN_SPEED
	else:
		is_supersonic = sp2 >= RL.SUPERSONIC_START_SPEED * RL.SUPERSONIC_START_SPEED
	if is_supersonic:
		supersonic_time += dt
	else:
		supersonic_time = 0.0


func _update_visual_spin(dt: float, forward_speed: float) -> void:
	for i in NUM_WHEELS:
		var radius := RL.WHEEL_RADIUS_FRONT if i < 2 else RL.WHEEL_RADIUS_BACK
		w_spin[i] = fmod(w_spin[i] + forward_speed / radius * dt, TAU)


# ---------------------------------------------------------------- Rede (estado completo)
const STATE_SIZE := 76
# Bits livres de flags: presença no bit 14 e rumo em 16..31. O tamanho
# do pacote não muda e versões anteriores ignoram esses bits.
const HAS_FLIP_HEADING := 1 << 14
const HEADING_STEPS := 65536


## Escreve todo o estado necessário para continuar a simulação em outra máquina.
func write_state(buf: StreamPeerBuffer) -> void:
	var q := basis.get_rotation_quaternion()
	for v in [pos.x, pos.y, pos.z, q.x, q.y, q.z, q.w, vel.x, vel.y, vel.z, ang_vel.x, ang_vel.y, ang_vel.z,
			boost, handbrake_val, supersonic_time, jump_time, flip_time, flip_rel_torque.x, flip_rel_torque.y,
			air_time, air_time_since_jump, auto_flip_timer, auto_flip_torque_scale, boosting_time,
			time_since_boosted, demo_respawn_timer, car_contact_cooldown,
			world_contact_normal.x, world_contact_normal.y, world_contact_normal.z,
			last_controls.throttle, last_controls.steer, last_controls.pitch, last_controls.yaw, last_controls.roll]:
		buf.put_float(v)
	for i in NUM_WHEELS:
		buf.put_float(w_steer[i])
		buf.put_float(w_engine[i])
		buf.put_float(w_brake[i])
		buf.put_float(w_lat_friction[i])
		buf.put_float(w_long_friction[i])
		buf.put_float(w_spin[i])
	var flags := 0
	var bits := [is_supersonic, is_on_ground, is_jumping, has_jumped, has_double_jumped, has_flipped,
		is_flipping, is_auto_flipping, is_boosting, is_demoed, world_contact,
		last_controls.jump, last_controls.boost, last_controls.handbrake]
	for b in bits.size():
		if bits[b]:
			flags |= 1 << b
	var angle := atan2(_flip_heading.x, -_flip_heading.z)
	var heading := roundi(angle * HEADING_STEPS / TAU) & 0xffff
	flags |= HAS_FLIP_HEADING | (heading << 16)
	buf.put_u32(flags)
	buf.put_u8(num_wheels_contact)
	for i in NUM_WHEELS:
		buf.put_u8(1 if w_contact[i] else 0)


func read_state(buf: StreamPeerBuffer) -> void:
	var f := []
	for i in 36:
		f.append(buf.get_float())
	pos = Vector3(f[0], f[1], f[2])
	basis = Basis(Quaternion(f[3], f[4], f[5], f[6]).normalized())
	vel = Vector3(f[7], f[8], f[9])
	ang_vel = Vector3(f[10], f[11], f[12])
	boost = f[13]
	handbrake_val = f[14]
	supersonic_time = f[15]
	jump_time = f[16]
	flip_time = f[17]
	flip_rel_torque = Vector2(f[18], f[19])
	air_time = f[20]
	air_time_since_jump = f[21]
	auto_flip_timer = f[22]
	auto_flip_torque_scale = f[23]
	boosting_time = f[24]
	time_since_boosted = f[25]
	demo_respawn_timer = f[26]
	car_contact_cooldown = f[27]
	world_contact_normal = Vector3(f[28], f[29], f[30])
	last_controls = CarControls.new()
	last_controls.throttle = f[31]
	last_controls.steer = f[32]
	last_controls.pitch = f[33]
	last_controls.yaw = f[34]
	last_controls.roll = f[35]
	for i in NUM_WHEELS:
		w_steer[i] = buf.get_float()
		w_engine[i] = buf.get_float()
		w_brake[i] = buf.get_float()
		w_lat_friction[i] = buf.get_float()
		w_long_friction[i] = buf.get_float()
		w_spin[i] = buf.get_float()
	var flags := buf.get_u32()
	if flags & HAS_FLIP_HEADING:
		var angle := (flags >> 16) * TAU / HEADING_STEPS
		_flip_heading = Vector3(sin(angle), 0.0, -cos(angle))
	else:
		_reset_flip_heading()
	is_supersonic = flags & (1 << 0) != 0
	is_on_ground = flags & (1 << 1) != 0
	is_jumping = flags & (1 << 2) != 0
	has_jumped = flags & (1 << 3) != 0
	has_double_jumped = flags & (1 << 4) != 0
	has_flipped = flags & (1 << 5) != 0
	is_flipping = flags & (1 << 6) != 0
	is_auto_flipping = flags & (1 << 7) != 0
	is_boosting = flags & (1 << 8) != 0
	is_demoed = flags & (1 << 9) != 0
	world_contact = flags & (1 << 10) != 0
	last_controls.jump = flags & (1 << 11) != 0
	last_controls.boost = flags & (1 << 12) != 0
	last_controls.handbrake = flags & (1 << 13) != 0
	num_wheels_contact = buf.get_u8()
	for i in NUM_WHEELS:
		w_contact[i] = buf.get_u8() != 0


func copy_state_from(other: CarPhysics) -> void:
	port = other.port
	marsh = other.marsh
	var buf := StreamPeerBuffer.new()
	other.write_state(buf)
	buf.seek(0)
	read_state(buf)
