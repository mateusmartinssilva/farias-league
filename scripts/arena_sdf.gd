class_name ArenaSDF
## Forma da arena como função de distância (SDF), usada pela física.
##
## dist(p) > 0: ponto dentro do espaço livre, a essa distância da superfície mais próxima.
## dist(p) < 0: ponto dentro da parede/chão.
## O modelo visual (assets/models/arena.glb) é gerado no Blender com os mesmos parâmetros
## (tools/blender/make_arena.py), então o que você vê bate com o que colide.
##
## Construção: retângulo de cantos arredondados (raio ARENA_CORNER_RADIUS) com todas as
## quinas chão/parede e parede/teto arredondadas (raio ARENA_FILLET), unido a duas caixas de gol.


## Projeção XZ da parte plana, sem contar o espaço extra dos gols.
## Uma margem positiva exige que o disco inteiro caiba antes da rampa.
static func inside_flat_area(p: Vector3, margin: float, port := false) -> bool:
	var dx := maxf(absf(p.x) - ((PortLayout.HX if port else RL.ARENA_HALF_X) - RL.ARENA_CORNER_RADIUS), 0.0)
	var dz := maxf(absf(p.z) - ((PortLayout.HZ if port else RL.ARENA_HALF_Z) - RL.ARENA_CORNER_RADIUS), 0.0)
	var r := RL.ARENA_CORNER_RADIUS - RL.ARENA_FILLET - margin
	return r > 0.0 and dx * dx + dz * dz < r * r


## No porto, -2 consulta o pátio inteiro. As rodas e o chassi já conhecem
## a única caixa próxima ao carro (-1 quando não há nenhuma).
static func dist(p: Vector3, port := false, box := -2) -> float:
	var r := RL.ARENA_FILLET
	var rc := RL.ARENA_CORNER_RADIUS - r
	var bx := (PortLayout.HX if port else RL.ARENA_HALF_X) - r - rc
	var bz := (PortLayout.HZ if port else RL.ARENA_HALF_Z) - r - rc
	# Distância 2D até o retângulo arredondado encolhido de r (negativa dentro)
	var qx := absf(p.x) - bx
	var qz := absf(p.z) - bz
	var d2 := Vector2(maxf(qx, 0.0), maxf(qz, 0.0)).length() + minf(maxf(qx, qz), 0.0) - rc
	# Distância vertical até a faixa onde começam as curvas
	var hy: float
	if p.y < RL.ARENA_HEIGHT * 0.5:
		hy = r - p.y
	else:
		hy = p.y - (RL.ARENA_HEIGHT - r)
	var dd := Vector2(maxf(d2, 0.0), maxf(hy, 0.0)).length() + minf(maxf(d2, hy), 0.0) - r
	var free := -dd
	if port:
		if box >= 0:
			return minf(free, PortLayout.clearance(p, box))
		if box == -2:
			for i in PortLayout.BOXES.size():
				free = minf(free, PortLayout.clearance(p, i))
		return free

	# Caixas dos gols (espaço livre extra atrás das paredes do fundo), com todas as quinas
	# internas arredondadas (raio GOAL_FILLET). A caixa começa dentro do campo para que a
	# curva da frente fique sobre o chão plano e não crie degrau na boca do gol.
	var rg := RL.GOAL_FILLET
	var gz0 := RL.ARENA_HALF_Z - r - rg
	var gz1 := RL.ARENA_HALF_Z + RL.GOAL_DEPTH
	var cz := (gz0 + gz1) * 0.5
	var hz := (gz1 - gz0) * 0.5
	var gx := absf(p.x) - (RL.GOAL_HALF_WIDTH - rg)
	var gy := absf(p.y - RL.GOAL_HEIGHT * 0.5) - (RL.GOAL_HEIGHT * 0.5 - rg)
	var gzz := absf(absf(p.z) - cz) - (hz - rg)
	var gd := Vector3(maxf(gx, 0.0), maxf(gy, 0.0), maxf(gzz, 0.0)).length() \
		+ minf(maxf(gx, maxf(gy, gzz)), 0.0) - rg
	return maxf(free, -gd)


## Normal da superfície (aponta para o espaço livre).
static func normal(p: Vector3, port := false, box := -2) -> Vector3:
	const E := 0.002
	# Todas as seis amostras estão sobre o piso plano, longe das caixas de gol.
	const GOAL_START := RL.ARENA_HALF_Z - RL.ARENA_FILLET - RL.GOAL_FILLET
	const FLOOR_BAND := 1.0
	if (not port or box == -1) and absf(p.y) < FLOOR_BAND and absf(p.z) < GOAL_START - FLOOR_BAND - 2.0 * E \
			and inside_flat_area(p, 2.0 * E, port):
		return Vector3.UP
	var n := Vector3(
		dist(p + Vector3(E, 0, 0), port, box) - dist(p - Vector3(E, 0, 0), port, box),
		dist(p + Vector3(0, E, 0), port, box) - dist(p - Vector3(0, E, 0), port, box),
		dist(p + Vector3(0, 0, E), port, box) - dist(p - Vector3(0, 0, E), port, box))
	var l := n.length()
	if l < 1e-9:
		return Vector3.UP
	return n / l


## Raio contra a arena (sphere tracing). Devolve a distância até o impacto ou -1.
static func raycast(origin: Vector3, dir: Vector3, max_len: float, port := false, box := -2) -> float:
	var t := 0.0
	for i in 64:
		var s := dist(origin + dir * t, port, box)
		if s < 0.0005:
			return t
		t += s
		if t > max_len:
			return -1.0
	return -1.0
