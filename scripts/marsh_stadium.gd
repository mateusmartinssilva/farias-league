extends Stadium
## Brejo de fantasia. As margens, casas e passarelas ficam do lado de fora do vidro.
## Lotes estáticos por setor permitem à GPU mover a vegetação sem um nó por folha.

const GROVE := preload("res://assets/shaders/marsh_grove.gdshader")
const WATER := preload("res://assets/shaders/marsh_water.gdshader")
const LAKE_Y := -.34
const BARK := Color("684431")
const LOG := Color("976039")
const GOLD := Color("ebb854")
const LAMP := Color("ffc453")
const WILLOW := [Color("476737"),Color("72943b"),Color("91a83a"),Color("387040"),Color("578839")]
const MOSS := [Color("a9bd43"),Color("89ac48"),Color("628b3b"),Color("5f9134")]
const HAZE := [Color("336152"),Color("55805c"),Color("65895a"),Color("52846c")]
const REEDS := [Color("7caa32"),Color("9cb846"),Color("496d25"),Color("619245")]
const FLOWERS := [Color("fff0b6"),Color("ee7e8f"),Color("f5acdd"),Color("ffbf56")]

enum Shape { BOX, LOGS, LEAVES, SPHERE, TUFT, HANG, CONE, PAD, WINGS }
enum Style { WOOD, LEAF, HANG, RUSH, FLOAT, DART, SMOKE, LIGHT }
var _random := RandomNumberGenerator.new()
var _batches := {}
var _meshes: Array[Mesh] = []
var _foliage: ShaderMaterial
var _extras: Array[MultiMeshInstance3D] = []
var _fine: Array[MultiMeshInstance3D] = []
var _local := Transform3D.IDENTITY
var _tier := 0


func _build() -> void:
	_random.seed = 782265
	_foliage = ShaderMaterial.new()
	_foliage.shader = GROVE
	_foliage.set_shader_parameter("noise_map", DistrictStadium.noise_texture())
	_crowd_mat = _foliage # O sinal de gol intensifica o voo dos insetos e o brilho das janelas.
	_meshes = [BoxMesh.new(), _post(.44, .56), _crown(8, 4), _crown(12, 6),
			_blades(false), _blades(true), _post(.026,.5), _lily(), _fly()]
	_pond()
	_forest()
	_shore()
	# A entrada de cada cabana fica voltada para o campo.
	_cottage(Vector3(-64,0,-10), 1.34, 1.3, false)
	_cottage(Vector3(62,0,14), -1.89, 1.12, true)
	_cottage(Vector3(-24,0,70), 2.82, 1., true)
	_cottage(Vector3(23,0,-70), -.35, .98, false)
	_local = Transform3D.IDENTITY
	for side in [-1.,1.]:
		_score_gate(side)
	set_board(0,0,"5:00")
	_flush()


func _apply_quality() -> void:
	for part in _extras:
		part.visible = Quality.level != Quality.LOW
	for part in _fine:
		part.visible = Quality.level == Quality.HIGH


func _r(low: float, high: float) -> float:
	return _random.randf_range(low, high)


func _pick(palette: Array) -> Color:
	return palette[_random.randi_range(0,palette.size()-1)]


func _col(c: Color, gain: float) -> Color:
	return Color(c.r*gain,c.g*gain,c.b*gain)


func _post(top: float, bottom: float) -> CylinderMesh:
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = top
	cylinder.bottom_radius = bottom
	cylinder.height = 1
	cylinder.radial_segments = 8
	cylinder.rings = 0
	return cylinder


# Seções irregulares e copas facetadas, sem uma esfera perfeita repetida pela mata.
func _crown(slices: int, bands: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var path: Array[Vector3] = []
	for j in bands+1:
		var angle := (float(j)/bands-.5)*PI
		for i in slices:
			var a := TAU*(i+.28*(j%2))/slices
			var d := _r(.86,1.12)*cos(angle)
			path.append(Vector3(cos(a)*d,sin(angle),sin(a)*d))
	for j in bands:
		for i in slices:
			var a := i+j*slices
			var b := (i+1)%slices+j*slices
			if j > 0:
				for id in [a,b,a+slices]:
					st.add_vertex(path[id])
			if j < bands-1:
				for id in [b,b+slices,a+slices]:
					st.add_vertex(path[id])
	st.generate_normals()
	st.index()
	return st.commit()


func _blades(hanging: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# As fitas vão do galho até a ponta, ou da lama até a ponta de um junco.
	for i in (4 if hanging else 7):
		var a := TAU*i/(4 if hanging else 7)
		var out := Vector3(cos(a),0,sin(a))
		var across := Vector3(-sin(a),0,cos(a))
		var h := _r(.60,1.09)
		for j in 3:
			for uv in [Vector2(0,0),Vector2(1,0),Vector2(0,1),Vector2(0,1),Vector2(1,0),Vector2(1,1)]:
				var t: float = (j+uv.y)/3.
				var taper := 1.-pow(t,3.)
				var p := out*((.08+.17*t) if hanging else (.12+.38*t*t))
				p += across*(uv.x-.5)*taper*(.39 if hanging else .13)
				p.y = t*h*(-1. if hanging else 1.)
				st.set_normal((out+Vector3.UP*.37).normalized())
				st.set_uv(Vector2(uv.x,t))
				st.add_vertex(p)
	return st.commit()


func _lily() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 10:
		st.set_normal(Vector3.UP)
		st.add_vertex(Vector3.ZERO)
		for j in [i,i+1]:
			var a: float = TAU*j/11.
			st.add_vertex(Vector3(cos(a),.055,sin(a)))
	return st.commit()


func _fly() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in [-1.,1.]:
		for pair in [-1.,1.]:
			for p in [Vector3.ZERO,Vector3(side,0,.22*pair),Vector3(.78,.03,.53*pair)*Vector3(side,1,1)]:
				st.set_normal(Vector3.UP)
				st.add_vertex(p)
	for p in [Vector3(-.12,0,-.72), Vector3(.12,0,-.72), Vector3(.0,.09,.85)]:
		st.set_normal(Vector3.UP)
		st.add_vertex(p)
	return st.commit()


func _put(shape: int, pos: Vector3, dim: Vector3, tone: Color, kind := Style.WOOD, basis := Basis.IDENTITY) -> void:
	var xf := _local*Transform3D(basis.scaled_local(dim),pos)
	var zone := floori((atan2(xf.origin.z,xf.origin.x)+PI+PI*.25)/(.5*PI))%4
	var key := Vector3i(shape,zone,_tier)
	if not _batches.has(key):
		_batches[key] = [[],[],[]]
	var batch: Array = _batches[key]
	batch[0].append(xf)
	batch[1].append(tone.srgb_to_linear())
	batch[2].append(Color(kind,_random.randf(),xf.basis.y.length(),0))


func _flush() -> void:
	for key: Vector3i in _batches:
		var sets: Array = _batches[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = _meshes[key.x]
		mm.instance_count = sets[0].size()
		for i in mm.instance_count:
			mm.set_instance_transform(i,sets[0][i])
			mm.set_instance_color(i,sets[1][i])
			mm.set_instance_custom_data(i,sets[2][i])
		var part := MultiMeshInstance3D.new()
		part.multimesh = mm
		part.material_override = _foliage
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		part.extra_cull_margin = 8. if key.x == Shape.SPHERE else 2.5
		if key.z == 1:
			_extras.append(part)
			part.visibility_range_end = 112.
		elif key.z == 2:
			_fine.append(part)
			part.visibility_range_end = 80.
		add_child(part)
	_batches.clear()


func _rod(a: Vector3, b: Vector3, diameter: float, tone: Color) -> void:
	var axis := b-a
	var tilt := Basis(Quaternion(Vector3.UP,axis.normalized()))
	_put(Shape.LOGS,(a+b)*.5,Vector3(diameter,axis.length(),diameter),tone,Style.WOOD,tilt)


func _block(pos: Vector3, dim: Vector3, tone: Color, basis := Basis.IDENTITY, kind := Style.WOOD) -> void:
	_put(Shape.BOX,pos,dim,tone,kind,basis)


func _pond() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(350,370)
	var lake := MeshInstance3D.new()
	var material := ShaderMaterial.new()
	material.shader = WATER
	material.set_shader_parameter("noise_map",DistrictStadium.noise_texture())
	material.set_shader_parameter("sun_dir",Basis.from_euler(Maps.sun_angles(Maps.MARSH)*(PI/180.)).z)
	lake.mesh = plane
	lake.material_override = material
	lake.position.y = LAKE_Y
	lake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lake)


func _forest() -> void:
	# Duas camadas de colinas e uma cinta de árvores com clareiras entre os grupos.
	for layer in 2:
		for i in 29:
			var a := TAU*(i+.29*layer)/29.
			var d := 116.+layer*38.+_r(-9.,9.)
			var p := Vector3(cos(a)*d,-4.,sin(a)*d)
			var h := _r(9.,27.)+14.*layer
			var clr := _pick(HAZE).lerp(Color("659e9f"),.24*layer)
			_put(Shape.LEAVES,p,Vector3(_r(22.,34.),h,_r(23.,35.)),clr,Style.LEAF)
	for i in 67:
		var a := TAU*(i+_random.randf())/67.
		var d := _r(84.,103.)
		var p := Vector3(cos(a)*d,-.7,sin(a)*d)
		var h := _r(6.,21.)
		_rod(p,p+Vector3.UP*h,1.8,BARK)
		var c := _pick(HAZE)
		_put(Shape.LEAVES,p+Vector3.UP*h,Vector3(7,h*.48,8),c,Style.LEAF)
		_put(Shape.LEAVES,p,Vector3(11,5,10),c,Style.LEAF)
		_tier = 1
		_put(Shape.LEAVES,p+Vector3(3,h*.78,2),Vector3(7,h*.40,7),_pick(WILLOW),Style.LEAF)
		_tier = 0
	for x in [-1.,1.]:
		_willow(Vector3(60*x,0,-34*x),1.26)
		_willow(Vector3(60*x,0,37*x),1.05)
		_willow(Vector3(58*x,0,-6*x),.96)
		_willow(Vector3(26*x,0,63*x),1.03)
		_willow(Vector3(45*x,0,-55*x),.79)
		_willow(Vector3(46*x,0,55*x),.72)


func _willow(p: Vector3, size: float) -> void:
	_local = Transform3D(Basis(Vector3.UP,_r(0,TAU)).scaled_local(Vector3.ONE*size),p)
	_put(Shape.SPHERE,Vector3(0,-.85,0),Vector3(9,2.3,8),Color("59702b"),Style.LEAF)
	var elbow := Vector3(-1.,6.,.42)
	var fork := Vector3(1.,12.1,-.38)
	_rod(Vector3(0,-.7,0),elbow,5.3,BARK)
	_rod(elbow-Vector3.UP*1.5,fork,3.8,Color("714932"))
	for j in 8:
		var a := j*TAU/8.
		var out := Vector3(cos(a),0,sin(a))
		var root := out*_r(3.,5.) + Vector3.UP*_r(1.,2.1)
		_rod(root+out*3.-Vector3.UP*2.45,root,1.12,BARK)
		_rod(root,elbow-Vector3.UP*1.25,1.76,_col(LOG,_r(.72,.92)))
		var knee := fork+out*_r(3.5,6.)+Vector3.UP*_r(-2.,3.6)
		var tip := knee+out*_r(2.7,5.)+Vector3.UP*_r(3.,6.)
		_rod(elbow.lerp(fork,.44),knee,1.63,BARK)
		_rod(knee,tip,1.06,LOG)
		var scale := _r(.8,1.3)
		var crown := _pick(WILLOW)
		_put(Shape.LEAVES,tip,Vector3(6.3,3.7,6.1)*scale,crown,Style.LEAF)
		for k in 5:
			var along := Vector3(-out.z,0,out.x)*((k-2.)*1.41)
			var end := tip+out*_r(2.7,4.6)*scale+along
			_tier = 0 if k%2==0 else 1
			_put(Shape.HANG,end,Vector3(_r(2.1,4.2),_r(5.,11.),3.),_pick(MOSS),Style.HANG)
			_tier = 1
			_put(Shape.LEAVES,end+Vector3.UP*_r(-.4,2.),Vector3(2.8,2.36,2.5),_pick(WILLOW),Style.LEAF)
		_tier = 0
		_put(Shape.LEAVES,root+out*1.9,Vector3(3,2.3,2.74),_pick(WILLOW),Style.LEAF)
	_put(Shape.SPHERE,fork+Vector3.UP*8.3,Vector3(10.1,6.6,9.6),Color("749438"),Style.LEAF)
	_local = Transform3D.IDENTITY


func _shore() -> void:
	# Lotes nos arcos usam a mesma linha arredondada da arena. Os primeiros metros
	# ficam livres para a câmera atravessar o vidro.
	var margin := perimeter(6.)
	var path: Array = margin[0]
	var normals: Array = margin[1]
	for i in path.size():
		var p := Vector3(path[i].x,LAKE_Y,path[i].y)
		if absf(p.x)<12. and absf(p.z)>48.:
			continue
		var n := Vector3(normals[i].x,0,normals[i].y)
		var side := Vector3(-n.z,0,n.x)
		var bank := p+n*_r(6.,12.)
		var porch := absf(bank.z + 9.) < 8. if bank.x<0. else absf(bank.z - 10.) < 8.
		porch = porch or (absf(bank.z)>55. and absf(absf(bank.x)-22.)<8.)
		if i%4 != 1:
			var height := _r(1.47,4.8)
			_put(Shape.LEAVES,bank,Vector3(5,.73 if porch else height,4.2),_pick(WILLOW),Style.LEAF)
		if i%3 == 1:
			_put(Shape.SPHERE,bank-n*2.1,Vector3(3.1,2.34,2.55),Color("817f69"))
		for j in 6:
			_tier = 0 if j<2 else (1 if j<4 else 2)
			var base := p + side*_r(-1.8,1.8)+n*_r(-.2,3.6)
			if i%4 != 2:
				var h := _r(1.6,3.5)
				_put(Shape.TUFT,base,Vector3(1.66,h,1.43),_pick(REEDS),Style.RUSH)
				if j==0 or j==3:
					var stalk := base+Vector3(.22,h+.45,.14)
					_rod(base,stalk,.055,Color("83a136"))
					_rod(stalk-Vector3.UP*.56,stalk,.16,Color("8b4b28"))
			var lily := p+side*_r(-2.,2.)+n*_r(-2.8,6.4)
			lily.y += .056
			_put(Shape.PAD,lily,Vector3.ONE*_r(.36,1.1),_pick(MOSS),Style.FLOAT,Basis(Vector3.UP,_r(0,TAU)))
			if j%3 == 1:
				_flower(lily+Vector3.UP*.13)
		_tier = 1
		if i%2==0:
			_put(Shape.WINGS,p+Vector3.UP*_r(1.86,4.8),Vector3.ONE*_r(.31,.62),Color("71f0e6"),Style.DART)
		_tier = 0
		if i%3==0 and not porch:
			var edge := bank + Vector3.UP*2.16
			for j in 6:
				_tier = 0 if j<2 else 1
				var at := edge+side*_r(-3.2,3.2)-n*_r(2.,4.3)
				var h := _r(.49,1.68)
				_rod(at-Vector3.UP*2.97,at+Vector3.UP*h,.14,Color("72812b"))
				_flower(at+Vector3.UP*h)
		_tier = 0


func _flower(p: Vector3) -> void:
	var petals := _pick(FLOWERS)
	_put(Shape.LEAVES,p,Vector3(.34,.23,.34),petals,Style.FLOAT)
	_put(Shape.LEAVES,p+Vector3.UP*.2,Vector3(.16,.14,.16),GOLD,Style.FLOAT)


func _cottage(p: Vector3, yaw: float, size: float, copper: bool) -> void:
	_local = Transform3D(Basis(Vector3.UP,yaw).scaled_local(Vector3.ONE*size),p)
	var wall := Color("c89852") if copper else Color("e4b962")
	var roof := Color("b04827") if copper else Color("61862e")
	var shade := Color("553724")
	var beam := Color("865334")
	_put(Shape.SPHERE,Vector3(0,-1.,-1.2),Vector3(11.,3.1,8.),Color("677c2d"),Style.LEAF)
	# Casa sobre estacas com alpendre de tábuas e testeira arredondada.
	for x in [-6.,-3.,0.,3.,6.]:
		for z in [-3.,4.7]:
			_rod(Vector3(x,-1,z),Vector3(x,3.46,z),.75,shade)
	for i in 19:
		_block(Vector3((i-9)*.77,3.2,1.1),Vector3(.748,.46,9.5),_col(beam,_r(.85,1.12)))
	_block(Vector3(0,5.97,-.6),Vector3(11.7,5.04,7.7),wall)
	for i in 12:
		_block(Vector3(0,3.66+i*.42,3.25),Vector3(11.42,.397,.22),_col(wall,_r(.83,1.12)))
	for x in [-5.78,-1.54,1.54,5.78]:
		_rod(Vector3(x,3.3,3.45), Vector3(x*.97,8.75,3.45),.52,shade)
	for j in 4:
		_block(Vector3(0,8.85+.92*j,-.56),Vector3(11.-2.6*j,.96,7.36),wall)
	# Grama ou telhas em fiadas sobrepostas nas duas águas.
	for side in [-1.,1.]:
		for i in 7:
			var scale := 1.2-.053*i
			var edge := Vector3(side*(.42+1.08*i),12.31-1.21*i+.078*i*i,-.6)
			var slope: float = side*(-.88+.10*i)
			_block(edge,Vector3(2.05,scale,10.67),_col(roof,.78+.062*i),Basis(Vector3.BACK,slope))
			_rod(edge+Vector3(-.8,0,5.4)+Vector3(0,-.8*sin(slope),0),edge+Vector3(.8,.8*sin(slope),5.4),.48,beam)
			_tier = 1
			for j in 9:
				var pt := edge+Vector3(0,scale*.54,(j-4.)*1.18)
				_block(pt,Vector3(1.94,.21,1.12),_col(roof,_r(.89,1.27)),Basis(Vector3.BACK,slope))
			_tier = 0
			if i%2==0:
				_put(Shape.HANG,edge+Vector3(0,0,5.53),Vector3(1.33,_r(.9,2.3),.87),_pick(MOSS),Style.HANG)
		_rod(Vector3(side*5.71,6.67,3.48),Vector3(side*4.19,8.27,3.48),.37,beam)
		_rod(Vector3(side*6.8,3.5,5.05),Vector3(side*6.8,7.42,5.05),.36,beam)
		_window(Vector3(side*3.62,6.08,3.51),1.14)
		_lantern(Vector3(side*5.65,6.98,4.1),.78)
		# Dois cestos de flores com hortênsias e trepadeiras.
		_block(Vector3(side*3.66,4.76,3.73),Vector3(3.17,.53,1.04),beam)
		for j in 6:
			var pt := Vector3(side*3.6+(j-2.5)*.50,5.17,4.01)
			_put(Shape.LEAVES,pt,Vector3(.52,.41,.52),_pick(WILLOW),Style.LEAF)
			_flower(pt+Vector3(.1,.27,.22))
		for j in 7:
			var pt := Vector3(side*_r(7.,10.),_r(.03,1.3),_r(-5.,2.8))
			_put(Shape.LEAVES,pt,Vector3(1.86,2.22,2.),_pick(WILLOW),Style.LEAF)
	_window(Vector3(0,10.04,3.42),.81)
	_block(Vector3(0,5.55,3.53),Vector3(2.64,4.38,.36),shade)
	for i in 7:
		var h := 3.45+.34*cos((i-3.)/3.*PI*.5)
		_block(Vector3((i-3.)*.326,3.48+h*.5,3.77),Vector3(.30,h,.18),_col(Color("225752"),_r(.81,1.23)))
	for i in [4.18,6.57]:
		_block(Vector3(0,i,3.92),Vector3(2.39,.23,.14),beam)
	_put(Shape.SPHERE,Vector3(.77,5.28,4.01),Vector3.ONE*.15,GOLD,Style.LIGHT)
	# Tubo de pedra, cinta e chaminé fumegante.
	var top := Vector3(3.8,13.1,-1.88)
	_block(top-Vector3.UP*2.35,Vector3(1.55,5.8,1.52),Color("7b6555"))
	for i in 5:
		_block(top-Vector3.UP*i*.87,Vector3(1.76,.24,1.78),shade)
	for i in 7:
		_put(Shape.SPHERE,top+Vector3.UP*.84,Vector3.ONE*_r(.66,1.03),Color("dce6cf"),Style.SMOKE)
	# Rampa de acesso junto ao espelho d'água.
	for j in 11:
		var step := Vector3(0,3.03-j*.22,5.85+j*.58)
		_block(step,Vector3(3.95,.35,.62),_col(LOG,_r(.78,1.15)))
		if j%5==0:
			for side in [-1.,1.]:
				var pt: Vector3 = step+Vector3.RIGHT*side*1.95
				_rod(pt-Vector3.UP*maxf(1.,pt.y+.55),pt+Vector3.UP*1.05,.25,shade)
	for side in [-1.,1.]:
		_rod(Vector3(side*1.95,4.16,5.75),Vector3(side*1.95,1.85,11.82),.18,beam)
	if absf(p.x)>40.:
		# Trapiche curto no fim da escada das cabanas laterais.
		for j in 15:
			var pos := Vector3(-2.4+j*.69,.80,11.87)
			_block(pos,Vector3(.68,.24,1.9),_col(LOG,_r(.80,1.13)))
			if j%7==0:
				_rod(pos+Vector3(0,-1.44,.82),pos+Vector3(0,1.24,.82),.23,BARK)
				_lantern(pos+Vector3(0,1.59,.82),.48)
	_local = Transform3D.IDENTITY


func _window(pos: Vector3, radius: float) -> void:
	var front := Basis(Vector3.RIGHT,PI*.5)
	_put(Shape.LOGS,pos,Vector3(2.55,.39,2.55)*radius,BARK,Style.WOOD,front)
	_put(Shape.LOGS,pos+Vector3.BACK*.23,Vector3(2.12,.27,2.12)*radius,LAMP,Style.LIGHT,front)
	for i in 2:
		_block(pos+Vector3.BACK*.46,Vector3(.17,2.14,.17)*radius,BARK,Basis(Vector3.BACK,i*PI*.5))


func _lantern(p: Vector3, k: float) -> void:
	_put(Shape.LOGS,p,Vector3(.72,1.16,.72)*k,LAMP,Style.LIGHT)
	_put(Shape.CONE,p+Vector3.UP*.85*k,Vector3(1.13,.64,1.13)*k,Color("513931"))
	_put(Shape.LOGS,p-Vector3.UP*.64*k,Vector3(.91,.26,.91)*k,Color("513931"))


func _score_gate(side: float) -> void:
	_local = Transform3D(Basis(Vector3.UP,0. if side<0. else PI),Vector3(0,0,side*64.5))
	var dark := Color("452e23")
	var team: Color = Car.TEAM_COLORS[0 if side>0. else 1]
	var panel := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(20,8.5)
	panel.mesh = q
	panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_attach_board(panel,mat)
	panel.transform = _local*Transform3D(Basis.IDENTITY,Vector3(0,14.15,.39))
	add_child(panel)
	_block(Vector3(0,14.12,-.22),Vector3(22.44,10.4,.89),dark)
	for j in [9.42,18.9]:
		_rod(Vector3(-12,j,.24),Vector3(12,j,.24),.88,LOG)
		_block(Vector3(0,j,.72),Vector3(22.6,.12,.25),team,Basis.IDENTITY,Style.LIGHT)
	for s in [-1.,1.]:
		_rod(Vector3(11.51*s,-.82,0),Vector3(10.58*s,20.2,0),1.36,BARK)
		_rod(Vector3(11.43*s,5.62,0),Vector3(6.9*s,9.42,0),.61,LOG)
		_rod(Vector3(11.51*s,0,0),Vector3(11.51*s,4.6,0),1.67,LOG)
		_lantern(Vector3(11.5*s,19.92,.25),1.4)
		for j in 11:
			var pt := Vector3(s*(j+.4),19.39,-.22)
			_put(Shape.LEAVES,pt,Vector3(1.73,_r(.94,2.17),1.93),_pick(WILLOW),Style.LEAF)
			if j%2==1:
				_put(Shape.HANG,pt+Vector3.BACK*1.23,Vector3(1.32,_r(.62,1.59),1.18),_pick(MOSS),Style.HANG)
		_jetty(s)
	_local = Transform3D.IDENTITY


func _jetty(side: float) -> void:
	for j in 25:
		var pt := Vector3((11.5+j*.79)*side,1.03,5.4)
		_block(pt,Vector3(.776,.38,4.45),_col(LOG,_r(.75,1.12)),Basis(Vector3.RIGHT,_r(-.04,.04)))
		if j%4 == 0:
			for back in [-1.93,1.93]:
				var at: Vector3 = pt+Vector3.BACK*back
				_rod(at-Vector3.UP*1.7,at+Vector3.UP*1.78,.36,BARK)
				if j>0:
					_rod(at+Vector3.UP*1.45,at+Vector3(-side*3.18,1.45,0),.145,LOG)
				if j%8==0 and back>0.:
					_lantern(at+Vector3.UP*2.15,.75)
