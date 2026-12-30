class_name PortSurface
## Pista sem recortes de gol. Cada faixa acompanha os mesmos raios de
## canto e de transição de ArenaSDF, com normais voltadas para o pátio.

const R := RL.ARENA_FILLET
const CORNER := RL.ARENA_CORNER_RADIUS
const ORIGIN := Vector2(PortLayout.HX - CORNER, PortLayout.HZ - CORNER)
const SEGMENTS := 24
const STEPS := 12
const RING := 4 * (SEGMENTS + 1)
static var _mesh: ArrayMesh
static var _base: Texture2D


static func create() -> MeshInstance3D:
	if not _mesh:
		_mesh = _generate()
	var node := MeshInstance3D.new()
	node.mesh = _mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


static func _generate() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row in 2 * (STEPS + 1):
		var upper := row > STEPS
		var a := PI * .5 * (1.0 - float(row % (STEPS + 1)) / STEPS if upper else float(row) / STEPS)
		var radius := CORNER - R + R * sin(a)
		var y := R * (1.0 - cos(a))
		for corner in 4:
			var sign_x := 1.0 if corner == 0 or corner == 3 else -1.0
			var sign_z := 1.0 if corner < 2 else -1.0
			var center := ORIGIN * Vector2(sign_x, sign_z)
			for k in SEGMENTS + 1:
				var dir := Vector2.from_angle(PI * .5 * (corner + float(k) / SEGMENTS))
				var p := center + dir * radius
				surface.set_normal(Vector3(-dir.x * sin(a), -cos(a) if upper else cos(a), -dir.y * sin(a)))
				surface.add_vertex(Vector3(p.x, RL.ARENA_HEIGHT - y if upper else y, p.y))
	var last := (2 * STEPS + 1) * RING
	for j in RING:
		var k := (j + 1) % RING
		# As duas tampas são polígonos convexos planos.
		if j > 0 and k > 0:
			_triangle(surface, 0, j, k)
			_triangle(surface, last, last + k, last + j)
		for row in 2 * STEPS + 1:
			var i := row * RING
			_triangle(surface, i + j, i + j + RING, i + k + RING)
			_triangle(surface, i + j, i + k + RING, i + k)
	return surface.commit()


static func _triangle(st: SurfaceTool, a: int, b: int, c: int) -> void:
	st.add_index(a)
	st.add_index(b)
	st.add_index(c)


## Máscara do chão. Distância ao rodapé e sombra curta, também no gráfico
## baixo. Calculada uma vez ao abrir a prévia ou entrar direto em uma sala.
static func ground_mask() -> Texture2D:
	if _base:
		return _base
	const DENSITY := 4
	const W := int(PortLayout.HX * 2 * DENSITY)
	const H := int(PortLayout.HZ * 2 * DENSITY)
	var image := Image.create(W, H, false, Image.FORMAT_RG8)
	image.fill(Color(1, 1, 0))
	for box: AABB in PortLayout.BOXES:
		var half := Vector2(box.size.x, box.size.z) * .5
		var center := Vector2(box.get_center().x + PortLayout.HX, box.get_center().z + PortLayout.HZ)
		var lo := Vector2i((center - half - Vector2(3, 3)) * DENSITY)
		var hi := Vector2i((center + half + Vector2(3, 3)) * DENSITY)
		for y in range(lo.y, hi.y):
			for x in range(lo.x, hi.x):
				var p := (Vector2(x + .5, y + .5) / DENSITY) - center
				var gap := (p.abs() - half).max(Vector2.ZERO).length()
				var side := ((p - Vector2(.48, -.68)).abs() - half).max(Vector2.ZERO).length()
				image.set_pixel(x, y, Color(minf(1, gap / 2.8), smoothstep(0, 1.45, side), 0))
	image.generate_mipmaps()
	_base = ImageTexture.create_from_image(image)
	return _base
