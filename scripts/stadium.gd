class_name Stadium
extends Node3D
## Estádio em volta da arena: arquibancada em degraus acompanhando os cantos arredondados,
## plateia (MultiMesh com milhares de torcedores que balançam e pulam nos gols), piso externo,
## cobertura e luzes. Fica do lado de fora do vidro da arena, então não interfere na física.
##
## excite (0..1): 0 = torcida parada balançando, 1 = todo mundo pulando (gol).

const ROWS := 12
const ROW_DEPTH := 1.4     # m de profundidade de cada degrau
const ROW_RISE := 1.15     # m de altura de cada degrau
const FIRST_OFFSET := 1.6  # distância do primeiro degrau até a parede da arena
const FIRST_HEIGHT := 2.4
const SEAT_SPACING := 0.95

const CROWD_SHADER := """
shader_type spatial;
uniform float excite = 0.0;
varying vec3 shirt;
void vertex() {
	float ph = INSTANCE_CUSTOM.x * 6.2831;
	float idle = sin(TIME * (1.5 + INSTANCE_CUSTOM.y) + ph) * 0.04;
	float jump = abs(sin(TIME * (5.0 + INSTANCE_CUSTOM.y * 2.0) + ph)) * 0.45 * excite * INSTANCE_CUSTOM.z;
	VERTEX.y += idle + jump;
	// braços levantados: o topo do corpo estica quando a torcida vibra
	if (VERTEX.y > 1.3) { VERTEX.y += excite * 0.25 * INSTANCE_CUSTOM.z; }
	shirt = COLOR.rgb;
}
void fragment() {
	ALBEDO = shirt;
	ROUGHNESS = 0.9;
	EMISSION = shirt * 0.18;
}
"""

var excite := 0.0:
	set(v):
		if excite == v:
			return
		excite = v
		if _crowd_mat:
			_crowd_mat.set_shader_parameter("excite", v)
		if _led_mat:
			_led_mat.set_shader_parameter("excite", v)

var _crowd_mat: ShaderMaterial
const CROWD_SECTORS := 16
var _crowd_size := 0
var _sections: Array[MultiMesh] = []
var _ranks: Array[PackedInt32Array] = []
var _crowd_full: Mesh
var _crowd_simple: Mesh
var _boards: Array[MeshInstance3D] = []
var _board := {}   # uma única imagem do placar para os dois telões
var _score0 := -1
var _score1 := -1
var _clock := ""
var _message := ""
var _beams: Array[MeshInstance3D] = []
var _time := 0.0

const LED_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform sampler2D text_tex : source_color, filter_linear;
uniform float repeat_x = 40.0;
uniform float speed = 0.05;
uniform vec4 blue : source_color = vec4(0.1, 0.4, 1.0, 1.0);
uniform vec4 orange : source_color = vec4(1.0, 0.45, 0.05, 1.0);
uniform float excite = 0.0;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float u = UV.x * repeat_x - TIME * speed * repeat_x * (1.0 + excite * 3.0);
	vec4 tx = texture(text_tex, vec2(fract(u), UV.y));
	vec3 team = mix(orange.rgb, blue.rgb, step(0.0, wpos.z));
	// fundo escuro com brilho do time, texto branco, pulsa nos gols
	float pulse = 0.5 + 0.5 * sin(TIME * 10.0 + UV.x * 300.0);
	vec3 bg = team * (0.25 + 0.35 * excite * pulse);
	vec3 col = mix(bg, vec3(1.0) * 1.6, tx.a);
	// pontinhos de LED
	vec2 cell = fract(vec2(u * 64.0, UV.y * 16.0));
	float dot_m = smoothstep(0.5, 0.25, length(cell - 0.5));
	ALBEDO = col * (0.55 + 0.6 * dot_m);
}
"""

const BEAM_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.95, 0.85, 1.0);
uniform float strength = 0.05;
varying float h;
void vertex() { h = UV.y; }
void fragment() {
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float a = strength * pow(facing, 2.0) * (0.1 + 0.9 * h);
	ALBEDO = tint.rgb * a;
}
"""

func _ready() -> void:
	_build()
	_apply_quality()
	Settings.quality_changed.connect(_apply_quality)


## Monta o estádio. Os outros mapas trocam esta parte (veja champions_stadium.gd).
func _build() -> void:
	_build_stands()
	_build_crowd()
	_build_shell()
	_build_led_ring()
	_build_screens()
	_build_flags()
	_build_beams()


func _apply_quality() -> void:
	var limit := int(_crowd_size * float(Quality.value("crowd")))
	for i in _sections.size():
		_sections[i].mesh = _crowd_simple if Quality.level == Quality.LOW else _crowd_full
		_sections[i].visible_instance_count = _ranks[i].bsearch(limit)
	var beams_visible: bool = Quality.value("beams")
	set_process(beams_visible and not _beams.is_empty())
	for b in _beams:
		b.visible = beams_visible


func _process(delta: float) -> void:
	_time += delta
	# feixes de luz balançando devagar
	for i in _beams.size():
		var b := _beams[i]
		b.rotation.x = deg_to_rad(-90.0 + sin(_time * 0.4 + i * 1.7) * 6.0)
		b.rotation.z = deg_to_rad(sin(_time * 0.33 + i) * 8.0)


## Atualiza os telões (placar, relógio e uma mensagem grande, ex.: "GOL!").
func set_board(score0: int, score1: int, clock_text: String, message := "") -> void:
	if score0 == _score0 and score1 == _score1 and clock_text == _clock and message == _message:
		return
	_score0 = score0
	_score1 = score1
	_clock = clock_text
	_message = message
	(_board["vp"] as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE
	(_board["s0"] as Label).text = str(score0)
	(_board["s1"] as Label).text = str(score1)
	(_board["clock"] as Label).text = clock_text
	(_board["msg"] as Label).text = message
	(_board["msg"] as Label).visible = message != ""
	(_board["mid"] as Control).visible = message == ""


## Faixa de LED na frente da arquibancada, com o nome do campeonato correndo.
func _build_led_ring() -> void:
	var per := perimeter(FIRST_OFFSET - 0.05)
	var pts: Array = per[0]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var total := 0.0
	var lens := [0.0]
	for j in pts.size():
		total += (pts[j] as Vector2).distance_to(pts[(j + 1) % pts.size()])
		lens.append(total)
	var y0 := FIRST_HEIGHT - 1.15
	var y1 := FIRST_HEIGHT - 0.1
	for j in pts.size():
		var a: Vector2 = pts[j]
		var b: Vector2 = pts[(j + 1) % pts.size()]
		var mid := Vector3((a.x + b.x) * 0.5, 1.0, (a.y + b.y) * 0.5)
		if _behind_goal(mid):
			continue
		var u0: float = lens[j] / total
		var u1: float = lens[j + 1] / total
		for v in [[a, u0, y0, 1.0], [b, u1, y0, 1.0], [b, u1, y1, 0.0], [a, u0, y0, 1.0], [b, u1, y1, 0.0], [a, u0, y1, 0.0]]:
			var pp: Vector2 = v[0]
			st.set_uv(Vector2(v[1], v[3]))
			st.add_vertex(Vector3(pp.x, v[2], pp.y))
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sh := Shader.new()
	sh.code = LED_SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("text_tex", _text_texture("FARIAS LEAGUE   ★   ", Vector2i(512, 64), 40))
	m.set_shader_parameter("repeat_x", total / 9.0)
	m.set_shader_parameter("blue", Car.TEAM_COLORS[0])
	m.set_shader_parameter("orange", Car.TEAM_COLORS[1])
	mi.material_override = m
	_led_mat = m
	add_child(mi)


var _led_mat: ShaderMaterial


## Texto branco em fundo transparente, desenhado uma vez numa textura.
func _text_texture(text: String, size: Vector2i, font_size: int) -> Texture2D:
	var vp := SubViewport.new()
	vp.disable_3d = true
	vp.size = size
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var l := Label.new()
	l.text = text
	l.size = Vector2(size)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", font_size)
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Arial"])
	f.font_weight = 800
	l.add_theme_font_override("font", f)
	vp.add_child(l)
	add_child(vp)
	return vp.get_texture()


## Telões em cima das arquibancadas atrás dos gols, com placar e relógio.
func _build_screens() -> void:
	for side in [1.0, -1.0]:
		var w := 30.0
		var h := w * 340.0 / 800.0
		# moldura
		var frame := MeshInstance3D.new()
		var fb := BoxMesh.new()
		fb.size = Vector3(w + 1.0, h + 1.0, 0.6)
		frame.mesh = fb
		var fm := StandardMaterial3D.new()
		fm.albedo_color = Color(0.04, 0.045, 0.06)
		fm.metallic = 0.6
		fm.roughness = 0.4
		frame.material_override = fm
		frame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var z: float = side * (RL.ARENA_HALF_Z + RL.GOAL_DEPTH + 1.5)
		var y := 14.6
		frame.position = Vector3(0, y, z + side * 0.35)
		add_child(frame)
		var screen := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(w, h)
		screen.mesh = q
		var sm := StandardMaterial3D.new()
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_attach_board(screen, sm)
		screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		screen.position = Vector3(0, y, z)
		screen.rotation.y = 0.0 if side < 0.0 else PI   # virado para o centro do campo
		add_child(screen)
		# suportes até a cobertura
		for sx in [-1.0, 1.0]:
			var rod := MeshInstance3D.new()
			var rb := BoxMesh.new()
			rb.size = Vector3(0.3, 6.0, 0.3)
			rod.mesh = rb
			rod.material_override = fm
			rod.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			rod.position = Vector3(sx * w * 0.4, y + h * 0.5 + 3.0, z + side * 0.35)
			rod.scale.y = 2.0
			add_child(rod)
	set_board(0, 0, "5:00")


## Os dois telões mostram a mesma imagem, inclusive no replay.
func _attach_board(screen: MeshInstance3D, material: StandardMaterial3D) -> void:
	if _board.is_empty():
		var vp := SubViewport.new()
		vp.disable_3d = true
		vp.size = Vector2i(800, 340)
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		add_child(vp)
		_board = _board_ui()
		vp.add_child(_board["root"])
		_board["vp"] = vp
	_boards.append(screen)
	material.albedo_texture = (_board["vp"] as SubViewport).get_texture()
	material.albedo_color = Color(1.25, 1.25, 1.25)
	screen.material_override = material


func _board_ui() -> Dictionary:
	var root := Control.new()
	root.size = Vector2(800, 340)
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.03, 0.07)
	bg.size = root.size
	root.add_child(bg)
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Arial"])
	f.font_weight = 800
	var mk := func(text: String, size: int, color: Color, pos: Vector2, w: float) -> Label:
		var l := Label.new()
		l.text = text
		l.position = pos
		l.size = Vector2(w, size * 1.3)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_override("font", f)
		l.add_theme_font_size_override("font_size", size)
		l.add_theme_color_override("font_color", color)
		root.add_child(l)
		return l
	# faixas dos times
	for k in 2:
		var stripe := ColorRect.new()
		stripe.color = (Car.TEAM_COLORS[k] as Color).darkened(0.25)
		stripe.position = Vector2(20 + k * 520, 60)
		stripe.size = Vector2(240, 220)
		root.add_child(stripe)
	mk.call("FARIAS LEAGUE", 34, Color(1, 1, 1, 0.85), Vector2(0, 8), 800)
	var s0: Label = mk.call("0", 150, Color.WHITE, Vector2(20, 70), 240)
	var s1: Label = mk.call("0", 150, Color.WHITE, Vector2(540, 70), 240)
	var mid := Control.new()
	root.add_child(mid)
	var clock: Label = mk.call("5:00", 84, Color(1, 0.85, 0.3), Vector2(260, 120), 280)
	clock.reparent(mid)
	var msg: Label = mk.call("", 110, Color.WHITE, Vector2(260, 100), 280)
	msg.add_theme_color_override("font_outline_color", Color(1, 0.6, 0.1))
	msg.add_theme_constant_override("outline_size", 10)
	return {"root": root, "s0": s0, "s1": s1, "clock": clock, "msg": msg, "mid": mid}


## Bandeiras dos times penduradas na cobertura, em volta do estádio.
func _build_flags() -> void:
	var top := _row(ROWS)
	var roof_y := top.y + 5.0
	var per := perimeter(top.x - 3.0)
	var pts: Array = per[0]
	var nrm: Array = per[1]
	var mats := []
	for k in 2:
		var m := StandardMaterial3D.new()
		m.albedo_color = Car.TEAM_COLORS[k]
		m.emission_enabled = true
		m.emission = Car.TEAM_COLORS[k]
		m.emission_energy_multiplier = 0.35
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.roughness = 0.8
		mats.append(m)
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.92, 0.94, 1.0)
	white.cull_mode = BaseMaterial3D.CULL_DISABLED
	var flags := [[], []]
	var stripes: Array[Transform3D] = []
	for j in range(1, pts.size(), 3):
		var p: Vector2 = pts[j]
		var n: Vector2 = nrm[j]
		var pos := Vector3(p.x, roof_y - 2.6, p.y)
		if _behind_goal(Vector3(p.x, 1.0, p.y)) or absf(p.x) < 13.0 and absf(p.y) > RL.ARENA_HALF_Z:
			continue   # não tapa os telões
		var team := 0 if p.y > 0.0 else 1
		var facing := Basis.looking_at(Vector3(n.x, 0, n.y), Vector3.UP)
		var xf := Transform3D(facing * Basis(Vector3.UP, PI * 0.5), pos)
		flags[team].append(xf)
		stripes.append(xf.translated_local(Vector3(0, 0.6, 0.01)))
	var q := QuadMesh.new()
	q.size = Vector2(1.6, 4.2)
	for team in 2:
		_add_instances(q, mats[team], flags[team])
	var sq := QuadMesh.new()
	sq.size = Vector2(1.62, 0.45)
	_add_instances(sq, white, stripes)


## As peças fixas do mesmo material compartilham uma malha e uma chamada de desenho.
func _add_instances(mesh: Mesh, material: Material, xforms: Array) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var group := MultiMeshInstance3D.new()
	group.multimesh = mm
	group.material_override = material
	group.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(group)


## Feixes de luz dos refletores (cones transparentes que balançam devagar).
func _build_beams() -> void:
	var top := _row(ROWS)
	var roof_y := top.y + 5.0
	var sh := Shader.new()
	sh.code = BEAM_SHADER
	var spots := [Vector2(-0.7, -0.75), Vector2(0.7, -0.75), Vector2(-0.7, 0.75), Vector2(0.7, 0.75),
		Vector2(-1.0, 0.0), Vector2(1.0, 0.0), Vector2(0.0, -1.0), Vector2(0.0, 1.0)]
	for k in spots.size():
		var s: Vector2 = spots[k]
		var pos := Vector3(s.x * (RL.ARENA_HALF_X + 8.0), roof_y - 1.0, s.y * (RL.ARENA_HALF_Z + 8.0))
		var pivot := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = 6.0
		cone.bottom_radius = 0.5
		cone.height = 40.0
		cone.cap_top = false
		cone.cap_bottom = false
		cone.radial_segments = 20
		var m := ShaderMaterial.new()
		m.shader = sh
		var tint := Color(1.0, 0.95, 0.85)
		if k >= 6:
			tint = Car.TEAM_COLORS[0 if s.y > 0.0 else 1].lightened(0.4)
		m.set_shader_parameter("tint", tint)
		m.set_shader_parameter("strength", 0.07)   # mais forte que isso, manchava o vidro e o teto
		# o cone sai do refletor (topo) e desce em direção ao campo
		var holder := MeshInstance3D.new()
		add_child(holder)
		holder.look_at_from_position(pos, Vector3(0, 0, 0), Vector3.UP)
		pivot.mesh = cone
		pivot.material_override = m
		pivot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pivot.position = Vector3(0, 20.0, 0)
		var swing := MeshInstance3D.new()   # nó que balança
		holder.add_child(swing)
		swing.rotation.x = deg_to_rad(-90.0)
		swing.add_child(pivot)
		_beams.append(swing)

## Pontos ao longo de um retângulo de cantos arredondados afastado "o" metros da parede.
## Mesmo número de pontos para qualquer afastamento, então dá para ligar uma fileira à outra.
## Devolve [posições Vector2(x, z), normais para fora].
static func perimeter(o: float) -> Array:
	var R := RL.ARENA_CORNER_RADIUS
	var hx := RL.ARENA_HALF_X
	var hz := RL.ARENA_HALF_Z
	var pts: Array[Vector2] = []
	var nrm: Array[Vector2] = []
	var corners := [Vector2(hx - R, hz - R), Vector2(-(hx - R), hz - R), Vector2(-(hx - R), -(hz - R)), Vector2(hx - R, -(hz - R))]
	const ARC := 10
	for k in 4:
		var a0 := k * PI * 0.5
		var c: Vector2 = corners[k]
		# Arco do canto
		for i in ARC:
			var a := a0 + (i / float(ARC)) * PI * 0.5
			var n := Vector2(cos(a), sin(a))
			pts.append(c + n * (R + o))
			nrm.append(n)
		# Reta até o próximo canto
		var a1 := a0 + PI * 0.5
		var n1 := Vector2(cos(a1), sin(a1))
		var c2: Vector2 = corners[(k + 1) % 4]
		var steps := int(c.distance_to(c2) / 4.0)
		for i in steps:
			var t := i / float(steps)
			pts.append(c.lerp(c2, t) + n1 * (R + o))
			nrm.append(n1)
	return [pts, nrm]


static func _behind_goal(p: Vector3) -> bool:
	return absf(p.x) < RL.GOAL_HALF_WIDTH + 1.2 and absf(p.z) > RL.ARENA_HALF_Z \
		and p.y < RL.GOAL_HEIGHT + 1.6


func _row(i: int) -> Vector2:
	return Vector2(FIRST_OFFSET + i * ROW_DEPTH, FIRST_HEIGHT + i * ROW_RISE)


func _build_stands() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := []
	for i in ROWS + 1:
		rows.append(perimeter(_row(i).x))
	var n: int = rows[0][0].size()
	for i in ROWS:
		var r := _row(i)
		var r2 := _row(i + 1)
		var a: Array = rows[i]
		var b: Array = rows[i + 1]
		for j in n:
			var j2 := (j + 1) % n
			var pa: Vector2 = a[0][j]
			var pa2: Vector2 = a[0][j2]
			var pb: Vector2 = b[0][j]
			var pb2: Vector2 = b[0][j2]
			var mid := Vector3((pa.x + pb2.x) * 0.5, r.y, (pa.y + pb2.y) * 0.5)
			if _behind_goal(mid):
				continue
			var shade := 0.85 + 0.15 * float(i % 2)
			# Piso do degrau
			_quad(st, Vector3(pa.x, r.y, pa.y), Vector3(pa2.x, r.y, pa2.y), Vector3(pb2.x, r.y, pb2.y), Vector3(pb.x, r.y, pb.y), Color(0.16, 0.17, 0.21) * shade, Vector3.UP)
			# Espelho (parte vertical) até o próximo degrau
			var nn: Vector2 = a[1][j]
			_quad(st, Vector3(pb.x, r.y, pb.y), Vector3(pb2.x, r.y, pb2.y), Vector3(pb2.x, r2.y, pb2.y), Vector3(pb.x, r2.y, pb.y), Color(0.09, 0.1, 0.13), Vector3(-nn.x, 0, -nn.y))
			# Frente da arquibancada (do chão até o primeiro degrau), com faixa colorida
			if i == 0:
				var team := Car.TEAM_COLORS[0] if pa.y > 0.0 else Car.TEAM_COLORS[1]
				_quad(st, Vector3(pa.x, 0.0, pa.y), Vector3(pa2.x, 0.0, pa2.y), Vector3(pa2.x, r.y, pa2.y), Vector3(pa.x, r.y, pa.y), team * 0.35, Vector3(-nn.x, 0, -nn.y))
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.95
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, n: Vector3) -> void:
	st.set_color(col)
	st.set_normal(n)
	for v in [a, b, c, a, c, d]:
		st.add_vertex(v)


## Um torcedor: corpo, cabeça. Bem simples, porque são milhares.
func _person_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_box(st, Vector3(0, 0.55, 0), Vector3(0.46, 1.0, 0.3), Color.WHITE)        # corpo (cor da camisa)
	_box(st, Vector3(0, 1.22, 0), Vector3(0.24, 0.26, 0.24), Color(1.6, 1.3, 1.1))  # cabeça (tom de pele aproximado)
	st.generate_normals()
	st.index()
	return st.commit()


func _box(st: SurfaceTool, c: Vector3, s: Vector3, col: Color) -> void:
	var h := s * 0.5
	var v := [
		c + Vector3(-h.x, -h.y, -h.z), c + Vector3(h.x, -h.y, -h.z), c + Vector3(h.x, h.y, -h.z), c + Vector3(-h.x, h.y, -h.z),
		c + Vector3(-h.x, -h.y, h.z), c + Vector3(h.x, -h.y, h.z), c + Vector3(h.x, h.y, h.z), c + Vector3(-h.x, h.y, h.z)]
	var faces := [[0, 3, 2, 1], [4, 5, 6, 7], [0, 4, 7, 3], [1, 2, 6, 5], [3, 7, 6, 2], [0, 1, 5, 4]]
	st.set_color(col)
	for f in faces:
		for k in [0, 1, 2, 0, 2, 3]:
			st.add_vertex(v[f[k]])


func _build_crowd() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var xforms: Array[Transform3D] = []
	for i in ROWS:
		var r := _row(i)
		var o := r.x + ROW_DEPTH * 0.45
		var per := perimeter(o)
		var pts: Array = per[0]
		var nrm: Array = per[1]
		for j in pts.size():
			var p0: Vector2 = pts[j]
			var p1: Vector2 = pts[(j + 1) % pts.size()]
			var nn: Vector2 = nrm[j]
			var seg := p0.distance_to(p1)
			var count := int(seg / SEAT_SPACING)
			for k in count:
				if rng.randf() < 0.12:
					continue  # lugar vazio
				var p2 := p0.lerp(p1, (k + rng.randf_range(0.3, 0.7)) / float(count))
				var pos := Vector3(p2.x, r.y, p2.y)
				if _behind_goal(pos):
					continue
				var face := Vector3(-nn.x, 0, -nn.y)
				var basis := Basis.looking_at(face, Vector3.UP).scaled(Vector3.ONE * rng.randf_range(0.9, 1.08))
				xforms.append(Transform3D(basis, pos))
	_spawn_crowd(xforms, _person_mesh(), rng, _far_person_mesh())


## Nas arquibancadas distantes ou na qualidade Baixa, dois retângulos formam a silhueta.
func _far_person_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for part in [[Rect2(-0.25, 0.0, 0.5, 1.05), Color.WHITE], [Rect2(-0.13, 1.09, 0.26, 0.28), Color(1.6, 1.3, 1.1)]]:
		var r: Rect2 = part[0]
		st.set_color(part[1])
		st.set_normal(Vector3.FORWARD)
		for c in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
			st.add_vertex(Vector3(r.position.x + r.size.x * c.x, r.position.y + r.size.y * c.y, 0))
	st.index()
	return st.commit()


## Desenha a torcida nos lugares dados, com a camisa puxando para a cor do time daquele lado.
func _spawn_crowd(xforms: Array[Transform3D], person: Mesh, rng: RandomNumberGenerator, simple: Mesh = null) -> void:
	_crowd_full = person
	_crowd_simple = simple if simple != null else person
	var colors: Array[Color] = []
	var custom: Array[Color] = []
	var neutral := [Color(0.9, 0.9, 0.9), Color(0.15, 0.15, 0.18), Color(0.8, 0.15, 0.15), Color(0.2, 0.6, 0.3), Color(0.95, 0.8, 0.2), Color(0.5, 0.3, 0.6)]
	for xf in xforms:
		var team_side := 0 if xf.origin.z > 0.0 else 1
		var c: Color
		var roll := rng.randf()
		if roll < 0.55:
			c = Car.TEAM_COLORS[team_side].lightened(rng.randf_range(0.0, 0.3))
		elif roll < 0.7:
			c = Car.TEAM_COLORS[1 - team_side].lightened(rng.randf_range(0.0, 0.3))
		else:
			c = neutral[rng.randi() % neutral.size()]
		colors.append(c)
		custom.append(Color(rng.randf(), rng.randf(), rng.randf_range(0.5, 1.0), 0))
	_crowd_size = xforms.size()
	# Ordem embaralhada: nas qualidades menores só os primeiros são desenhados, e assim os
	# lugares vazios ficam espalhados em vez de sumir com as fileiras de cima.
	var order := range(xforms.size())
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: int = order[i]
		order[i] = order[j]
		order[j] = tmp
	var sh := Shader.new()
	sh.code = CROWD_SHADER
	_crowd_mat = ShaderMaterial.new()
	_crowd_mat.shader = sh
	# A Godot descarta um MultiMesh inteiro por vez. Setores independentes
	# evitam processar a arquibancada de trás. Os índices continuam na ordem
	# original para que trocar a qualidade mantenha exatamente os mesmos lugares.
	for i in CROWD_SECTORS:
		_ranks.append(PackedInt32Array())
	for i in order.size():
		var p := xforms[order[i]].origin
		var sector := floori(atan2(p.z, p.x) * CROWD_SECTORS / TAU)
		_ranks[posmod(sector, CROWD_SECTORS)].append(i)
	for ranks in _ranks:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = person
		mm.instance_count = ranks.size()
		for i in ranks.size():
			var src: int = order[ranks[i]]
			mm.set_instance_transform(i, xforms[src])
			mm.set_instance_color(i, colors[src])
			mm.set_instance_custom_data(i, custom[src])
		_sections.append(mm)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = _crowd_mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.extra_cull_margin = 1.5  # inclui os pulos do shader da torcida
		add_child(mmi)


## Piso de fora, parede do fundo, cobertura e refletores.
func _build_shell() -> void:
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.05, 0.055, 0.07)
	dark.roughness = 1.0
	var top := _row(ROWS)
	var ext := Vector2(RL.ARENA_HALF_X + top.x + 2.0, RL.ARENA_HALF_Z + top.x + 2.0)
	# Piso externo (abaixo do chão da arena, que cobre por dentro)
	_box_node(Vector3(ext.x * 2.0, 0.2, ext.y * 2.0), Vector3(0, -0.15, 0), dark)
	# Volume atrás dos gols (onde ficam as caixas dos gols)
	# (só em volta da caixa do gol, sem tapar a boca do gol)
	var gw := RL.GOAL_HALF_WIDTH * 2.0 + 2.4
	var gh := RL.GOAL_HEIGHT + 1.6
	var gd := RL.GOAL_DEPTH + 3.0
	for side in [1.0, -1.0]:
		var zc: float = side * (RL.ARENA_HALF_Z + 0.3 + gd * 0.5)
		var layer := GameCamera.BLUE_GOAL if side > 0.0 else GameCamera.ORANGE_GOAL
		_box_node(Vector3(gw, gh - RL.GOAL_HEIGHT - 0.05, gd), Vector3(0, (gh + RL.GOAL_HEIGHT + 0.05) * 0.5, zc), dark).layers = layer
		_box_node(Vector3(gw, gh, 0.6), Vector3(0, gh * 0.5, side * (RL.ARENA_HALF_Z + RL.GOAL_DEPTH + 0.6)), dark)
		for sx in [1.0, -1.0]:
			_box_node(Vector3(0.6, gh, gd), Vector3(sx * (RL.GOAL_HALF_WIDTH + 0.6), gh * 0.5, zc), dark).layers = layer
	# Cobertura
	var roof_y := top.y + 5.0
	_box_node(Vector3(ext.x * 2.0, 0.4, ext.y * 2.0), Vector3(0, roof_y, 0), dark)
	# Faixa de refletores embaixo da cobertura, contornando o estádio
	var lamp := StandardMaterial3D.new()
	lamp.albedo_color = Color(1, 1, 1)
	lamp.emission_enabled = true
	lamp.emission = Color(1.0, 0.96, 0.88)
	lamp.emission_energy_multiplier = 2.5
	var per := perimeter(top.x - 1.0)
	var pts: Array = per[0]
	var lamps: Array[Transform3D] = []
	for j in range(0, pts.size(), 2):
		var p: Vector2 = pts[j]
		var q: Vector2 = pts[(j + 1) % pts.size()]
		var size := Vector3(0.5, 0.25, maxf(p.distance_to(q) * 0.7, 0.5))
		var pos := Vector3((p.x + q.x) * 0.5, roof_y - 0.4, (p.y + q.y) * 0.5)
		var facing := Basis.looking_at(Vector3(q.x, pos.y + 0.001, q.y) - pos, Vector3.UP)
		lamps.append(Transform3D(facing * Basis.from_scale(size), pos))
	_add_instances(BoxMesh.new(), lamp, lamps)
	# Luz que ilumina a torcida
	for side in [1.0, -1.0]:
		for axis in [0, 1]:
			var l := OmniLight3D.new()
			l.light_energy = 1.4
			l.omni_range = 45.0
			l.light_color = Color(1.0, 0.95, 0.85)
			l.position = Vector3(side * (RL.ARENA_HALF_X + 10.0), roof_y - 2.0, 0) if axis == 0 else Vector3(0, roof_y - 2.0, side * (RL.ARENA_HALF_Z + 10.0))
			l.shadow_enabled = false
			add_child(l)


func _box_node(size: Vector3, p: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = p
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi
