extends RefCounted
## Liga os dois saltos do estádio. O perfil é o mesmo que gera o piso
## da simulação em tools/maps/waluigi_surface.py.

static func build(profiles: Array) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for profile: Array in profiles:
		var n := ceili((profile[1] - profile[2]) * .03 / .35)
		for i in n:
			var u := float(i) / n
			var v := float(i + 1) / n
			var l0 := _edge(profile, u, -1)
			var l1 := _edge(profile, v, -1)
			var r0 := _edge(profile, u, 1)
			var r1 := _edge(profile, v, 1)
			_quad(st, l0, r0, r1, l1, Color("545167") if i % 2 else Color("625e72"))
			_quad(st, l0 + .005 * Vector3.UP, r0 + .005 * Vector3.UP,
				r0.lerp(r1,.06) + .005 * Vector3.UP, l0.lerp(l1,.06) + .005 * Vector3.UP, Color("312f42"))
			for side: int in [-1, 1]:
				var a := l0 if side < 0 else r0
				var b := l1 if side < 0 else r1
				var inset := Vector3.LEFT * side * .18
				var top := Vector3.UP * .28
				var paint := Color("fdb641") if i % 6 < 3 else Color("222038")
				_quad(st, a, b, b + top, a + top, Color("37304e"))
				_quad(st, a + inset, b + inset, b + inset + top, a + inset + top, paint)
				_quad(st, a + top, b + top, b + top + inset, a + top + inset, Color("fff0a9"))
				var line := inset * 2.6 + Vector3.UP * .012
				_quad(st, a + line, b + line, b + line + inset*.6, a + line + inset*.6, Color("f3e7f2"))
		for mark: float in [.23, .43, .63]:
			var length := (float(profile[1]) - float(profile[2])) * .03
			var mid := _edge(profile, mark, 0) + Vector3.UP * .022
			var back := _edge(profile, mark - .24 / length, 0) + Vector3.UP * .022
			for side: int in [-1, 1]:
				var dx := Vector3(side * 1.18, .022, 0)
				var tail := _edge(profile, mark - .57 / length, 0) + dx
				var end := _edge(profile, mark - .81 / length, 0) + dx
				_quad(st, mid, tail, end, back, Color("ffcb54"))
	var mesh := MeshInstance3D.new()
	mesh.name = "Viadutos"
	mesh.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	mesh.material_override = mat
	return mesh


static func _edge(p: Array, t: float, side: int) -> Vector3:
	var x := float(p[0]) + side * lerpf(p[6], p[7], t)
	var y := lerpf(p[3], p[4], t) + float(p[5]) * sin(t * PI)
	return Vector3(x, y, lerpf(p[1], p[2], t)) * .03


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, paint: Color) -> void:
	st.set_color(paint.srgb_to_linear())
	for p in [a, b, c, a, c, d]:
		st.add_vertex(p)
