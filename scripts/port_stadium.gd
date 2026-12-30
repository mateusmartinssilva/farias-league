class_name PortStadium
extends DistrictStadium
## Pátio do Porto de Ferro. A carga jogável compartilha as caixas com a física.
## Cais, navio e pórticos ficam depois da parede transparente e da câmera.
const CARGO := preload("res://assets/shaders/port_cargo.gdshader")
const FACADE := preload("res://assets/shaders/district_windows.gdshader")
const COATS := [Color(.62,.082,.036), Color(.027,.32,.34), Color(.78,.31,.021),
	Color(.055,.155,.43), Color(.34,.058,.093), Color(.115,.295,.17)]
const CREAM := Color(.51,.52,.49)
const ORANGE := Color(.64,.107,.012)
const OCEAN := Color(.022,.049,.076)
const LAMP := Color(1.86,2.91,3.7)
const BERTH := PortLayout.HZ + 15.
const QUAY := PortLayout.HX + 18.

var _cargo_material: ShaderMaterial
var _fires: Array[Vector3] = []
var _rng := RandomNumberGenerator.new()
var _buildings := SurfaceTool.new()
var _tanks: Array[Transform3D] = []
var _tints := PackedColorArray()
static var _atlas: Texture2D


func _build() -> void:
	_rng.seed = 11142026
	_load_cargo()
	_buildings.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 4:
		var dist := BERTH if i % 2 == 0 else QUAY
		var rot := Basis(Vector3.UP, i * PI * .5)
		_frame = Transform3D(rot, -rot.z * dist)
		_city()
		for x in [-49., 49.]:
			_lights(x)
		if i == 0:
			_freighter()
		elif i == 2:
			_warehouse()
		else:
			_refinery(1 if i == 1 else -1)
	_finish_city()
	_finish_tanks()
	_frame = Transform3D.IDENTITY
	_part(Vector3(0,-.72,0), Vector3(141,1.18,165), CONCRETE)
	_part(Vector3(0,-2.35,0), Vector3(436,.34,436), OCEAN)
	_finish_batch()
	_fire = DistrictFire.new()
	add_child(_fire)
	_fire.build(_fires)


## O ponto fica desativado no menu, onde a câmera gira em torno da garagem.
func set_focus(pos: Vector3) -> void:
	_cargo_material.set_shader_parameter("focus", pos if pos.is_finite() else Vector3(0,-1000,0))


## Seis posições globais na ordem das câmeras locais. O shader escolhe a da vista atual.
func set_local_focus(positions: PackedVector3Array) -> void:
	_cargo_material.set_shader_parameter("local_focus", positions)


func _load_cargo() -> void:
	var count := 0
	for bounds: AABB in PortLayout.BOXES:
		count += roundi(bounds.size.y / 3.1)
	var mesh := BoxMesh.new()
	_cargo_material = ShaderMaterial.new()
	_cargo_material.shader = CARGO
	_cargo_material.set_shader_parameter("wear", DistrictStadium.noise_texture())
	_cargo_material.set_shader_parameter("stamps", _stamp_atlas())
	mesh.material = _cargo_material
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = mesh
	batch.instance_count = count
	var k := 0
	for i in PortLayout.BOXES.size():
		var bounds: AABB = PortLayout.BOXES[i]
		var rot := Basis(Vector3.UP, PI * .5 if bounds.size.z > bounds.size.x else 0.)
		var stacks := roundi(bounds.size.y / 3.1)
		var h := bounds.size.y / stacks
		var scale_box := Vector3(maxf(bounds.size.x,bounds.size.z),h,minf(bounds.size.x,bounds.size.z))
		for pile in stacks:
			var tint: Color = COATS[(i * 5 + pile * 3) % COATS.size()]
			var p := bounds.get_center()
			p.y = bounds.position.y + (pile + .5) * h
			batch.set_instance_transform(k, Transform3D(rot.scaled_local(scale_box), p))
			batch.set_instance_custom_data(k, Color(tint, float(i)))
			k += 1
	var cargo := MultiMeshInstance3D.new()
	cargo.name = "Carga"
	cargo.multimesh = batch
	add_child(cargo)


## Gabarito industrial de tinta. Um atlas pequeno, sem fontes externas ou SubViewport.
static func _stamp_atlas() -> Texture2D:
	if _atlas != null:
		return _atlas
	const LETTERS := {
		"F":[31,16,16,30,16,16,16], "E":[31,16,16,30,16,16,31],
		"R":[30,17,17,30,20,18,17], "O":[14,17,17,17,17,17,14],
		"C":[15,16,16,16,16,16,15], "A":[14,17,17,31,17,17,17],
		"I":[14,4,4,4,4,4,14], "S":[15,16,16,14,1,1,30],
		"0":[14,17,19,21,25,17,14], "1":[4,12,4,4,4,4,14],
		"2":[30,1,1,14,16,16,31], "3":[30,1,1,14,1,1,30],
		"4":[2,6,10,18,31,2,2], "5":[31,16,16,30,1,1,30],
		"6":[14,16,16,30,17,17,14], "7":[31,1,2,4,8,8,8],
		"8":[14,17,17,14,17,17,14], "9":[14,17,17,15,1,1,14]
	}
	var image := Image.create(256,1024,false,Image.FORMAT_R8)
	for i in 16:
		var label := ("CAIS" if i % 2 else "FERRO") + " %02d" % (i + 1)
		for j in label.length():
			if label[j] == " ":
				continue
			var rows: Array = LETTERS[label[j]]
			for y in 7:
				for x in 5:
					if int(rows[y]) & (16 >> x):
						image.fill_rect(Rect2i(9 + j * 30 + x * 5, i * 64 + 8 + y * 7, 5, 7), Color.WHITE)
	image.generate_mipmaps()
	_atlas = ImageTexture.create_from_image(image)
	return _atlas


# Guindaste sobre trilhos. As travessas e os cabos formam a silhueta do braço.
func _gantry(center: Vector3, direction: float, paint: Color) -> void:
	var base := _frame
	_frame = base.translated_local(center)
	for side in [-1., 1.]:
		var x: float = side * 9.
		_part(Vector3(x,1,-3),Vector3(4,2,10),METAL)
		_bar(Vector3(x,1,-3),Vector3(x*.56,25,-3),1.27,paint)
		_bar(Vector3(x,1,1),Vector3(x*.56,25,-3),.68,paint)
		_part(Vector3(x,3.3,.92),Vector3(1.24,1.35,.6),LEMON)
		for y in [7., 14., 21.]:
			_part(Vector3(x*(1.-y*.018), y, -.83), Vector3(1.64,.37,1.3), CREAM)
	_part(Vector3(0,20,-3), Vector3(14,.84,4.8), paint)
	_part(Vector3(0,24,-3), Vector3(14,1.6,5), paint)
	var mast := Vector3(-3*direction, 38, -3)
	for z in [-4.,-2.]:
		var pivot := Vector3(mast.x,mast.y,z)
		for x in [-6.,4.]:
			_bar(Vector3(x*direction,24,z),pivot,.57,paint)
		for x in [-15.,13.,28.]:
			_bar(Vector3(x*direction,26,z),pivot,.115,TAR)
		for y in [24.6,26.]:
			_part(Vector3(6*direction,y,z),Vector3(46,.36,.37),paint)
	for i in 23:
		var x: float = (i*2. - 17.)*direction
		_bar(Vector3(x,24.6,-2),Vector3(x+direction,26,-2),.19,paint)
		_bar(Vector3(x+direction,26,-2),Vector3(x+2*direction,24.6,-2),.19,paint)
	_part(mast,Vector3(1.3,.5,2.7),METAL)
	_part(mast + Vector3.UP*.53,Vector3(.48,.54,.48),RED)
	_part(Vector3(-12*direction,23.45,-3),Vector3(8,3,4),METAL)
	_part(Vector3(-12*direction,23.45,-.91),Vector3(7.9,.57,.14),paint)
	_part(Vector3(6*direction,22.4,-.6),Vector3(3.2,3.65,3.3),LEMON)
	_part(Vector3(6*direction,22.7,1.1),Vector3(2.85,1.35,.21),LAMP)
	_part(Vector3(26*direction,26.44,-3),Vector3(.74,.51,.9),RED)
	# Balancim com uma unidade suspensa fora do pátio.
	var hook := Vector3(18. * direction, 15.,-3)
	for x in [-4.3,4.3]:
		_part(hook + Vector3(x,5,0),Vector3(.12,10,.12),TAR)
	_part(hook,Vector3(11,.58,2.4),LEMON)
	_stack(hook - Vector3.UP * 3.45, 1, 4)
	_frame = base


func _lights(x: float) -> void:
	_part(Vector3(x,8,5),Vector3(.37,17,.37),METAL)
	_bar(Vector3(x-2.,16,5),Vector3(x,13,5),.16,METAL)
	_bar(Vector3(x+2.,16,5),Vector3(x,13,5),.16,METAL)
	_part(Vector3(x,16.45,5),Vector3(5.55,2,.58),TAR)
	for j in 5:
		for k in 2:
			_part(Vector3(x + j*1.05-2.1,16.02+k*.86,5.34),Vector3(.83,.58,.11),LAMP)
	_part(Vector3(x,17.8,5),Vector3(.32,.46,.42),RED)


func _stack(p: Vector3, count: int, seed_id: int) -> void:
	for i in count:
		var pos := p + Vector3.UP * (i*3.15 + 1.56)
		var c: Color = COATS[(seed_id + i*2) % COATS.size()]
		_part(pos,Vector3(12.,3.12,3.6), c * .55)
		_part(pos + Vector3(0,-1.45,1.81), Vector3(12,.17,.16), METAL)
		_part(pos + Vector3(-4.8,0,1.81), Vector3(.36,2.5,.1), c)
		_part(pos + Vector3(2.8,.25,1.81), Vector3(3,.44,.07), CREAM)



func _freighter() -> void:
	# Casco com proa escalonada, linha d'água, ponte, antenas e convés.
	_part(Vector3(-4,2,-9),Vector3(106,8,15),METAL)
	_part(Vector3(-4,.36,-1.43),Vector3(106,3.13,.26),RUST)
	_part(Vector3(-4,5.88,-1.44),Vector3(107,.4,.41),CREAM)
	_bar(Vector3(49,1,-1.5),Vector3(55.,6.4,-1.5),.73,CREAM)
	for i in 6:
		_part(Vector3(49.4+i*.5,1.35+i*.85,-9),Vector3(i+.8,.98,15),METAL)
	for i in 18:
		_part(Vector3(i*5.3-52,4.8,-1.4),Vector3(.77,.56,.33),SODIUM if i%3 else TAR)
	_part(Vector3(-42,10.8,-7),Vector3(16,10,10.8),CREAM)
	for level in 3:
		var y := 8.2 + level * 3.
		_part(Vector3(-42,y,-1.44),Vector3(16.2,.87,.38),OCEAN)
		for j in 8:
			_part(Vector3(-48.9+j*1.98,y,-1.21), Vector3(1.1,.5,.15),NEON if j%3 else METAL)
	_part(Vector3(-42,16.87,-7),Vector3(20,2.55,12.7),METAL)
	_part(Vector3(-42,18.2,-7),Vector3(20.6,.46,13.1),CREAM)
	_part(Vector3(-42,16.8,-.5),Vector3(19,1.27,.23),LAMP)
	for i in 12:
		_part(Vector3(-51.5+i*1.72,16.8,-.33),Vector3(.25,1.56,.15),METAL)
	_part(Vector3(-42,23,-5),Vector3(.42,10,.42),METAL)
	for y in [21.,24.]:
		_part(Vector3(-42,y,-5),Vector3(6,.33,.38),METAL)
	_part(Vector3(-42,28,-5),Vector3(.54,.48,.54),RED)
	_part(Vector3(-55,13,-14),Vector3(4.1,16,4.1),ORANGE)
	_part(Vector3(-55,21,-14),Vector3(4.6,2.2,4.6),TAR)
	for i in 6:
		var x := i * 12.8 - 26.
		var count: int = [3,2,3,2,2,1][i]
		_stack(Vector3(x,6.15,-5.3), count, i)
		if i == 0 or i == 4:
			_fires.append(_frame * Vector3(x,6.25+3.15*count,-4.5))
	_letter("PORTO  DE  FERRO",Vector3(-4,3.37,-1.1),19.,Color("ffe9c1"))
	_gantry(Vector3(29.,0,2.), -1., ORANGE)


func _warehouse() -> void:
	_part(Vector3(0,6,-5),Vector3(91,12,10),METAL)
	_part(Vector3(0,12,-4),Vector3(93,.7,11.7),TAR)
	for i in 13:
		var x := (i - 6) * 7.
		_part(Vector3(x,5.,.3),Vector3(.31,10,.67),RUST)
		_part(Vector3(x,9.,.3),Vector3(6.4,1.62,.35),OCEAN)
		_part(Vector3(x,7.4,.5),Vector3(4.1,.16,.25),SODIUM)
		for j in 4:
			_part(Vector3(x-2.3+j*1.53,9.,.55),Vector3(1.21,1.34,.33),LAMP if (i+j)%3 else METAL)
		if i % 2 == 0:
			_stack(Vector3(x,0,3.1),1 if i%4 else 2,i)
	_part(Vector3(0,14.3,-1),Vector3(36,4.9,1),TAR)
	_part(Vector3(0,16.79,-.44),Vector3(36,.22,.21),SODIUM)
	_letter("PORTO  DE  FERRO",Vector3(0,14.3,-.17),31.,Color("ffdc85"))
	for side in [-1.,1.]:
		_fires.append(_frame * Vector3(side*26,12,-1.))
		_gantry(Vector3(52.*side,0,-11.), -side, LEMON if side < 0. else ORANGE)


func _refinery(sign_x: int) -> void:
	_gantry(Vector3(-31.*sign_x,0.,-1.), sign_x, ORANGE if sign_x < 0 else LEMON)
	for i in 10:
		var x := (i - 4.5) * 13.
		var count: int = [1,3,1,2,1,1,2,1,1,2][i]
		_stack(Vector3(x,0,4.),count,i)
		if i==1 or i==6:
			_fires.append(_frame * Vector3(x,3.15*count,5.))
	for i in 4:
		var x := (9.+ 12.*i)*sign_x
		var h := 12. + (i % 2)*3.
		_tank(Vector3(x,h*.5,-7),11,h,CONCRETE)
		_tank(Vector3(x,h-.3,-7),11.4,.5,ORANGE)
		_tank(Vector3(x,h*.55,-7),11.14,.29,CREAM)
		_tank(Vector3(x,h+.35,-7),10,.55,METAL)
		_tank(Vector3(x,h+.94,-7),1.75,.85,TAR)
		_part(Vector3(x,h+1.62,-7),Vector3(.41,.35,.43),RED)
		for k in 3:
			_part(Vector3(x+3.25+k*.34,h*.5,-2.28),Vector3(.24,h,.21),RUST)
		if i==1:
			_fires.append(_frame * Vector3(x,h+.25,-4.))
	for i in 3:
		var x := (29. + i*9.) * sign_x
		var h := 27.+(i%2)*7.
		_tank(Vector3(x,h*.5,-17),3.45,h,METAL)
		for j in 5:
			_tank(Vector3(x,h-1.-j*2.7,-17),3.58,2.7,ORANGE if j%2 else CREAM)
		_tank(Vector3(x,h+.51,-17),3.87,.64,TAR)
		_part(Vector3(x,h+1.,-17),Vector3(.53,.4,.53),RED)
	_letter("CAIS   %02d" % (1 if sign_x > 0 else 2),Vector3(0,8.63,5.5),11.4,Color("9fe8ff"))
	_part(Vector3(0,8.63,5.1),Vector3(14.3,3.48,.5),TAR)
	for side in [-1.,1.]:
		_part(Vector3(5.*side,3.55,5.1),Vector3(.32,7.1,.32),METAL)
		_part(Vector3(6.94*side,8.63,5.41),Vector3(.13,3.37,.15),NEON)


func _tank(center: Vector3, diameter: float, height: float, tint: Color) -> void:
	_tanks.append(_frame * Transform3D(Basis.from_scale(Vector3(diameter,height,diameter)),center))
	_tints.append(tint)


func _finish_tanks() -> void:
	var cylinder := CylinderMesh.new()
	cylinder.radial_segments = 14
	cylinder.rings = 0
	cylinder.height = 1.
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	cylinder.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = cylinder
	mm.instance_count = _tanks.size()
	for i in _tanks.size():
		mm.set_instance_transform(i,_tanks[i])
		mm.set_instance_color(i,_tints[i])
	var batch := MultiMeshInstance3D.new()
	batch.name = "Refinaria"
	batch.multimesh = mm
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(batch)
	_tanks.clear()
	_tints.clear()


func _city() -> void:
	# Torres do outro lado do canal. Janelas em uma só superfície.
	for i in 17:
		var x := (i-8)*17. + _rng.randf_range(-2.,2.)
		var width := _rng.randf_range(9.,17.)
		var z := _rng.randf_range(-77.,-35.)
		var levels := _rng.randi_range(5,15)
		var h := levels*3.3
		var u := float(_rng.randi_range(1,200))
		_buildings.set_color(Color(.032,.036,.057,1.))
		_buildings.set_uv2(Vector2(-1.,-1.))
		for k in [0,3,1,1,3,2]:
			var d := Vector2(1. if k==1 or k==2 else 0., 1. if k>=2 else 0.)
			_buildings.set_uv(Vector2(u+roundf(width*.5)*d.x,levels*d.y))
			_buildings.add_vertex(_frame * Vector3(x+width*(d.x-.5),h*d.y,z))
		_part(Vector3(x,h*.5,z-6.2),Vector3(width,h,12.),METAL)
		_part(Vector3(x-1.5,h+1.,z-5.),Vector3(width*.49,2.1,5.),TAR)
		if i % 3 == 1:
			_part(Vector3(x,h+4.,z-5.),Vector3(.28,7,.28),TAR)
			_part(Vector3(x,h+7.6,z-5.),Vector3(.6,.52,.6),RED)


func _finish_city() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = FACADE
	_buildings.set_material(mat)
	var city := MeshInstance3D.new()
	city.name = "MargemOposta"
	city.mesh = _buildings.commit()
	city.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(city)
	_buildings.clear()
