class_name FireTrail
extends MeshInstance3D
## Rastro de cada saída do propulsor. A fita esfria enquanto se afasta do carro.

const LIFE := 0.3
const SAMPLE_DT := 1.0 / 60.0

var width := 0.065         # meia largura da fita (m)
var source: Node3D
var active := false
var hot := false            # supersônico: fogo mais claro
var _pts: Array = []        # [posição, normal, idade, segmento], o mais novo primeiro
var _seg := 0
var _was_active := false
var _acc := 0.0
var _im := ImmediateMesh.new()


func _ready() -> void:
	mesh = _im
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	material_override = m


func clear() -> void:
	_pts.clear()
	_im.clear_surfaces()
	_was_active = false


func _process(delta: float) -> void:
	if not active and _pts.is_empty() and not _was_active:
		return
	global_transform = Transform3D.IDENTITY
	for p in _pts:
		p[2] += delta
	while _pts.size() > 0 and _pts[_pts.size() - 1][2] > LIFE:
		_pts.pop_back()
	var on := active and source != null and source.is_visible_in_tree()
	var head := Transform3D.IDENTITY
	if on:
		head = source.get_global_transform_interpolated()
		if not _was_active:
			_seg += 1
			_acc = SAMPLE_DT
		if _pts.size() > 0 and (_pts[0][0] as Vector3).distance_to(head.origin) > 6.0:
			_pts.clear()   # teletransporte (kickoff, replay)
		_acc += delta
		if _acc >= SAMPLE_DT:
			_acc = 0.0
			_pts.push_front([head.origin, head.basis.y, 0.0, _seg])
	_was_active = on
	_draw(on, head)


func _color(age: float) -> Color:
	var a := clampf(age / LIFE, 0.0, 1.0)
	var c: Color
	if a < 0.3:
		c = (Color(1.0, 0.7, 0.3) if hot else Color(1.0, 0.55, 0.15)).lerp(Color(0.95, 0.3, 0.04), a / 0.3)
	else:
		c = Color(0.95, 0.3, 0.04).lerp(Color(0.5, 0.05, 0.01), (a - 0.3) / 0.7)
	c.a = pow(1.0 - a, 1.6) * 0.5
	return c


func _draw(on: bool, head: Transform3D) -> void:
	_im.clear_surfaces()
	if _pts.size() < 2:
		return
	var i := 0
	while i < _pts.size():
		# um pedaço contínuo (mesmo segmento)
		var seg: int = _pts[i][3]
		var run := []
		if on and i == 0 and seg == _seg:
			run.append([head.origin, head.basis.y, 0.0])
		while i < _pts.size() and _pts[i][3] == seg:
			run.append(_pts[i])
			i += 1
		if run.size() < 2:
			continue
		_im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		for k in run.size():
			var p: Vector3 = run[k][0]
			var n: Vector3 = run[k][1]
			var prv: Vector3 = run[maxi(k - 1, 0)][0]
			var nxt: Vector3 = run[mini(k + 1, run.size() - 1)][0]
			var tangent := prv - nxt
			if tangent.length_squared() < 1e-8:
				tangent = Vector3.FORWARD
			var side := tangent.cross(n).normalized()
			var age: float = run[k][2]
			var w := width * (1.0 - 0.45 * age / LIFE)
			var c := _color(age)
			_im.surface_set_color(c)
			_im.surface_add_vertex(p + side * w)
			_im.surface_set_color(c)
			_im.surface_add_vertex(p - side * w)
		_im.surface_end()
