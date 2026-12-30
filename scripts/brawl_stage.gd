extends Node3D
## Doca nas Nuvens. X e Y seguem a simulação. A ação acontece em Z = 0.
const Sim := preload("res://scripts/brawl_sim.gd")
var _materials := {}
var _batches := {}
var _floats: Array[Node3D] = []
var _clock := 0.
var _rng := RandomNumberGenerator.new()
var _sun: DirectionalLight3D
var _env: Environment

func _ready() -> void:
	_rng.seed = 821591
	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	_env.sky = Sky.new()
	var shader := ShaderMaterial.new()
	shader.shader = preload("res://assets/shaders/cloud_dock.gdshader")
	_env.sky.sky_material = shader
	_env.sky.radiance_size = Sky.RADIANCE_SIZE_64
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color("ffe5f6")
	_env.ambient_light_energy = .79
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_env.glow_intensity = .29
	_env.fog_enabled = true
	_env.fog_light_color = Color("df86aa")
	_env.fog_density = .0021
	_env.fog_sky_affect = 0.
	var we := WorldEnvironment.new()
	we.environment = _env
	add_child(we)
	_sun = DirectionalLight3D.new()
	_sun.rotation_degrees = Vector3(-39, -25, 0)
	_sun.light_energy = 1.12
	_sun.light_color = Color("fff1cd")
	add_child(_sun)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-23, 154, 0)
	rim.light_color = Color("ffa76e")
	rim.light_energy = .94
	add_child(rim)
	_quality()
	Settings.quality_changed.connect(_quality)
	for p: Vector3 in Sim.PLATFORMS:
		_platform(p)
	for layer in 3:
		for i in 32:
			var x := (i-16)*3.2+_rng.randf_range(-1.,1.)
			var z := -19.-layer*14.-_rng.randf_range(0.,6.)
			var height := _rng.randf_range(3.,9.) + minf(absf(x)*.21,6.) + layer*1.45
			var top := height-10.
			var tint: String = ["263459","454471","634f81"][layer]
			var width := _rng.randf_range(1.6,4.)
			_box(Vector3(x,top-11,z), Vector3(width,22,3),tint)
			_box(Vector3(x+.12,top+.22,z), Vector3(width*.64,.49,1.55),tint)
			if i%3==0:
				_box(Vector3(x,top+1.32,z), Vector3(.092,2.63,.12),tint)
				_box(Vector3(x,top+2.67,z), Vector3.ONE*.14,"ff9652",1.2)
			for k in 7:
				_box(Vector3(x+_rng.randf_range(-.28,.28)*width,top-.54-.49*k,z+1.512),Vector3(.37,.12,.06),"ffc192",.56)
	for side in [-1.,1.]:
		_crane(side)
		_balloon(side, 0.)
		_balloon(side, 1.)
	_flush()

func _quality() -> void:
	Quality.apply_environment(_env)
	Quality.apply_sun(_sun, 47.)

func _platform(p: Vector3) -> void:
	var w := p.z*2.
	var point := Vector3(p.x,p.y,0)
	var main := p.y==0.
	var depth := 2.6 if main else 1.46
	var thickness := .77 if main else .34
	_box(point+Vector3.DOWN*thickness*.5, Vector3(w,thickness,depth),"182642")
	_box(point+Vector3.DOWN*.055, Vector3(w,.109,depth+.05),"edaa64")
	_box(point+Vector3(0,-.109,depth*.5+.025),Vector3(w,.05,.06),"ffe2a7",1.45)
	_box(point+Vector3.DOWN*thickness,Vector3(w-.24,.085,depth-.14),"266187")
	var n := 17 if main else 5
	for i in n:
		var x := (i+.5)*w/n - p.z
		_box(point+Vector3(x,-thickness*.55,depth*.5),Vector3(w/n-.07,thickness*.62,.024),"2b4664")
		if main:
			_line(point+Vector3(x-.34,-.59,depth*.51),point+Vector3(x+.34,-.243,depth*.51),.056,"5e7893")
			_box(point+Vector3(x,0,0),Vector3(.021,.007,depth),"915435")
	for side in [-1.,1.]:
		var x: float = side*(p.z-.34)
		var color := "45e7fa" if side<0 else "ff7650"
		_box(point+Vector3(x,-.145,0),Vector3(.68,.31,depth+.14),"d87336")
		_box(point+Vector3(x,-.064,0),Vector3(.43,.147,depth+.18),color,1.24)
		for k in 3:
			_line(point+Vector3(x-.24+k*.18,-.294,depth*.5+.082),point+Vector3(x-.16+k*.18,-.14,depth*.5+.082),.063,"151b36")
		var engine := point+Vector3(x-side*.34,-thickness-.16,0.)
		_box(engine,Vector3(.9,.28,.91),"24334e")
		_box(engine+Vector3.DOWN*.18,Vector3(.65,.09,.78),color,1.85)
		if main:
			_line(point+Vector3(side*7.75,-.8,.52),point+Vector3(side*4.86,-1.66,.52),.21,"172541")
			_line(point+Vector3(side*4.86,-1.66,.52),point+Vector3(side*2.61,-.76,.52),.19,"25365a")
	if main:
		_box(point+Vector3(0,-.82,.65),Vector3(4.95,.66,1.38),"121b32")
		_box(point+Vector3(0,-1.15,.67),Vector3(4.65,.049,1.36),"77efff",1.55)
		var sign := Label3D.new()
		sign.text = "F A R I A S   / /   L E A G U E"
		sign.position = point+Vector3(0,-.84,1.354)
		sign.pixel_size = .0064
		sign.font_size = 53
		sign.modulate = Color("ffce81")
		sign.outline_size = 4
		add_child(sign)

func _crane(side: float) -> void:
	var p := Vector3(side*16.2,0,-10.5)
	var shade := "313354"
	for sign_side in [-1.,1.]:
		_box(p+Vector3(sign_side*.56,-2.,0),Vector3(.20,18.,.4),shade)
	for i in 13:
		var y := -10.+i*1.25
		var h := .5 if i%2 else -.5
		_line(p+Vector3(h,y,0),p+Vector3(-h,y+1.25,0),.16,shade)
	_box(p+Vector3(side*-.5,6.5,0),Vector3(9.3,.35,.72),shade)
	_box(p+Vector3(0,7.3,0),Vector3(1.75,1.2,1.35),shade)
	_box(p+Vector3(0,7.55,.69),Vector3(1.38,.40,.06),"fb9569",.42)
	_line(p+Vector3(0,7.6,0),p+Vector3(0,9.,0),.2,shade)
	for i in [-1.,1.]:
		_line(p+Vector3(0,9.,0),p+Vector3(4.6*i-.5*side,6.5,0),.077,shade)
		_line(p+Vector3(-3.42*side+i*.47,6.41,0),p+Vector3(-3.42*side+i*.47,3.65,0),.045,shade)
	_box(p+Vector3(-3.42*side,3.55,0),Vector3(1.91,.97,1.),shade)
	for k in 7:
		_box(p+Vector3(-3.42*side+.26*(k-3),3.55,.54),Vector3(.066,.89,.08),"694461")

func _balloon(side: float, level: float) -> void:
	var origin := Vector3(side*(13.8+level*10.),9.5+level*3.3,-21.-level*14.)
	var group := Node3D.new()
	add_child(group)
	group.position = origin
	group.set_meta("start",origin)
	_floats.append(group)
	for i in 12:
		var a := TAU*i/12.
		var part := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radial_segments=10
		sphere.rings=8
		part.mesh=sphere
		part.material_override=_mat("b64952" if i%2 else "f7ac61",0.)
		part.position=Vector3(.68*cos(a),0,.68*sin(a))
		part.scale=Vector3(.98,1.57,.98)
		group.add_child(part)
	for i in [-1.,1.]:
		_box(Vector3(i*.41,-1.5,0),Vector3(.035,1.,.035),"4a3758",0.,group)
	_box(Vector3(0,-2.06,0),Vector3(1.08,.56,.87),"463559",0.,group)
	_box(Vector3(0,-1.84,.46),Vector3(1.09,.077,.06),"ffca7c",.85,group)

func _process(dt: float) -> void:
	_clock += dt
	for i in _floats.size():
		var parent := _floats[i]
		parent.position = parent.get_meta("start") + Vector3(1.42*sin(.22*_clock+i),.45*cos(_clock*.64+i),0)
		parent.rotation.z = .055*sin(.71*_clock+i)

func _mat(hex: String, glow: float) -> StandardMaterial3D:
	var key := hex + str(glow)
	if not _materials.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(hex)
		if glow > 0.:
			m.emission_enabled = true
			m.emission = Color(hex)
			m.emission_energy_multiplier = glow
		_materials[key]=m
	return _materials[key]

func _line(a: Vector3,b: Vector3,w: float,color: String) -> void:
	var d := b-a
	var basis := Basis(Vector3.BACK,atan2(d.y,d.x))
	_batch(Transform3D(basis*Basis.from_scale(Vector3(d.length(),w,w)),(a+b)*.5), color, 0.)

func _box(p: Vector3,s: Vector3,color: String,glow:=0.,parent: Node3D=null) -> void:
	if not parent:
		_batch(Transform3D(Basis.from_scale(s),p),color,glow)
		return
	var part := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = s
	part.mesh=box
	part.position=p
	part.material_override = _mat(color,glow)
	parent.add_child(part)

func _batch(xform: Transform3D,color: String,glow: float) -> void:
	var mat := _mat(color,glow)
	if not _batches.has(mat):
		_batches[mat]=[]
	_batches[mat].append(xform)

func _flush() -> void:
	for mat in _batches:
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.mesh = BoxMesh.new()
		multi.instance_count = _batches[mat].size()
		for i in multi.instance_count:
			multi.set_instance_transform(i,_batches[mat][i])
		var node := MultiMeshInstance3D.new()
		node.multimesh=multi
		node.material_override=mat
		add_child(node)
	_batches.clear()
