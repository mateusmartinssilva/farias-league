class_name PortLayout
## Metros, no sistema de coordenadas da Godot. Pátio com simetria de meia-volta.
## Malha, colisão, navegação e linha de tiro compartilham as mesmas caixas.
const HX := 58.0
const HZ := 72.0
const BOXES := [
	AABB(Vector3(-12.7, 0, -9), Vector3(3.4, 6.2, 12)),
	AABB(Vector3(9.3, 0, -3), Vector3(3.4, 6.2, 12)),
	AABB(Vector3(-38, 0, 7.3), Vector3(12, 3.1, 3.4)),
	AABB(Vector3(26, 0, -10.7), Vector3(12, 3.1, 3.4)),
	AABB(Vector3(-39.7, 0, -33), Vector3(3.4, 6.2, 12)),
	AABB(Vector3(36.3, 0, 21), Vector3(3.4, 6.2, 12)),
	AABB(Vector3(1, 0, -27.7), Vector3(12, 3.1, 3.4)),
	AABB(Vector3(-13, 0, 24.3), Vector3(12, 3.1, 3.4)),
	AABB(Vector3(18, 0, -43.7), Vector3(12, 6.2, 3.4)),
	AABB(Vector3(-30, 0, 40.3), Vector3(12, 6.2, 3.4)),
	AABB(Vector3(-13.7, 0, -53), Vector3(3.4, 3.1, 12)),
	AABB(Vector3(10.3, 0, 41), Vector3(3.4, 3.1, 12)),
]
# Pontos do lado azul. O outro lado é espelhado ao redor do centro do cais.
const START := [Vector2(0, 56), Vector2(-16, 54), Vector2(20, 55), Vector2(-36, 50), Vector2(33, 51)]
const RETURN := [Vector2(-39, 58), Vector2(39, 58), Vector2(-6, 64), Vector2(21, 63), Vector2(-28, 61)]
const BIG := [Vector2(-46, 55), Vector2(46, 55), Vector2(50, 0), Vector2(6, 35), Vector2(-22, 16)]
const SMALL := [
	Vector2(-39, 0), Vector2(-22, 0), Vector2(-5, 0),
	Vector2(0, 12), Vector2(18, 14), Vector2(33, 16), Vector2(49, 18),
	Vector2(-48, 21), Vector2(-32, 25), Vector2(-18, 28), Vector2(4, 25), Vector2(24, 27),
	Vector2(-49, 39), Vector2(-34, 40), Vector2(-5, 39), Vector2(20, 39), Vector2(37, 42),
	Vector2(-25, 52), Vector2(0, 49), Vector2(23, 54), Vector2(-14, 62), Vector2(10, 62),
]


static func spawn(v: Vector2, orange: bool, height := RL.CAR_SPAWN_REST_Z) -> Transform3D:
	var p := Vector3(v.x, 0, v.y) * (-1.0 if orange else 1.0)
	return Transform3D(Basis.looking_at(-p, Vector3.UP), p + Vector3.UP * height)


static func blocked(start: Vector3, end: Vector3, margin := 0.0) -> bool:
	for box: AABB in BOXES:
		if box.grow(margin).intersects_segment(start, end) != null:
			return true
	return false


## Primeiro contato da munição, mesmo se a ponta do cano estiver encostada.
static func clip(start: Vector3, end: Vector3, margin: float) -> Vector3:
	for box: AABB in BOXES:
		var b := box.grow(margin)
		if b.has_point(start):
			return start
		var hit = b.intersects_segment(start, end)
		if hit != null:
			end = hit
	return end


## Cada carro faz esta consulta uma vez por tick. Com a separação entre
## contêineres, só uma caixa pode alcançar as rodas ou o chassi nesse passo.
static func nearby(p: Vector3) -> int:
	if p.y < -2.0 or p.y > 8.3:
		return -1
	for i in BOXES.size():
		var box: AABB = BOXES[i]
		if box.grow(2.0).has_point(p):
			return i
	return -1


static func clearance(p: Vector3, index: int) -> float:
	var box: AABB = BOXES[index]
	var q := (p - box.get_center()).abs() - box.size * .5
	return q.max(Vector3.ZERO).length() + minf(maxf(q.x, maxf(q.y, q.z)), 0.0)
