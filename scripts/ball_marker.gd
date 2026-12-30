class_name BallMarker
extends Node3D
## Demarcação no chão bem embaixo de onde a bola está AGORA (não onde ela vai cair):
## um círculo pontilhado com uma cruz no centro, mais uma linha pontilhada fraca até a bola.
## Ajuda quem não está na ball cam a saber a posição da bola no campo.

const DASHES := 20
const RADIUS := 1.15         # um pouco maior que a bola (raio 0,91 m)
const DOT_STEP := 0.6        # distância entre os pontos da linha vertical

var ball: Node3D
var _ring: MeshInstance3D
var _line: MultiMeshInstance3D
var _ring_mat := StandardMaterial3D.new()
var _dot_mat := StandardMaterial3D.new()


func _ready() -> void:
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	for m in [_ring_mat, _dot_mat]:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.albedo_color = Color(1, 1, 1, 0.85)
	_dot_mat.albedo_color = Color(1, 1, 1, 0.35)
	_dot_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED

	_ring = MeshInstance3D.new()
	_ring.mesh = _build_ring_mesh()
	_ring.material_override = _ring_mat
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring)

	_line = MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var q := QuadMesh.new()
	q.size = Vector2(0.12, 0.12)
	mm.mesh = q
	mm.instance_count = 40
	mm.visible_instance_count = 0
	_line.multimesh = mm
	_line.material_override = _dot_mat
	_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_line)


## Traços em volta (círculo pontilhado) e uma cruz pequena no centro, no plano XZ.
func _build_ring_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var w := 0.12
	for k in DASHES:
		var a0 := TAU * k / DASHES
		var a1 := a0 + TAU / DASHES * 0.55
		var steps := 4
		for s in steps:
			var b0 := lerpf(a0, a1, float(s) / steps)
			var b1 := lerpf(a0, a1, float(s + 1) / steps)
			var o0 := Vector3(cos(b0), 0, sin(b0))
			var o1 := Vector3(cos(b1), 0, sin(b1))
			var p0 := o0 * (RADIUS - w)
			var p1 := o0 * (RADIUS + w)
			var p2 := o1 * (RADIUS + w)
			var p3 := o1 * (RADIUS - w)
			verts.append_array([p0, p1, p2, p0, p2, p3])
	# cruz no centro
	var c := 0.28
	var t := 0.045
	for quad in [[Vector3(-c, 0, -t), Vector3(c, 0, -t), Vector3(c, 0, t), Vector3(-c, 0, t)],
			[Vector3(-t, 0, -c), Vector3(t, 0, -c), Vector3(t, 0, c), Vector3(-t, 0, c)]]:
		verts.append_array([quad[0], quad[1], quad[2], quad[0], quad[2], quad[3]])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


func _process(_delta: float) -> void:
	if ball == null or not ball.visible:
		visible = false
		return
	var bp := ball.get_global_transform_interpolated().origin
	# Ponto do chão (ou da rampa/parede curva) logo abaixo da bola
	var dist := ArenaSDF.raycast(bp, Vector3.DOWN, 30.0)
	var ground := Vector3(bp.x, 0.0, bp.z)
	if dist >= 0.0:
		ground = bp + Vector3.DOWN * dist
	var normal := ArenaSDF.normal(ground)
	var height := bp.y - ground.y
	visible = true
	var b := Basis(Quaternion(Vector3.UP, normal)) if normal.dot(Vector3.UP) < 0.9999 else Basis.IDENTITY
	_ring.global_transform = Transform3D(b, ground + normal * 0.03)
	# A marca fica mais forte quando a bola está no alto (quando mais ajuda)
	var a := clampf((height - RL.BALL_RADIUS) / 2.0, 0.0, 1.0)
	_ring_mat.albedo_color.a = lerpf(0.25, 0.9, a)
	_ring.visible = height > RL.BALL_RADIUS + 0.15
	# Linha pontilhada vertical
	var mm := _line.multimesh
	var gap := height - RL.BALL_RADIUS - 0.3
	var n := clampi(int(gap / DOT_STEP), 0, mm.instance_count)
	mm.visible_instance_count = n
	for i in n:
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, ground + Vector3.UP * (0.3 + DOT_STEP * (i + 0.5))))
	_line.global_transform = Transform3D.IDENTITY
