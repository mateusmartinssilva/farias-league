class_name DistrictOverpass
extends Node3D
## Viaduto do lado oeste. Até os letreiros são feitos de peças do mesmo
## MultiMesh, para não criar texturas ou um nó por poste e por placa.

const MID := -49.0
const STEEL := Color(.019, .024, .035)
const BLUE := Color(.042, .056, .087)
const CEMENT := Color(.093, .090, .100)
const SODIUM := Color(4.5, 1.8, .44)
const WHITE := Color(.83, .88, .81)
const PAINT := Color(.67, .33, .04)

# Inscrição rodoviária com traços de tinta refletiva, em unidades da placa.
const LETTERS := {
	"N": [[0,0,0,1], [0,1,.6,0], [.6,0,.6,1]],
	"O": [[.1,0,.5,0], [.5,0,.6,.1], [.6,.1,.6,.9], [.6,.9,.5,1], [.5,1,.1,1], [.1,1,0,.9], [0,.9,0,.1], [0,.1,.1,0]],
	"R": [[0,0,0,1], [0,1,.5,1], [.5,1,.6,.9], [.6,.9,.6,.57], [.6,.57,.5,.47], [.5,.47,0,.47], [.26,.47,.6,0]],
	"T": [[0,1,.6,1], [.3,1,.3,0]],
	"H": [[0,0,0,1], [0,.48,.6,.48], [.6,0,.6,1]],
	"1": [[.13,.72,.46,1], [.46,1,.46,0], [.06,0,.60,0]],
	"3": [[0,1,.6,1], [.6,1,.22,.58], [.22,.58,.57,.50], [.57,.5,.60,.1], [.60,.1,.48,0], [.48,0,.06,0]],
}

var _parts: Array[Transform3D] = []
var _paint := PackedColorArray()


func build() -> void:
	if get_child_count() > 0:
		return
	# Tabuleiro e vigas longitudinais a oito metros de altura.
	_piece(Vector3(MID, 7.81, 0), Vector3(6, .38, 130), CEMENT)
	_piece(Vector3(MID, 8.01, 0), Vector3(5.8, .03, 130), STEEL)
	for side in [-1.0, 1.0]:
		for y in [6.58, 7.52]:
			_piece(Vector3(MID + side * 2.49, y, 0), Vector3(.39, .18, 130), BLUE)
		_piece(Vector3(MID + side * 2.91, 8.19, 0), Vector3(.18, .39, 130), CEMENT)
		_piece(Vector3(MID + side * 2.93, 8.75, 0), Vector3(.16, .14, 130), BLUE)
		_piece(Vector3(MID + side * 2.59, 8.04, 0), Vector3(.11, .015, 130), PAINT)
		for k in 65:
			var z := -64.0 + 2.0 * k
			_piece(Vector3(MID + side * 2.49, 7.05, z), Vector3(.17, .16, 2.22), STEEL, Basis(Vector3.RIGHT, .44 if k % 2 else -.44))
			_piece(Vector3(MID + side * 2.93, 8.55, z), Vector3(.13, .48, .12), STEEL)
	for k in 21:
		_piece(Vector3(MID, 8.04, k * 6.0 - 60), Vector3(.12, .015, 2.33), WHITE)
	for k in range(-4, 5):
		_pier(15.6 * k)
		if k < 4:
			_lamp(15.6 * k + 7.8)
	_sign(-24)
	_sign(24)

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	var cube := BoxMesh.new()
	cube.material = mat
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = cube
	batch.instance_count = _parts.size()
	for i in _parts.size():
		batch.set_instance_transform(i, _parts[i])
		batch.set_instance_color(i, _paint[i])
	var mi := MultiMeshInstance3D.new()
	mi.name = "ViaExpressa13"
	mi.multimesh = batch
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_parts.clear()
	_paint.clear()


func _piece(p: Vector3, size: Vector3, color: Color, rot := Basis.IDENTITY) -> void:
	_parts.append(Transform3D(rot.scaled_local(size), p))
	_paint.append(color)


func _pier(z: float) -> void:
	_piece(Vector3(MID, 2.98, z), Vector3(2, 6.4, 1.53), CEMENT)
	_piece(Vector3(MID, 5.96, z), Vector3(5.68, .93, 1.99), CEMENT)
	_piece(Vector3(MID, 6.45, z), Vector3(5.88, .17, 2.06), STEEL)
	_piece(Vector3(MID, .62, z), Vector3(2.65, 1.29, 1.97), BLUE)
	for side in [-1.0, 1.0]:
		_piece(Vector3(MID + side * 1.46, 4.81, z), Vector3(2.38, .69, 1.46), CEMENT, Basis(Vector3.BACK, side * .89))
		_piece(Vector3(MID + 1.04, 3.3, z + side * .54), Vector3(.12, 4.28, .14), BLUE)
		_piece(Vector3(MID + 2.95, 8.54, z + side * .22), Vector3(.18, .32, .25), PAINT)
	_piece(Vector3(MID + 1.07, 2, z), Vector3(.19, 1.38, 1.57), STEEL)
	for k in 3:
		_piece(Vector3(MID + 1.18, 2, z + (k - 1) * .46), Vector3(.056, 1.29, .21), PAINT, Basis(Vector3.RIGHT, .31))


func _lamp(z: float) -> void:
	_piece(Vector3(MID + 2.81, 9.98, z), Vector3(.13, 3.77, .13), STEEL)
	_piece(Vector3(MID + 2.27, 11.83, z), Vector3(1.18, .12, .12), STEEL)
	_piece(Vector3(MID + 1.41, 11.82, z), Vector3(.98, .28, .42), BLUE)
	_piece(Vector3(MID + 1.41, 11.68, z), Vector3(.95, .17, .4), SODIUM)
	_piece(Vector3(MID + 3.02, 8.2, z), Vector3(.08, .12, 2.23), Color(1.16,.34,.059))


func _letter(c: String, from: Vector3, height: float) -> void:
	for segment in LETTERS[c]:
		var a := Vector2(segment[0], segment[1])
		var b := Vector2(segment[2], segment[3])
		var middle := (a + b) * height * .5
		var angle := (b - a).angle()
		_piece(from + Vector3(0, middle.y, -middle.x), Vector3(.036, height * .127, (a.distance_to(b) + .065) * height), WHITE, Basis(Vector3.RIGHT, angle))


func _sign(z: float) -> void:
	for side in [-1.0, 1.0]:
		_piece(Vector3(-45.89, 9.42, z + side * 2.87), Vector3(.22, 3.69, .2), STEEL)
	var p := Vector3(-45.67, 10.59, z)
	_piece(p, Vector3(.14, 2.81, 8.75), WHITE)
	_piece(p + Vector3(.09, 0, 0), Vector3(.094, 2.64, 8.56), Color(.007, .119, .082))
	# Placa sobre o pilar, com escudo azul e coroa vermelha da via expressa.
	_piece(p + Vector3(.15, -.09, 3), Vector3(.04, 1.79, 1.96), Color(.015,.056,.32))
	_piece(p + Vector3(.15, .845, 3), Vector3(.04, .34, 1.96), Color(.65,.013,.024))
	_letter("1", p + Vector3(.2, -.67, 3.79), 1.07)
	_letter("3", p + Vector3(.2, -.67, 2.92), 1.07)
	for k in 5:
		_letter("NORTH"[k], p + Vector3(.2, -.52, 1.59 - .86 * k), 1.06)
	_piece(p + Vector3(.2, 0, -3.33), Vector3(.04, 1.61, .18), WHITE)
	for side in [-1.0, 1.0]:
		_piece(p + Vector3(.2, .53, -3.33 + side * .26), Vector3(.04, .18, .84), WHITE, Basis(Vector3.RIGHT, side * .84))
