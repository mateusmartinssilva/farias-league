class_name BallTrail
extends MeshInstance3D
## Rastro da bola: uma fita virada para a câmera que segue a bola. Aparece com a bola
## rápida e fica com a cor do time que tocou por último.

const POINTS := 28
const SAMPLE_DT := 1.0 / 60.0
const MIN_SPEED := 14.0

var ball: Node3D
var color := Color.WHITE
var _pts: Array[Vector3] = []
var _speeds: Array[float] = []
var _fast_points := 0
var _acc := 0.0
var _last_pos := Vector3.ZERO
var _im := ImmediateMesh.new()
var _mat := StandardMaterial3D.new()


func _ready() -> void:
	mesh = _im
	top_level = true
	global_transform = Transform3D.IDENTITY
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.vertex_color_use_as_albedo = true
	material_override = _mat
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func clear() -> void:
	_pts.clear()
	_speeds.clear()
	_fast_points = 0
	if _im.get_surface_count() > 0:
		_im.clear_surfaces()


func _process(delta: float) -> void:
	if ball == null or not ball.visible:
		clear()
		return
	var p := ball.get_global_transform_interpolated().origin
	_acc += delta
	if _acc >= SAMPLE_DT:
		var distance := p.distance_to(_last_pos)
		var speed := distance / maxf(_acc, 1e-4)
		_acc = 0.0
		if distance > 6.0:   # teletransporte (kickoff)
			clear()
		_last_pos = p
		_pts.push_front(p)
		_speeds.push_front(speed)
		if speed > MIN_SPEED:
			_fast_points += 1
		while _pts.size() > POINTS:
			_pts.pop_back()
			if _speeds.pop_back() > MIN_SPEED:
				_fast_points -= 1
	_draw(p)


func _draw(head: Vector3) -> void:
	if _im.get_surface_count() > 0:
		_im.clear_surfaces()
	# Ainda guardamos o histórico para a próxima batida, sem enviar uma fita invisível.
	if _fast_points == 0 or _pts.size() < 3:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var cam_pos := cam.global_position
	_im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var n := _pts.size()
	for i in n:
		var pt := head if i == 0 else _pts[i]
		var nxt := _pts[mini(i + 1, n - 1)]
		var prv := head if i <= 1 else _pts[i - 1]
		var tangent := (prv - nxt)
		if tangent.length_squared() < 1e-8:
			tangent = Vector3.FORWARD
		var side := tangent.cross(cam_pos - pt).normalized()
		var u := float(i) / (n - 1)
		var width := RL.BALL_RADIUS * 0.85 * (1.0 - u)
		var spd := clampf((_speeds[i] - MIN_SPEED) / 20.0, 0.0, 1.0)
		var c := Color(color.r, color.g, color.b, spd * (1.0 - u) * 0.75)
		_im.surface_set_color(c)
		_im.surface_add_vertex(pt + side * width)
		_im.surface_set_color(c)
		_im.surface_add_vertex(pt - side * width)
	_im.surface_end()
