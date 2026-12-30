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
render_mode unshaded, cull_disabled, shadows_disabled;
uniform float excite = 0.0;
varying vec3 cloth;
void vertex() {
	// UV.x marca a peça e UV.y identifica o lado de cada braço.
	float phase = INSTANCE_CUSTOM.x * 6.283185;
	float tempo = TIME * (1.75 + INSTANCE_CUSTOM.y);
	float wave = sin(tempo + phase);
	float energy = excite * INSTANCE_CUSTOM.z;
	float jump = max(0.0, sin(2.8 * tempo + phase)) * energy;
	float pose = INSTANCE_CUSTOM.w;
	vec3 face = mix(vec3(.20,.067,.032), vec3(1.,.64,.39), pose);
	vec3 hair = mix(vec3(.025,.018,.019), vec3(.37,.166,.047), pow(INSTANCE_CUSTOM.y, 5.));
	vec3 jersey = COLOR.rgb;
	vec3 tint = jersey;
	if (UV.x < .5) {
		tint = vec3(.032,.045,.087);
	} else if (UV.x > 1.5 && UV.x < 2.5) {
		tint = face;
	} else if (UV.x > 2.5 && UV.x < 3.5) {
		tint = hair;
	} else if (UV.x > 3.5) {
		tint = mix(jersey, vec3(1.), .84);
	}
	if (abs(UV.y) > .5) {
		float s = UV.y;
		vec2 shoulder = vec2(.195 * s, 1.265);
		float cheer = smoothstep(.52, .93, sin(tempo*.72 + phase + s*.58));
		float lift = max(energy, cheer * step(.51, INSTANCE_CUSTOM.z));
		float angle = s * (.26 + 2.47*lift + .14*wave);
		vec2 rot = vec2(cos(angle),sin(angle));
		VERTEX.xy = shoulder + mat2(rot, vec2(-rot.y,rot.x)) * (VERTEX.xy-shoulder);
	}
	VERTEX.x += wave * (.037 + .05*energy) * VERTEX.y;
	VERTEX.y *= 1.0 + .018 * wave;
	VERTEX.y += jump * .38;
	// As pessoas continuam voltadas para o gramado. Evita silhuetas
	// finas demais quando o carro passa junto à arquibancada.
	vec3 to_camera = normalize(CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz);
	float yaw = clamp(dot(to_camera,normalize(MODEL_MATRIX[0].xyz)), -.84, .84);
	VERTEX.z += VERTEX.x * yaw * .78;
	cloth = tint * (.74 + .24 * clamp(VERTEX.y,0.,1.) + .1*wave);
}
void fragment() {
	ALBEDO = cloth;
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


func _apply_quality() -> void:
	var limit := int(_crowd_size * float(Quality.value("crowd")))
	for i in _sections.size():
		_sections[i].mesh = _crowd_simple if Quality.level == Quality.LOW else _crowd_full
		_sections[i].visible_instance_count = _ranks[i].bsearch(limit)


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
		# suportes laterais do telão
		for sx in [-1.0, 1.0]:
			var rod := MeshInstance3D.new()
			var rb := BoxMesh.new()
			rb.size = Vector3(.45, 10.8, .45)
			rod.mesh = rb
			rod.material_override = fm
			rod.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			rod.position = Vector3(sx * w * 0.4, 5.4, z + side * 0.35)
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
		var pos := Vector3(p.x, roof_y - 2.66, p.y)
		if _behind_goal(Vector3(p.x, 1.0, p.y)) or absf(p.x) < 13.0 and absf(p.y) > RL.ARENA_HALF_Z:
			continue   # não tapa os telões
		var team := 0 if p.y > 0.0 else 1
		var facing := Basis.looking_at(Vector3(n.x, 0, n.y), Vector3.UP)
		var xf := Transform3D(facing, pos)
		flags[team].append(xf)
		stripes.append(xf.translated_local(Vector3(0, 0.6, -0.025)))
	var q := QuadMesh.new()
	q.size = Vector2(2.85, 4.2)
	for team in 2:
		_add_instances(q, mats[team], flags[team])
	var sq := QuadMesh.new()
	sq.size = Vector2(2.86, .45)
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


## Faixas de largura variável formam a silhueta com um único material.
## O shader usa UV para distinguir camiseta, pele, cabelo, calça e mangas.
func _fan_band(st: SurfaceTool, piece: float, a: Vector3, b: Vector3, arm := 0.0) -> void:
	st.set_uv(Vector2(piece, arm))
	var l := Vector3(a.x - a.z, a.y, 0)
	var r := Vector3(a.x + a.z, a.y, 0)
	var tl := Vector3(b.x - b.z, b.y, 0)
	var tr := Vector3(b.x + b.z, b.y, 0)
	for v in [l, r, tr, l, tr, tl]:
		st.add_vertex(v)


func _person_mesh(simple := false) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.FORWARD)
	for sign_side: float in [-1., 1.]:
		var x := .195 * sign_side
		if simple:
			_fan_band(st, 2, Vector3(x, .71, .05), Vector3(x, 1.30, .073), sign_side)
		else:
			_fan_band(st, 0, Vector3(.14 * sign_side, .02, .062), Vector3(.088 * sign_side, .8, .096))
			_fan_band(st, 1, Vector3(x, 1.055, .076), Vector3(x, 1.32, .091), sign_side)
			_fan_band(st, 2, Vector3(x, .66, .053), Vector3(x, 1.055, .064), sign_side)
	if simple:
		_fan_band(st, 0, Vector3(0, .02, .14), Vector3(0, .76, .19))
		_fan_band(st, 1, Vector3(0, .72, .187), Vector3(0, 1.36, .25))
	else:
		_fan_band(st, 1, Vector3(0, .714, .185), Vector3(0, 1.15, .223))
		_fan_band(st, 4, Vector3(0, 1.15, .223), Vector3(0, 1.205, .225))
		_fan_band(st, 1, Vector3(0, 1.205, .225), Vector3(0, 1.31, .222))
		_fan_band(st, 1, Vector3(0, 1.31, .222), Vector3(0, 1.39, .08))
	_fan_band(st, 2, Vector3(0, 1.355, .073), Vector3(0, 1.585, .128))
	_fan_band(st, 3, Vector3(0, 1.585, .128), Vector3(0, 1.69, .097))
	st.index()
	return st.commit()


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
	_spawn_crowd(xforms, _person_mesh(), rng, _person_mesh(true))


## Desenha a torcida nos lugares dados, com a camisa puxando para a cor do time daquele lado.
func _spawn_crowd(xforms: Array[Transform3D], person: Mesh, rng: RandomNumberGenerator, simple: Mesh = null) -> void:
	_crowd_full = person
	_crowd_simple = simple if simple != null else person
	var colors: Array[Color] = []
	var custom: Array[Color] = []
	for xf in xforms:
		var p := xf.origin
		var blue := p.z > 0.
		var home := Color(.025, .19, .99) if blue else Color(1., .196, .018)
		var away := Color(.015, .049, .268) if blue else Color(.49, .045, .01)
		var panel := floori(atan2(p.z, p.x) * 56. / TAU)
		var roll := rng.randf()
		var c := home
		if roll < .13 or (posmod(panel, 9) == 4 and roll < .62):
			c = Color(.93, .95, 1.)
		elif roll > .78 or posmod(panel, 5) == 0:
			c = away
		else:
			c = home.lightened(rng.randf_range(.0, .13))
		colors.append(c)
		custom.append(Color(rng.randf(), rng.randf(), rng.randf_range(.43, 1.), rng.randf()))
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
	# Marquise só sobre o último setor. O centro fica livre para o céu.
	var roof_y := top.y + 5.0
	var outer: Array = perimeter(top.x + 2.)[0]
	var inner: Array = perimeter(top.x - 7.5)[0]
	var edge := SurfaceTool.new()
	edge.begin(Mesh.PRIMITIVE_TRIANGLES)
	var posts: Array[Transform3D] = []
	for j in outer.size():
		var k := (j + 1) % outer.size()
		var a := Vector3(inner[j].x, roof_y, inner[j].y)
		var b := Vector3(inner[k].x, roof_y, inner[k].y)
		var c := Vector3(outer[k].x, roof_y - 1.4, outer[k].y)
		var d := Vector3(outer[j].x, roof_y - 1.4, outer[j].y)
		var siding := Color(.25, .32, .44) if j % 2 else Color(.19, .25, .35)
		var team: Color = Car.TEAM_COLORS[0 if a.z > 0 else 1]
		var inward := (a - d).normalized()
		_quad(edge, a, b, c, d, siding, Vector3.DOWN)
		_quad(edge, a, b, b + Vector3.UP * .66, a + Vector3.UP * .66, team, inward)
		_quad(edge, a, b, b + Vector3.DOWN * .15, a + Vector3.DOWN * .15, Color.WHITE, inward)
		if j % 3 == 0:
			var pos := Vector3(d.x, d.y * .5, d.z)
			posts.append(Transform3D(Basis.from_scale(Vector3(.46, d.y, .46)), pos))
	_add_instances(BoxMesh.new(), dark, posts)
	var cover := MeshInstance3D.new()
	cover.mesh = edge.commit()
	var finish := StandardMaterial3D.new()
	finish.vertex_color_use_as_albedo = true
	finish.cull_mode = BaseMaterial3D.CULL_DISABLED
	finish.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cover.material_override = finish
	cover.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(cover)
	# Faixa de refletores embaixo da cobertura, contornando o estádio
	var lamp := StandardMaterial3D.new()
	lamp.albedo_color = Color(1, 1, 1)
	lamp.emission_enabled = true
	lamp.emission = Color(1.0, 0.96, 0.88)
	lamp.emission_energy_multiplier = 2.5
	var per := perimeter(top.x - 6.92)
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
