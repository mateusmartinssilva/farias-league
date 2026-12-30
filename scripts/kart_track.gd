extends RefCounted
## Distâncias em metros ao longo da linha central, com s = 0 na faixa de chegada.
## A grade em XZ inclui o relevo e as bordas de asfalto, zebras e obstáculos da malha original.

const ROAD := 1 << 14
const BLOCKED := 1 << 15

var length: float
var _step: float
var _line := PackedVector2Array()
var _width := PackedFloat32Array()
var _directions := PackedVector2Array()
static var _cache := {}
var _surface: PackedByteArray
var _grid: Array
var _size := Vector2i(1000, 1160)
var _offset := Vector2(41, 59)
var _scale := 10.0
var _zero := 8192.0
var stadium := false
var box_meters := [61.2, 200.0, 331.2, 467.9]
var bridges: Array = []


func _init(id := "lider") -> void:
	stadium = id == "waluigi"
	var path := "res://assets/kart/track/waluigi.json" if stadium else "res://assets/kart/track/surface.json"
	var data: Dictionary = (load(path) as JSON).data
	_grid = data.grid
	if stadium:
		_size = Vector2i(1001, 1851)
		_offset = Vector2(60, 105)
		_scale = 1.0 / .12
		_zero = 0.0
		box_meters = [33.0, 210.0, 383.0, 545.0]
		bridges = data.bridges
	_step = data.step
	var samples: Array = data.samples
	for i in range(0, samples.size(), 3):
		_line.append(Vector2(samples[i], samples[i + 1]))
		_width.append(samples[i + 2])
	var n := _line.size()
	length = _step * n
	for i in n:
		_directions.append((_line[(i + 1) % n] - _line[i - 1]).normalized())
	if not _cache.has(path):
		var bytes := _size.x * _size.y * (4 if stadium else 2)
		_cache[path] = Marshalls.base64_to_raw(data.terrain).decompress(bytes, FileAccess.COMPRESSION_DEFLATE)
	_surface = _cache[path]
	assert(_surface.size() == _size.x * _size.y * (4 if stadium else 2))


func point(s: float, lateral := 0.0) -> Vector2:
	var loc := fposmod(s, length) / _step
	var i := floori(loc)
	var j := (i + 1) % _line.size()
	var p := _line[i].lerp(_line[j], loc - i)
	if lateral != 0.0:
		var dir := _directions[i].lerp(_directions[j], loc - i).normalized()
		p += Vector2(-dir.y, dir.x) * lateral
	return p


func tangent(s: float) -> Vector2:
	var loc := fposmod(s, length) / _step
	var i := floori(loc)
	return _directions[i].lerp(_directions[(i + 1) % _line.size()], loc - i).normalized()


func half_width(s: float) -> float:
	var loc := fposmod(s, length) / _step
	var i := floori(loc)
	return lerpf(_width[i], _width[(i + 1) % _line.size()], loc - i)


## x = distância na volta [0, length). y = desvio lateral em metros, positivo à direita.
## Informe o progresso do último tick para manter o ramo correto nas curvas paralelas.
func project(p: Vector2, hint := -1.0) -> Vector2:
	var n := _line.size()
	var first := 0
	var count := n
	if hint != -1.0:
		first = floori(fposmod(hint, length) / _step) - 16
		count = 33
	var best := INF
	var progress := 0.0
	var lateral := 0.0
	for k in range(first, first + count):
		var i := posmod(k, n)
		var v := _line[(i + 1) % n] - _line[i]
		var delta := p - _line[i]
		var u := clampf(delta.dot(v) / v.length_squared(), 0, 1)
		var d2 := (delta - v * u).length_squared()
		if d2 < best:
			best = d2
			progress = (i + u) * _step
			lateral = v.cross(delta) / v.length()
	return Vector2(fposmod(progress, length), lateral)


## O mesmo ponto XZ pode estar na ponte ou na via de baixo. As trocas
## de camada acontecem onde os dois pisos ainda coincidem.
func _base(hint: float) -> int:
	if stadium and ((hint > 165 and hint < 208) or (hint > 598 and hint < 641)):
		return _size.x * _size.y * 2
	return 0


func _cell(p: Vector2, hint: float) -> int:
	var uv := (p + _offset) * _scale
	var x := roundi(uv.x)
	var y := roundi(uv.y)
	if x < 0 or x >= _size.x or y < 0 or y >= _size.y:
		return BLOCKED
	return _surface.decode_u16(_base(hint) + (y * _size.x + x) * 2)


func is_road(p: Vector2, hint := -1.0) -> bool:
	return (_cell(p, hint) & ROAD) != 0


## O teste usa o centro do kart. A silhueta das barreiras já inclui a folga lateral.
func is_blocked(p: Vector2, hint := -1.0) -> bool:
	return (_cell(p, hint) & BLOCKED) != 0


## A borda de terra nem sempre é paralela à linha central. Amostrar um
## arco de células livres evita seguir os degraus de 12 cm da grade.
func wall_normal(p: Vector2, hint: float) -> Vector2:
	var inward := Vector2.ZERO
	for i in 16:
		var spoke := Vector2.from_angle(i * TAU / 16)
		if not is_blocked(p + spoke * .48, hint):
			inward += spoke
	return inward.normalized()


func height_at(p: Vector2, hint := -1.0) -> float:
	var uv := (p + _offset) * _scale
	var x := clampi(floori(uv.x), 0, _size.x - 2)
	var y := clampi(floori(uv.y), 0, _size.y - 2)
	var row := _size.x * 2
	var k := _base(hint) + y * row + x * 2
	var dx := clampf(uv.x - x, 0, 1)
	var a := lerpf(_surface.decode_u16(k) & 16383, _surface.decode_u16(k + 2) & 16383, dx)
	var b := lerpf(_surface.decode_u16(k + row) & 16383, _surface.decode_u16(k + row + 2) & 16383, dx)
	return (lerpf(a, b, clampf(uv.y - y, 0, 1)) - _zero) * .001


## Vagas numeradas na própria pista, na ordem da classificação.
func spawn(i: int) -> Transform3D:
	var slot: Array = _grid[i]
	var p := Vector2(slot[0], slot[1])
	var yaw := Basis.looking_at(Vector3(slot[2], 0, slot[3]), Vector3.UP)
	return Transform3D(yaw, Vector3(p.x, height_at(p) + .17, p.y))


## Limita a câmera na passagem inferior. Use a ponta mais baixa do tabuleiro
## e reduza a altura gradualmente na aproximação, inclusive de marcha a ré.
func camera_ceiling(p: Vector2, hint: float) -> float:
	if not stadium or _base(hint) != 0:
		return INF
	var ceiling := INF
	for bridge: Array in bridges:
		# Mesma escala e mesmo perfil de kart_bridges.gd.
		var side := absf(p.x - bridge[0] * .03) - maxf(bridge[6], bridge[7]) * .03
		var end := maxf(bridge[2] * .03 - p.y, p.y - bridge[1] * .03)
		var distance := maxf(0.0, maxf(side, end))
		var deck := minf(bridge[3], bridge[4]) * .03
		ceiling = minf(ceiling, deck - .45 + distance * .55)
	return ceiling
