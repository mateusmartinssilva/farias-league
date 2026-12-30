class_name BallPhysics
extends RefCounted
## Física da bola. Constantes do RocketSim (raio 91.25 uu, massa = carro/6, arrasto 0.03,
## velocidade máx. 6000 uu/s, giro máx. 6 rad/s). O quique contra a arena usa o modelo de
## quique validado pela comunidade RLBot (RLUtilities, de "chip"): coeficiente de restituição
## 0.6 e atrito de deslizamento mu = 0.285 com fator Y = 2.

const BOUNCE_MU := 0.285
const BOUNCE_Y := 2.0

var pos := Vector3(0.0, RL.BALL_REST_Z, 0.0)
var vel := Vector3.ZERO
var ang_vel := Vector3.ZERO
var basis := Basis.IDENTITY  # só visual
var touching_ground := false
var last_impact := 0.0       # velocidade normal do último quique (m/s), para o som

var inv_mass := 1.0 / RL.BALL_MASS
var inertia := 0.4 * RL.BALL_MASS * RL.BALL_RADIUS * RL.BALL_RADIUS
var inv_inertia := 1.0 / inertia


func reset(p: Vector3 = Vector3(0.0, RL.BALL_REST_Z, 0.0)) -> void:
	pos = p
	vel = Vector3.ZERO
	ang_vel = Vector3.ZERO


func apply_impulse(j: Vector3, rel: Vector3) -> void:
	vel += j * inv_mass
	ang_vel += rel.cross(j) * inv_inertia


## Integra as forças (gravidade e arrasto). Colisões são resolvidas depois pela partida.
func integrate_velocity(dt: float) -> void:
	vel.y += RL.GRAVITY * dt
	vel *= pow(1.0 - RL.BALL_DRAG, dt)


func collide_world() -> void:
	touching_ground = false
	last_impact = 0.0
	var r := RL.BALL_RADIUS
	var d := ArenaSDF.dist(pos)
	if d >= r:
		return
	var n := ArenaSDF.normal(pos)
	if n.y > 0.7:
		touching_ground = true
	var l := -n * r  # do centro até o ponto de contato
	var vn := vel.dot(n)
	if vn < 0.0:
		last_impact = -vn
		var m := RL.BALL_MASS
		var m_reduced := 1.0 / (inv_mass + l.length_squared() * inv_inertia)
		var v_perp := n * vn
		var v_para := vel - v_perp - l.cross(ang_vel)
		var ratio := v_perp.length() / maxf(v_para.length(), 0.0001)
		var j_perp := -(1.0 + RL.BALL_RESTITUTION) * m * v_perp
		var j_para := -minf(1.0, BOUNCE_Y * ratio) * BOUNCE_MU * m_reduced * v_para
		vel += (j_perp + j_para) * inv_mass
		ang_vel += l.cross(j_para) * inv_inertia
	# Rolando no chão: atrito de rolamento leve para a bola não girar para sempre
	elif absf(vn) < 0.5:
		var v_para := vel - n * vn
		var slip := v_para - l.cross(ang_vel)
		if slip.length() > 0.01:
			var m_reduced := 1.0 / (inv_mass + l.length_squared() * inv_inertia)
			var j := -slip * m_reduced * 0.02
			vel += j * inv_mass
			ang_vel += l.cross(j) * inv_inertia
	pos += n * (r - d)


func clamp_and_integrate_position(dt: float) -> void:
	if vel.length_squared() > RL.BALL_MAX_SPEED * RL.BALL_MAX_SPEED:
		vel = vel.normalized() * RL.BALL_MAX_SPEED
	if ang_vel.length_squared() > RL.BALL_MAX_ANG_SPEED * RL.BALL_MAX_ANG_SPEED:
		ang_vel = ang_vel.normalized() * RL.BALL_MAX_ANG_SPEED
	pos += vel * dt
	var w := ang_vel.length()
	if w > 1e-6:
		basis = (Basis(ang_vel / w, w * dt) * basis).orthonormalized()
