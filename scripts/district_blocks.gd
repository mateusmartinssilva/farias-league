class_name DistrictBlocks
extends Node3D
## Três planos de edifícios ao redor da pista. O quarteirão inteiro usa
## uma malha para as fachadas e lotes de caixas e cilindros para a silhueta.

const WALLS := preload("res://assets/shaders/district_windows.gdshader")
const BRICK := Color(.074, .034, .037)
const IRON := Color(.013, .016, .028)
const SLATE := Color(.033, .043, .068)
const BEACON := Color(2.4, .035, .012)
const STEP := 3.45
const SHORT_ROW := [-44, -27, -10, 11, 28, 44]
const LONG_ROW := [-58, -40, -22, -8, 10, 26, 41, 58]
const STOREYS := [5, 4, 7, 4, 6, 6, 4, 5]
const FACES := [Vector3.BACK, Vector3.LEFT, Vector3.FORWARD, Vector3.RIGHT]

var fires: Array[Vector3] = []
var _rng := RandomNumberGenerator.new()
var _walls := SurfaceTool.new()
var _frame := Transform3D.IDENTITY
var _boxes: Array[Transform3D] = []
var _paint := PackedColorArray()
var _tanks: Array[Transform3D] = []
var _coating := PackedColorArray()


func build() -> void:
	if not fires.is_empty():
		return
	_rng.seed = 13041996
	_walls.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in 4:
		var n: Vector3 = FACES[side]
		var rot := Basis(Vector3.UP.cross(n), Vector3.UP, n)
		var along_x := side % 2 == 0
		var distance := 69.0 if along_x else 56.0
		var row := SHORT_ROW if along_x else LONG_ROW
		for j in row.size():
			var burning := j in ([0, 2, 3, 5] if along_x else [1, 3, 4, 6])
			_frame = Transform3D(rot, rot.x * float(row[j]) - n * distance)
			var width := 15.0 if along_x else (13.0 if j in [2, 3, 4, 5] else 15.0)
			var floors: int = STOREYS[(j + side * 3) % STOREYS.size()]
			var style := (j + side * 2) % 3
			_front(width, floors, style, burning, (side + j) % 4 == 0)
		# Entre os prédios próximos há vielas onde dá para ver as torres.
		for layer in 2:
			var count := 9 + 4 * layer
			for k in count:
				var x := (k - count * .5 + .5) * 19.0 + _rng.randf_range(-1.8, 1.8)
				var d := distance + 23.0 + layer * 37.0 + _rng.randf_range(.0, 9.0)
				_frame = Transform3D(rot, rot.x * x - n * d)
				_highrise(layer, k)
	var skin := ShaderMaterial.new()
	skin.shader = WALLS
	_walls.set_material(skin)
	var exterior := MeshInstance3D.new()
	exterior.name = "Fachadas"
	exterior.mesh = _walls.commit()
	exterior.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(exterior)
	_walls.clear()
	_batch("Estruturas", BoxMesh.new(), _boxes, _paint)
	var barrel := CylinderMesh.new()
	barrel.radial_segments = 10
	barrel.rings = 0
	barrel.height = 1
	_batch("Reservatorios", barrel, _tanks, _coating)


func _batch(label: String, shape: PrimitiveMesh, transforms: Array[Transform3D], colors: PackedColorArray) -> void:
	var steel := StandardMaterial3D.new()
	steel.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	steel.vertex_color_use_as_albedo = true
	shape.material = steel
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = shape
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_color(i, colors[i])
	var props := MultiMeshInstance3D.new()
	props.name = label
	props.multimesh = mm
	props.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(props)
	transforms.clear()
	colors.clear()


func _box(center: Vector3, size: Vector3, tint := IRON, roll := 0.0) -> void:
	_boxes.append(_frame * Transform3D(Basis(Vector3.BACK, roll).scaled_local(size), center))
	_paint.append(tint)


func _drum(center: Vector3, diameter: float, height: float, tint: Color) -> void:
	_tanks.append(_frame * Transform3D(Basis.from_scale(Vector3(diameter, height, diameter)), center))
	_coating.append(tint)


func _face(left: Vector3, right: Vector3, floors: int, color: Color, style: int, fire := Vector2(-1, -1)) -> void:
	var rise := Vector3.UP * floors * STEP
	var columns := roundf(left.distance_to(right) / (2.55 if style < 2 else 1.92))
	var u := float(_rng.randi_range(1, 400))
	_walls.set_color(Color(color, style / 3.0))
	_walls.set_uv2(Vector2(u + columns * fire.x, fire.y))
	for corner: int in [0, 3, 1, 1, 3, 2]:
		var upper := corner >= 2
		var east := corner == 1 or corner == 2
		_walls.set_uv(Vector2(u + (columns if east else 0.0), float(floors if upper else 0)))
		_walls.add_vertex(_frame * ((right if east else left) + (rise if upper else Vector3.ZERO)))


func _shell(width: float, depth: float, floors: int, tint: Color, style: int, fire := Vector2(-1, -1)) -> float:
	var height := floors * STEP
	var left := Vector3.LEFT * width * .5
	var right := -left
	var back := Vector3.FORWARD * depth
	_face(left, right, floors, tint, style, fire)
	_face(left + back, left, floors, tint * .60, style)
	_face(right, right + back, floors, tint * .45, style)
	_box(Vector3(0, height, -depth * .5), Vector3(width + .31, .34, depth + .31), IRON if style < 3 else SLATE)
	return height


func _front(width: float, floors: int, style: int, burning: bool, roof_fire: bool) -> void:
	var h := floors * STEP
	var spot := Vector2(-1, -1)
	if burning:
		var fire_row := _rng.randi_range(2, floors - 1)
		spot = Vector2(.33 if _rng.randf() < .5 else .67, float(floors) if roof_fire else fire_row + .5)
		var base_y := h + .12 if roof_fire else fire_row * STEP + .63
		fires.append(_frame * Vector3((spot.x - .5) * width, base_y, 1.0))
	var tone: Color = [BRICK, Color(.060, .042, .043), SLATE][style]
	_shell(width, 11, floors, tone * _rng.randf_range(.75, 1.18), style, spot)
	# Cornijas, pré-moldados e caixas de máquinas.
	var supports := 3 if style == 0 else 2
	for i in supports + 1:
		_box(Vector3(width * (float(i) / supports - .5), h * .5, .1), Vector3(.27, h, .33), tone * .68)
	_box(Vector3(0, STEP + .05, .18), Vector3(width + .2, .48, .75), IRON)
	_box(Vector3(0, h - .68, .04), Vector3(width, .16, .29), tone * 1.4)
	_box(Vector3(_rng.randf_range(-3, 3), h + .92, -6.2), Vector3(4.4, 2, 3.1), SLATE)
	if burning:
		# Pilares e vigas que resistiram ao desabamento de parte do último andar.
		var break_x := (spot.x - .5) * width
		for k in 4:
			var size := _rng.randf_range(.86, 3.8)
			_box(Vector3(break_x + (k - 1.5) * 1.62, h + size * .46, -1.3), Vector3(.17, size, .19), IRON, _rng.randf_range(-.3, .3))
		_box(Vector3(break_x, h + .97, -1.4), Vector3(5.7, .21, .32), IRON, _rng.randf_range(-.51, .51))
	var quiet := -1.0 if spot.x > .5 else 1.0
	if style == 0:
		_smokestack(Vector3(quiet * 4.3, h, -3.7))
	elif style == 1:
		_fire_escape(quiet * 4.2, floors)
		_water_tank(Vector3(quiet * 4.1, h, -3.1))
	else:
		_mast(Vector3(quiet * 3.0, h, -3.1), 7.1)
		_box(Vector3(quiet * 6.1, h * .60, .34), Vector3(.13, h * .74, .17), Color(.17, .54, .89))


func _smokestack(base: Vector3) -> void:
	var high := _rng.randf_range(9, 14)
	_drum(base + Vector3.UP * high * .5, 2.28, high, Color(.065, .031, .029))
	for level in [.26, .62, .86]:
		_drum(base + Vector3.UP * high * level, 2.31, 1.38, Color(.11, .12, .16))
	_drum(base + Vector3.UP * high, 2.47, .42, IRON)
	_box(base + Vector3(.77, high + .40, .69), Vector3(.31, .29, .31), BEACON)


func _water_tank(base: Vector3) -> void:
	for sign_x in [-1.0, 1.0]:
		for sign_z in [-1.0, 1.0]:
			_box(base + Vector3(sign_x, 1.35, sign_z), Vector3(.23, 2.7, .23), IRON)
		_box(base + Vector3(0, 1.3, 1), Vector3(.13, 3.1, .16), IRON, sign_x * .78)
	_drum(base + Vector3.UP * 4.02, 3.2, 3.2, Color(.078, .045, .031))
	for ring in [2.58, 3.67, 5.46]:
		_drum(base + Vector3.UP * ring, 3.35, .17, IRON)
	_drum(base + Vector3.UP * 5.75, 3.62, .3, SLATE)
	_drum(base + Vector3.UP * 6.04, 2.65, .31, SLATE)


func _fire_escape(x: float, floors: int) -> void:
	for k in range(1, floors):
		var y := k * STEP
		_box(Vector3(x, y, .84), Vector3(3.9, .17, 1.67))
		_box(Vector3(x, y + .95, 1.62), Vector3(3.85, .095, .13))
		for j in 4:
			_box(Vector3(x + (j - 1.5) * 1.26, y + .51, 1.62), Vector3(.09, .98, .11))
		var tilt := -.72 if k % 2 == 0 else .72
		_box(Vector3(x, y + STEP * .50, 1.0), Vector3(.27, 4.71, .93), IRON, tilt)


func _mast(base: Vector3, height: float) -> void:
	_box(base + Vector3.UP * height * .5, Vector3(.18, height, .18), IRON)
	_box(base + Vector3.UP * height * .67, Vector3(1.93, .14, .19), IRON)
	_box(base + Vector3.UP * height, Vector3(.34, .31, .34), BEACON)


func _highrise(layer: int, k: int) -> void:
	var width := _rng.randf_range(10.5, 16.7)
	var floors := _rng.randi_range(5, 12) + layer * 4
	# Torres de escritórios, recuos em degraus e antenas de rádio.
	if k % 4 == 1:
		floors += 4
	var height := _shell(width, 14, floors, SLATE * _rng.randf_range(.48, 1.12), 3)
	if k % 3 == 0:
		_frame.origin += _frame.basis * Vector3(0, height, -1.63)
		height = _shell(width * .68, 10, 3, SLATE, 3)
		_box(Vector3(0, height + 2, -4), Vector3(width * .43, 4.2, 6), SLATE)
		_mast(Vector3(0, height + 4, -4), 7)
	elif layer == 0 and k % 2 == 0:
		var light := Color(.11, .55, 1.05) if k % 4 == 2 else Color(1.16, .22, .05)
		_box(Vector3(0, height - .56, .05), Vector3(width, .28, .22), light)
		_mast(Vector3(-2, height, -3), 4.9)
	else:
		_box(Vector3(-1.3, height + 1.67, -6), Vector3(width * .69, 3.5, 8), SLATE)
