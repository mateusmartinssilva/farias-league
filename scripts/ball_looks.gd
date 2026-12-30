class_name BallLooks
## Só a malha muda. O servidor não recebe nem envia a preferência do jogador.
const IDS := ["original", "robot", "trionda"]
const LABELS := ["Clássica", "Robô", "Trionda"]
const MODELS := ["res://assets/models/ball.glb", "res://assets/models/ball_robot.glb", "res://assets/models/ball_trionda.glb"]
const RADIUS := 92.75 * RL.UU
static var _original_fit := Transform3D.IDENTITY
static var _cached := false


static func valid(id: String) -> String:
	return id if id in IDS else IDS[0]


static func create(id: String) -> Node3D:
	var index := IDS.find(valid(id))
	var scene := load(MODELS[index]) as PackedScene
	var model := scene.instantiate() as Node3D
	if index == 0:
		_fit_ball_model(model)
	else:
		# A conversão já centraliza as bolas extras com raio unitário.
		model.scale = Vector3.ONE * RADIUS
	return model


## Encaixa o modelo 3D da bola na esfera de colisão. O modelo tem gomos em relevo e não é
## simétrico, então a caixa (AABB) dele fica deslocada e maior que a esfera de verdade: antes a
## bola aparecia menor que a colisão e fora do centro (ela "bambeava" ao girar). Aqui ajustamos
## uma esfera aos vértices (mínimos quadrados), centralizamos nela e escalamos o raio mediano
## para o raio visual do RL (92.75 uu; a colisão é 91.25 uu).
static func _fit_ball_model(model: Node3D) -> void:
	if _cached:
		model.transform = _original_fit
		return
	var pts := PackedVector3Array()
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		var xf := _relative_xf(model, m)
		for si in m.mesh.get_surface_count():
			var arr := m.mesh.surface_get_arrays(si)
			for v in (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array):
				pts.append(xf * v)
	if pts.size() < 8:
		return
	# Esfera por mínimos quadrados: |p|² = 2 c·p + k  (k = r² - |c|²)
	var ata := []
	for i in 4:
		ata.append([0.0, 0.0, 0.0, 0.0, 0.0])
	for p in pts:
		var row := [2.0 * p.x, 2.0 * p.y, 2.0 * p.z, 1.0]
		var y := p.length_squared()
		for i in 4:
			for j in 4:
				ata[i][j] += row[i] * row[j]
			ata[i][4] += row[i] * y
	for c in 4:   # eliminação de Gauss
		var piv := c
		for r in range(c + 1, 4):
			if absf(ata[r][c]) > absf(ata[piv][c]):
				piv = r
		var tmp = ata[c]; ata[c] = ata[piv]; ata[piv] = tmp
		if absf(ata[c][c]) < 1e-12:
			return
		for r in 4:
			if r != c:
				var f: float = ata[r][c] / ata[c][c]
				for k in range(c, 5):
					ata[r][k] -= f * ata[c][k]
	var center := Vector3(ata[0][4] / ata[0][0], ata[1][4] / ata[1][1], ata[2][4] / ata[2][2])
	var dists := PackedFloat32Array()
	for p in pts:
		dists.append(p.distance_to(center))
	dists.sort()
	var r_med := dists[dists.size() / 2]
	if r_med <= 0.0:
		return
	var s := RADIUS / r_med
	model.scale = Vector3.ONE * s
	model.position = -center * s
	_original_fit = model.transform
	_cached = true


static func _relative_xf(root: Node3D, n: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != root:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf
