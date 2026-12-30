class_name RL
## Todas as constantes de física do jogo, num lugar só.
##
## Fonte principal: RocketSim (github.com/ZealanL/RocketSim), arquivos RLConst.h,
## CarConfig.cpp, Car.cpp e btVehicleRL.cpp, além do wiki "Useful Game Values" do RLBot.
##
## Unidades: o Rocket League usa Unreal Units (1 uu = 1 cm). Aqui tudo é em METROS.
## Cada constante mostra o valor original em uu no comentário.
##
## Sistema de coordenadas (Godot): +Y é para cima. O campo é comprido no eixo Z.
## Conversão RL -> Godot:  godot = (rl.x, rl.z, -rl.y) * 0.01
## O gol azul fica em +Z (RL y = -5120) e o gol laranja em -Z (RL y = +5120).
## No carro: frente = -Z local, direita = +X local, cima = +Y local.
##
## Massa: o RL roda sobre a Bullet Physics, e várias fórmulas do RocketSim dependem do
## número 180 (massa do carro em "unidades Bullet"). Por isso a massa fica em 180 e as
## fórmulas foram convertidas de forma que o resultado em m/s seja idêntico.

const UU := 0.01                      # 1 uu = 1 cm = 0.01 m
const TICK_RATE := 120                # o RL simula a 120 Hz
const DT := 1.0 / 120.0

# ---------------------------------------------------------------- Mundo
const GRAVITY := -650.0 * UU          # GRAVITY_Z = -650 uu/s²

# ---------------------------------------------------------------- Arena (soccar)
# A arena é original. As medidas seguem as do RL; os raios de curva são aproximados.
const ARENA_HALF_X := 4096.0 * UU     # ARENA_EXTENT_X = 4096 uu (meia largura)
const ARENA_HALF_Z := 5120.0 * UU     # ARENA_EXTENT_Y = 5120 uu (meio comprimento, sem o gol)
const ARENA_HEIGHT := 2044.0 * UU     # teto em 2044 uu (RLBot); RocketSim usa 2048 para o limite
const ARENA_CORNER_RADIUS := 1536.0 * UU  # aprox. dos cantos do RL (chanfro de ~1152 uu nas laterais)
const ARENA_FILLET := 256.0 * UU      # raio da rampa curva chão/parede e parede/teto (aprox.)
const GOAL_HALF_WIDTH := 892.755 * UU # meia largura do gol: 892.755 uu
const GOAL_HEIGHT := 642.775 * UU     # altura do gol: 642.775 uu
const GOAL_DEPTH := 880.0 * UU        # profundidade do gol: 880 uu
const GOAL_FILLET := 200.0 * UU       # raio das curvas dentro do gol (aprox.)
const GOAL_SCORE_Z := 5124.25 * UU    # SOCCAR_GOAL_SCORE_BASE_THRESHOLD_Y = 5124.25 uu (+ raio da bola)

const ARENA_FRICTION := 0.6           # ARENA_COLLISION_BASE_FRICTION
const ARENA_RESTITUTION := 0.3        # ARENA_COLLISION_BASE_RESTITUTION

# ---------------------------------------------------------------- Carro: geral
const CAR_MASS := 180.0               # CAR_MASS_BT = 180
const CAR_MAX_SPEED := 2300.0 * UU    # CAR_MAX_SPEED = 2300 uu/s
const CAR_MAX_ANG_SPEED := 5.5        # CAR_MAX_ANG_SPEED = 5.5 rad/s
const SUPERSONIC_START_SPEED := 2200.0 * UU          # 2200 uu/s
const SUPERSONIC_MAINTAIN_MIN_SPEED := 2100.0 * UU   # 2200 - 100 uu/s
const SUPERSONIC_MAINTAIN_MAX_TIME := 1.0            # s
const CAR_SPAWN_REST_Z := 17.0 * UU   # CAR_SPAWN_REST_Z = 17 uu (altura da origem do carro parado)
const CAR_RESPAWN_Z := 36.0 * UU      # CAR_RESPAWN_Z = 36 uu

const CARWORLD_FRICTION := 0.3        # CARWORLD_COLLISION_FRICTION
const CARWORLD_RESTITUTION := 0.3     # CARWORLD_COLLISION_RESTITUTION

# ---------------------------------------------------------------- Hitbox Octane
# CarConfig.cpp, índice 0 (OCTANE). Em uu no RL: tamanho (120.507, 86.6994, 38.6591),
# offset (13.8757, 0, 20.755) com X para frente e Z para cima.
const HITBOX_SIZE := Vector3(86.6994, 38.6591, 120.507) * UU     # (largura, altura, comprimento)
const HITBOX_OFFSET := Vector3(0.0, 20.755, -13.8757) * UU       # relativo ao centro de massa

# ---------------------------------------------------------------- Rodas / suspensão (Octane)
# Pontos de fixação (uu no RL): frente (51.25, ±25.90, 20.755), trás (-33.75, ±29.50, 20.755)
# Ordem: 0 = frente esq., 1 = frente dir., 2 = trás esq., 3 = trás dir.
const WHEEL_OFFSETS := [
	Vector3(-25.90, 20.755, -51.25) * UU,
	Vector3( 25.90, 20.755, -51.25) * UU,
	Vector3(-29.50, 20.755,  33.75) * UU,
	Vector3( 29.50, 20.755,  33.75) * UU,
]
const WHEEL_RADIUS_FRONT := 12.5 * UU          # FRONT_WHEEL_RADS = 12.50 uu
const WHEEL_RADIUS_BACK := 15.0 * UU           # BACK_WHEEL_RADS = 15.00 uu
const MAX_SUSPENSION_TRAVEL := 12.0            # MAX_SUSPENSION_TRAVEL = 12 (uu, e "cm" na Bullet)
# A RocketSim subtrai MAX_SUSPENSION_TRAVEL do comprimento de repouso:
const SUSPENSION_REST_FRONT := (38.755 - MAX_SUSPENSION_TRAVEL) * UU  # FRONT_WHEEL_SUS_REST = 38.755 uu
const SUSPENSION_REST_BACK := (37.055 - MAX_SUSPENSION_TRAVEL) * UU   # BACK_WHEEL_SUS_REST = 37.055 uu
# Curso da suspensão: m_maxSuspensionTravelCm = 12 -> 0.12 unidades Bullet = 6 uu
const SUSPENSION_TRAVEL := 6.0 * UU
const SUSPENSION_SUBTRACTION := 2.5 * UU       # SUSPENSION_SUBTRACTION = 0.05 BT = 2.5 uu
# Rigidez e amortecimento ficam com o mesmo número em metros (a conversão se cancela com massa 180).
const SUSPENSION_STIFFNESS := 500.0            # SUSPENSION_STIFFNESS = 500
const WHEELS_DAMPING_COMPRESSION := 25.0       # WHEELS_DAMPING_COMPRESSION = 25
const WHEELS_DAMPING_RELAXATION := 40.0        # WHEELS_DAMPING_RELAXATION = 40
const SUSPENSION_FORCE_SCALE_FRONT := 36.0 - 0.25           # 35.75
const SUSPENSION_FORCE_SCALE_BACK := 54.0 + 0.25 + 0.015    # 54.265

# ---------------------------------------------------------------- Motor, freio, direção
# THROTTLE_TORQUE_AMOUNT = CAR_MASS_BT * 400 (massa * uu/s²) -> força por roda
const THROTTLE_FORCE := CAR_MASS * 400.0 * UU            # 720 N por roda -> 16 m/s² com 4 rodas
# BRAKE_TORQUE_AMOUNT = CAR_MASS_BT * (14.25 + 1/3) -> limite do atrito de rolamento por roda
const BRAKE_FORCE := CAR_MASS * (14.25 + 1.0 / 3.0) * UU # freio total = 3500 uu/s²
const ROLLING_FRICTION_SCALE_MAGIC := 113.73963          # btVehicleRL.cpp
const STOPPING_FORWARD_VEL := 25.0 * UU                  # 25 uu/s
const COASTING_BRAKE_FACTOR := 0.15                      # freio ao soltar o acelerador (525 uu/s²)
const BRAKING_NO_THROTTLE_SPEED_THRESH := 0.01 * UU      # 0.01 uu/s
const THROTTLE_DEADZONE := 0.001
const THROTTLE_AIR_ACCEL := 200.0 / 3.0 * UU             # 66.67 uu/s²
const POWERSLIDE_RISE_RATE := 5.0                        # por segundo
const POWERSLIDE_FALL_RATE := 2.0                        # por segundo
const LAT_SLIP_MIN_SPEED := 5.0 * UU                     # "baseFriction > 5" (uu/s) no Car.cpp
const BILATERAL_CONTACT_DAMPING := 0.2                   # Bullet resolveSingleBilateral
const SOLVER_ERP := 0.2                                  # Bullet m_erp padrão

# Curvas: Vector2(entrada, saída). Velocidades em m/s (originais em uu/s * 0.01).
# STEER_ANGLE_FROM_SPEED_CURVE (uu/s -> rad): 0:0.53356, 500:0.31930, 1000:0.18203,
# 1500:0.10570, 1750:0.08507, 3000:0.03454
const STEER_ANGLE_CURVE := [
	Vector2(0.0, 0.53356), Vector2(5.0, 0.31930), Vector2(10.0, 0.18203),
	Vector2(15.0, 0.10570), Vector2(17.5, 0.08507), Vector2(30.0, 0.03454),
]
# POWERSLIDE_STEER_ANGLE_FROM_SPEED_CURVE: 0:0.39235, 2500:0.12610
const POWERSLIDE_STEER_ANGLE_CURVE := [Vector2(0.0, 0.39235), Vector2(25.0, 0.12610)]
# DRIVE_SPEED_TORQUE_FACTOR_CURVE: 0:1.0, 1400:0.1, 1410:0.0
const DRIVE_SPEED_TORQUE_CURVE := [Vector2(0.0, 1.0), Vector2(14.0, 0.1), Vector2(14.1, 0.0)]
# NON_STICKY_FRICTION_FACTOR_CURVE (entrada: componente vertical da normal do contato)
const NON_STICKY_FRICTION_CURVE := [Vector2(0.0, 0.1), Vector2(0.7075, 0.5), Vector2(1.0, 1.0)]
const LAT_FRICTION_CURVE := [Vector2(0.0, 1.0), Vector2(1.0, 0.2)]
const HANDBRAKE_LAT_FRICTION_CURVE := [Vector2(0.0, 0.1)]
const HANDBRAKE_LONG_FRICTION_CURVE := [Vector2(0.0, 0.5), Vector2(1.0, 0.9)]

# Força que gruda o carro na superfície: stickyForceScale = 0.5 (+ 1 - |up.z| ao acelerar/andar)
const STICKY_FORCE_BASE := 0.5

# ---------------------------------------------------------------- Auto-endireitar
const CAR_AUTOROLL_FORCE := 100.0 * UU   # CAR_AUTOROLL_FORCE = 100 uu/s²
const CAR_AUTOROLL_TORQUE := 80.0        # CAR_AUTOROLL_TORQUE = 80 (rad/s² * fator)
const CAR_AUTOFLIP_IMPULSE := 200.0 * UU # CAR_AUTOFLIP_IMPULSE = 200 uu/s
const CAR_AUTOFLIP_TORQUE := 50.0        # rad/s²
const CAR_AUTOFLIP_TIME := 0.4           # s
const CAR_AUTOFLIP_NORMZ_THRESH := 0.70710678  # M_SQRT1_2
const CAR_AUTOFLIP_ROLL_THRESH := 2.8    # rad

# ---------------------------------------------------------------- Pulo / flip / ar (Fase 2)
const JUMP_ACCEL := 4375.0 / 3.0 * UU          # 1458.33 uu/s² enquanto segura
const JUMP_IMMEDIATE_FORCE := 875.0 / 3.0 * UU # 291.67 uu/s de impulso inicial
const JUMP_PRE_MIN_ACCEL_SCALE := 0.62
const JUMP_MIN_TIME := 0.025
const JUMP_RESET_TIME_PAD := 1.0 / 40.0
const JUMP_MAX_TIME := 0.2
const DOUBLEJUMP_MAX_DELAY := 1.25
const DODGE_DEADZONE := 0.5
const FLIP_Z_DAMP_120 := 0.35
const FLIP_Z_DAMP_START := 0.15
const FLIP_Z_DAMP_END := 0.21
const FLIP_TORQUE_TIME := 0.65
const FLIP_PITCHLOCK_EXTRA_TIME := 0.3
# RL/RocketSim = 500 uu/s. Mateus achou o flip fraco (19/12), então está 30% mais forte.
# Para voltar ao valor exato do RL, troque FLIP_STRENGTH para 1.0.
const FLIP_STRENGTH := 1.3
const FLIP_INITIAL_VEL_SCALE := 500.0 * UU * FLIP_STRENGTH
const FLIP_TORQUE_X := 260.0                   # rad/s² (lateral -> roll)
const FLIP_TORQUE_Y := 224.0                   # rad/s² (frente/trás -> pitch)
const FLIP_FORWARD_IMPULSE_MAX_SPEED_SCALE := 1.0
const FLIP_SIDE_IMPULSE_MAX_SPEED_SCALE := 1.9
const FLIP_BACKWARD_IMPULSE_MAX_SPEED_SCALE := 2.5
const FLIP_BACKWARD_IMPULSE_SCALE_X := 16.0 / 15.0
# CAR_AIR_CONTROL_TORQUE (pitch, yaw, roll) = (130, 95, 400); DAMPING = (30, 20, 50)
const CAR_AIR_CONTROL_TORQUE := Vector3(130.0, 95.0, 400.0)
const CAR_AIR_CONTROL_DAMPING := Vector3(30.0, 20.0, 50.0)
const CAR_TORQUE_SCALE := 2.0 * PI / 65536.0 * 1000.0   # 0.09587

# ---------------------------------------------------------------- Boost (Fase 2/4)
const BOOST_MAX := 100.0
const BOOST_USED_PER_SECOND := 100.0 / 3.0
const BOOST_MIN_TIME := 0.1
const BOOST_ACCEL_GROUND := 2975.0 / 3.0 * UU   # 991.67 uu/s²
const BOOST_ACCEL_AIR := 3175.0 / 3.0 * UU      # 1058.33 uu/s²
const BOOST_SPAWN_AMOUNT := 100.0 / 3.0

# ---------------------------------------------------------------- Bola (Fase 3)
const BALL_RADIUS := 91.25 * UU        # BALL_COLLISION_RADIUS_SOCCAR = 91.25 uu
const BALL_REST_Z := 93.15 * UU        # BALL_REST_Z = 93.15 uu
const BALL_MASS := CAR_MASS / 6.0      # BALL_MASS_BT = 30
const BALL_MAX_SPEED := 6000.0 * UU    # 6000 uu/s
const BALL_MAX_ANG_SPEED := 6.0        # rad/s
const BALL_DRAG := 0.03
const BALL_FRICTION := 0.35
const BALL_RESTITUTION := 0.6

# ---------------------------------------------------------------- Contato carro-bola
const CARBALL_FRICTION := 2.0            # CARBALL_COLLISION_FRICTION
const CARBALL_RESTITUTION := 0.0         # CARBALL_COLLISION_RESTITUTION
# Impulso extra (fórmula da Psyonix, replicada no RocketSim):
const BALL_CAR_EXTRA_IMPULSE_Z_SCALE := 0.35
const BALL_CAR_EXTRA_IMPULSE_FORWARD_SCALE := 0.65
const BALL_CAR_EXTRA_IMPULSE_MAXDELTAVEL := 4600.0 * UU   # 4600 uu/s
# BALL_CAR_EXTRA_IMPULSE_FACTOR_CURVE (uu/s -> fator): 0:0.65, 500:0.65, 2300:0.55, 4600:0.30
const BALL_CAR_EXTRA_IMPULSE_CURVE := [Vector2(0.0, 0.65), Vector2(5.0, 0.65), Vector2(23.0, 0.55), Vector2(46.0, 0.30)]

# ---------------------------------------------------------------- Explosão do gol
# Empurrão nos carros quando a bola explode no gol (ajustável: mais forte = SPEED maior)
const GOAL_BLAST_RADIUS := 24.0   # m: carros mais longe que isso não sentem
const GOAL_BLAST_SPEED := 39.0    # m/s de empurrão para um carro colado na bola
const GOAL_BLAST_UP := 0.85       # quanto o empurrão vai para cima (0 = só para os lados)

# ---------------------------------------------------------------- Contato carro-carro, bump, demolição
const CARCAR_FRICTION := 0.09            # CARCAR_COLLISION_FRICTION
const CARCAR_RESTITUTION := 0.1          # CARCAR_COLLISION_RESTITUTION
const BUMP_COOLDOWN_TIME := 0.25         # s
const BUMP_MIN_FORWARD_DIST := 64.5 * UU # 64.5 uu à frente do centro do carro
const DEMO_RESPAWN_TIME := 3.0           # s
# Curvas (uu/s -> uu/s, convertidas): GROUND {0:5/6, 1400:1100, 2200:1530}
const BUMP_VEL_GROUND_CURVE := [Vector2(0.0, 5.0 / 6.0 * UU), Vector2(14.0, 11.0), Vector2(22.0, 15.3)]
const BUMP_VEL_AIR_CURVE := [Vector2(0.0, 5.0 / 6.0 * UU), Vector2(14.0, 13.9), Vector2(22.0, 19.45)]
const BUMP_UPWARD_VEL_CURVE := [Vector2(0.0, 2.0 / 6.0 * UU), Vector2(14.0, 2.78), Vector2(22.0, 4.17)]
# Locais de respawn depois de demolido (time azul; espelha para o laranja), yaw = PI/2
const RESPAWN_SPOTS := [Vector2(-2304.0, -4608.0), Vector2(-2688.0, -4608.0), Vector2(2304.0, -4608.0), Vector2(2688.0, -4608.0)]

# ---------------------------------------------------------------- Pads de boost
const PAD_CYL_HEIGHT := 95.0 * UU        # CYL_HEIGHT
const PAD_CYL_RAD_BIG := 208.0 * UU      # CYL_RAD_BIG
const PAD_CYL_RAD_SMALL := 144.0 * UU    # CYL_RAD_SMALL
const PAD_COOLDOWN_BIG := 10.0           # s
const PAD_COOLDOWN_SMALL := 4.0          # s
const PAD_AMOUNT_BIG := 100.0
const PAD_AMOUNT_SMALL := 12.0
# Posições do RL (uu): x, y. Altura ignorada (todos no chão).
const PADS_BIG := [
	Vector2(-3584, 0), Vector2(3584, 0), Vector2(-3072, 4096), Vector2(3072, 4096),
	Vector2(-3072, -4096), Vector2(3072, -4096),
]
const PADS_SMALL := [
	Vector2(0, -4240), Vector2(-1792, -4184), Vector2(1792, -4184), Vector2(-940, -3308),
	Vector2(940, -3308), Vector2(0, -2816), Vector2(-3584, -2484), Vector2(3584, -2484),
	Vector2(-1788, -2300), Vector2(1788, -2300), Vector2(-2048, -1036), Vector2(0, -1024),
	Vector2(2048, -1036), Vector2(-1024, 0), Vector2(1024, 0), Vector2(-2048, 1036),
	Vector2(0, 1024), Vector2(2048, 1036), Vector2(-1788, 2300), Vector2(1788, 2300),
	Vector2(-3584, 2484), Vector2(3584, 2484), Vector2(0, 2816), Vector2(-940, 3308),
	Vector2(940, 3308), Vector2(-1792, 4184), Vector2(1792, 4184), Vector2(0, 4240),
]

# ---------------------------------------------------------------- Partida
const MATCH_LENGTH := 300.0              # 5 minutos
const KICKOFF_COUNTDOWN := 3.0           # 3, 2, 1, VAI
const GOAL_PAUSE := 3.0                  # pausa com explosão depois do gol
const GAME_OVER_PAUSE := 8.0


## Posição RL (uu, x/y) -> Godot (m), no chão.
static func rl_to_godot_xy(v: Vector2, height_uu: float = 0.0) -> Vector3:
	return Vector3(v.x * UU, height_uu * UU, -v.y * UU)


# ---------------------------------------------------------------- Posições de kickoff (time azul)
# RL (x, y, yaw) em uu/rad. Para o laranja, espelha.
const KICKOFF_SPAWNS := [
	Vector3(-2048.0, -2560.0, PI * 0.25),
	Vector3( 2048.0, -2560.0, PI * 0.75),
	Vector3( -256.0, -3840.0, PI * 0.5),
	Vector3(  256.0, -3840.0, PI * 0.5),
	Vector3(    0.0, -4608.0, PI * 0.5),
]


## Avalia uma curva linear por partes (igual à LinearPieceCurve do RocketSim).
static func curve(points: Array, x: float) -> float:
	if points.is_empty():
		return 1.0
	var first: Vector2 = points[0]
	if x <= first.x:
		return first.y
	for i in range(1, points.size()):
		var a: Vector2 = points[i - 1]
		var b: Vector2 = points[i]
		if x < b.x:
			return lerpf(a.y, b.y, (x - a.x) / (b.x - a.x))
	return (points[points.size() - 1] as Vector2).y


## Converte uma posição de spawn do RL (uu, time azul) para posição/rotação na Godot.
static func spawn_transform(index: int, orange: bool) -> Transform3D:
	var s: Vector3 = KICKOFF_SPAWNS[index]
	var rl_x := s.x
	var rl_y := s.y
	var yaw := s.z
	if orange:
		rl_x = -rl_x
		rl_y = -rl_y
		yaw += PI
	var p := Vector3(rl_x * UU, CAR_SPAWN_REST_Z, -rl_y * UU)
	# Frente do RL (cos yaw, sin yaw) -> Godot (cos, 0, -sin). Frente da Godot é -Z.
	var b := Basis(Vector3.UP, yaw - PI * 0.5)
	return Transform3D(b, p)
