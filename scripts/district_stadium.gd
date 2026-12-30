class_name DistrictStadium
extends Stadium
## Distrito 13. As construções ficam além da pista para preservar a visão
## da câmera quando o carro sobe pelas paredes. As peças pequenas usam um lote.
const METAL := Color(.034,.043,.068)
const TAR := Color(.012,.017,.031)
const CONCRETE := Color(.102,.102,.123)
const RUST := Color(.29,.066,.022)
const SODIUM := Color(3.5,1.15,.18)
const NEON := Color(.08,1.85,3.05)
const RED := Color(3.5,.025,.04)
const LEMON := Color(.8,.38,.026)
const SKY_SHADER := preload("res://assets/shaders/district_sky.gdshader")
static var _noise: Texture2D
var _fire: DistrictFire
var _pieces: Array[Transform3D] = []
var _colors := PackedColorArray()
var _frame := Transform3D.IDENTITY
var _labels: Array[Label3D] = []


static func noise_texture() -> Texture2D:
	if _noise == null:
		var noise := FastNoiseLite.new()
		noise.frequency = .042
		noise.fractal_octaves = 5
		noise.seed = 1999
		var image := noise.get_seamless_image(256, 256, false, false, .2)
		image.generate_mipmaps()
		_noise = ImageTexture.create_from_image(image)
	return _noise


static func light_world(env: Environment) -> void:
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = SKY_SHADER
	sky_mat.set_shader_parameter("clouds", noise_texture())
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("a3b4e1")
	env.ambient_light_energy = .68
	env.glow_intensity = .88
	env.fog_enabled = true
	env.fog_light_color = Color("62536a")
	env.fog_density = .0032
	env.fog_sky_affect = .17


func _build() -> void:
	var city := DistrictBlocks.new()
	add_child(city)
	city.build()
	_fire = DistrictFire.new()
	add_child(_fire)
	_fire.build(city.fires)
	var bridge := DistrictOverpass.new()
	add_child(bridge)
	bridge.build()
	_part(Vector3(0,-.59,0), Vector3(196,.7,209), TAR)
	for side in [-1,1]:
		_frame = Transform3D(Basis(Vector3.UP, 0 if side < 0 else PI), Vector3(0,0,side*51.7))
		_tunnel(side > 0)
		for x in [-34,-25,-16,16,25,34]:
			_bays(x)
		_poles()
	_frame = Transform3D(Basis(Vector3.UP,-PI*.5),Vector3(47,0,0))
	_service()
	_poles()
	_frame = Transform3D.IDENTITY
	_crane(Vector3(-35,0,-57))
	_finish_batch()


func _apply_quality() -> void:
	if _fire:
		_fire.apply_quality()
	set_process(false)


func set_board(_a: int, _b: int, _time_text: String, _msg := "") -> void:
	# O placar fica no HUD. O bairro não tem arquibancada ou telões de estádio.
	pass


func _part(p: Vector3, s: Vector3, c: Color, basis := Basis.IDENTITY) -> void:
	_pieces.append(_frame * Transform3D(basis.scaled_local(s),p))
	_colors.append(c)


func _bar(a: Vector3, b: Vector3, w: float, c: Color) -> void:
	var axis := (b-a).normalized()
	var up := Vector3.RIGHT if absf(axis.y) > .98 else Vector3.UP
	_part((a+b)*.5, Vector3(w,w,a.distance_to(b)), c, Basis.looking_at(axis,up))


func _letter(caption: String, pos: Vector3, width: float, color: Color) -> void:
	var l := Label3D.new()
	l.text = caption
	l.font_size = 132
	l.pixel_size = width / maxf(1,ThemeDB.fallback_font.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,132).x)
	l.outline_size = 5
	l.outline_modulate = Color(.028,.014,.036)
	l.modulate = color
	l.shaded = false
	l.double_sided = false
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	l.transform = _frame * Transform3D(Basis.IDENTITY,pos)
	add_child(l)
	_labels.append(l)


func _tunnel(blue: bool) -> void:
	var trim := NEON if blue else SODIUM
	for side in [-1,1]:
		_part(Vector3(10.1*side,3,-1.8), Vector3(1.6,7.6,3.2), METAL)
		_part(Vector3(9.7*side,3.4,-.12), Vector3(.16,6.1,.18), trim)
		for j in 8:
			_part(Vector3(10.23*side,.45+j*.71,-.16), Vector3(.74,.28,.14), LEMON, Basis(Vector3.BACK,.37*side))
	_part(Vector3(0,7.65,-1.82),Vector3(22,2.4,3.1),METAL)
	_part(Vector3(0,6.62,-.12),Vector3(19.6,.14,.25),trim)
	_part(Vector3(0,8.94,-1.6),Vector3(22,.2,3.4),CONCRETE)
	for i in [-8, -5, 5, 8]:
		_part(Vector3(i,9.32,-1.6),Vector3(.18,.6,.18),TAR)
		_part(Vector3(i,9.74,-1.6),Vector3(.23,.32,.23),RED)
	_letter("D I S T R I T O    /    1 3",Vector3(0,7.73,-.12),12.8,Color("ffe4a0") if not blue else Color("98edff"))


func _bays(x: int) -> void:
	var depth := -6.8 if abs(x) > 30 else -4.3
	var h := 3.45 + float(absi(x) % 3) * .67
	var trim := SODIUM if x>0 else NEON
	_part(Vector3(x,h*.5-.3,depth-3),Vector3(8.95,h+.75,6),METAL)
	_part(Vector3(x,h,depth-2.7),Vector3(9.12,.22,6.8),CONCRETE)
	_part(Vector3(x,1.8,depth),Vector3(5.8,3.6,.14),TAR)
	for k in 13:
		_part(Vector3(x,.2+k*.24,depth+.13),Vector3(5.65,.215,.085),Color(.065,.076,.104))
	_part(Vector3(x,3.49,depth+.2),Vector3(1.9,.1,.3),trim)
	_part(Vector3(x-3.7,h*.5,depth+.18),Vector3(.12,h,.2),RUST)
	_part(Vector3(x-1.5,h+.66,depth-1.6),Vector3(2.6,1.15,1.9),METAL)
	for j in 4:
		_part(Vector3(x-2.5+j*.6,h+.67,depth-.63),Vector3(.27,.67,.08),TAR)


func _service() -> void:
	# Oficina e posto, na lateral oposta ao elevado.
	for x in [-33,-24,24,33]:
		_bays(x)
	for x in [-12,-4,4,12]:
		_part(Vector3(x,2.2,0),Vector3(.4,5.2,.42),CONCRETE)
		_part(Vector3(x,1.1,0),Vector3(2.05,2.7,1.05),RUST)
		_part(Vector3(x,1.8,.55),Vector3(1.8,.83,.08),METAL)
		_part(Vector3(x,1.9,.62),Vector3(1.3,.22,.035),NEON)
	_part(Vector3(0,5.03,0),Vector3(33,1.05,6.5),TAR)
	for y in [4.62,5.35]:
		_part(Vector3(0,y,3.28),Vector3(33,.13,.12),RED)
	_part(Vector3(0,4.48,2.25),Vector3(32,.12,.5),NEON)
	_part(Vector3(-4,6.34,2.2),Vector3(17.6,2.45,.4),METAL)
	_letter("FARIAS   •   AUTO",Vector3(-4,6.37,2.5),15.5,Color("ffd7ad"))
	_part(Vector3(18,5.7,-.7),Vector3(.75,12,.75),TAR)
	_part(Vector3(18,10,0),Vector3(4.8,5.3,1.3),METAL)
	_part(Vector3(18,10,.68),Vector3(4.25,4.75,.18),RUST)
	_letter("13",Vector3(18,10.42,.87),3.0,Color("ffedbb"))
	_letter("G A S",Vector3(18,8.5,.87),2.6,Color("ffe68a"))
	for y in [7.6,12.4]:
		_part(Vector3(18,y,.82),Vector3(4.5,.12,.14),SODIUM)


func _poles() -> void:
	for i in 6:
		var x := -38.0 + i * 15.2
		var a := Vector3(x,9.5,-.25)
		_part(Vector3(x,4.65,-.25),Vector3(.155,10,.155),TAR)
		_part(a,Vector3(1.55,.18,.15),METAL)
		_bar(a-Vector3.UP*2.3,a+Vector3(0,-1.55,1.7),.13,METAL)
		_part(a+Vector3(0,-1.55,1.95),Vector3(.44,.24,.94),TAR)
		_part(a+Vector3(0,-1.69,1.95),Vector3(.36,.09,.82),SODIUM)
		if i == 5:
			continue
		for line in 2:
			var last := a-Vector3.UP*line*.52
			for k in range(1,9):
				var t := float(k)/8.
				var pt := a+Vector3(15.2*t,-line*.52-(.85+line*.38)*sin(PI*t),0)
				_bar(last,pt,.052,TAR)
				last=pt


func _crane(base: Vector3) -> void:
	_frame = Transform3D(Basis(Vector3.UP,.25),base)
	for i in 11:
		for x in [-1,1]:
			_part(Vector3(x,1.5+3*i,0), Vector3(.22,3,.22),RUST)
			_bar(Vector3(x,i*3,0),Vector3(-x,i*3+3,0),.11,LEMON)
	_part(Vector3(0,33,0),Vector3(3.9,2.2,3.1),METAL)
	_part(Vector3(.6,33.3,1.58),Vector3(2.3,.75,.09),SODIUM)
	for y in [34.25,35.6]:
		_part(Vector3(7,y,0),Vector3(36,.2,.26),LEMON)
	for j in 18:
		var x := j*2.-11
		_bar(Vector3(x,34.2,0),Vector3(x+1,35.6,0),.14,RUST)
		_bar(Vector3(x+1,35.6,0),Vector3(x+2,34.2,0),.14,RUST)
	_bar(Vector3(-10,35.6,0),Vector3(0,40,0),.12,METAL)
	_bar(Vector3(0,40,0),Vector3(24,35.6,0),.12,METAL)
	_bar(Vector3(0,35,0),Vector3(0,40,0),.4,RUST)
	_part(Vector3(25,35.6,0),Vector3(.45,.45,.45),RED)
	_bar(Vector3(20,34.2,0),Vector3(20,21,0),.073,TAR)
	_part(Vector3(20,21,0),Vector3(.7,1.2,.65),LEMON)
	_frame = Transform3D.IDENTITY


func _finish_batch() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	var box := BoxMesh.new()
	box.material = mat
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = box
	batch.instance_count = _pieces.size()
	for k in _pieces.size():
		batch.set_instance_transform(k,_pieces[k])
		batch.set_instance_color(k,_colors[k])
	var item := MultiMeshInstance3D.new()
	item.multimesh = batch
	item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(item)
	_pieces.clear()
	_colors.clear()
