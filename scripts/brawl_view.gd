extends Node3D
## Somente apresentação. A câmera e os efeitos usam o estado comum da rodada.
const Actor := preload("res://scripts/brawl_actor.gd")
const Sim := preload("res://scripts/brawl_sim.gd")
const Stage := preload("res://scripts/brawl_stage.gd")
const COLORS := [Color("54d9ff"), Color("ff745d"), Color("ffe365"), Color("88f589"), Color("d8a0ff"), Color("ff97c9")]
const PILOTS := ["Buzz", "Woody", "Shrek", "John Wick"]
const SOUNDS := {"jump":"jump", "hit":"bump", "block":"bounce", "blast":"explosion", "pickup":"pad_big",
	"special":"dodge","ko":"explosion","spawn":"pad_small","drop":"pad_small","win":"whistle"}
var camera := Camera3D.new()
var temple := false
var _actors := []
var _props := []
var _cache := {}
var _time := 0.
var _flash := 0.

func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if temple:
		add_child(preload("res://scripts/temple_stage.gd").new())
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.size = 15.
	else:
		add_child(Stage.new())
	add_child(camera)
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.position = Vector3(0, 2.45, 20)
	camera.fov = 33.
	camera.make_current()
	for sound in SOUNDS.values():
		Sfx.get_stream(sound)

func _mesh(parent: Node3D, shape: String, tint: Color, dims: Vector3, pos: Vector3, glow := 0.) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var key := str(shape,tint,glow)
	if not _cache.has(key):
		var geo: PrimitiveMesh
		match shape:
			"ring":
				geo = TorusMesh.new()
				geo.inner_radius = .44
				geo.outer_radius = .5
				geo.rings = 32
				geo.ring_segments = 6
			"ball":
				geo = SphereMesh.new()
				geo.radial_segments = 18
				geo.rings = 10
			"rod","tip":
				geo = CylinderMesh.new()
				geo.height = 1.
				geo.radial_segments = 8
				if shape == "tip":
					geo.top_radius = .001
			_: geo = BoxMesh.new()
		var mat := StandardMaterial3D.new()
		mat.albedo_color = tint
		mat.roughness = .31
		if glow > 0.:
			mat.emission_enabled = true
			mat.emission = tint
			mat.emission_energy_multiplier = glow
		if tint.a < 1.:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		geo.material = mat
		_cache[key] = geo
	m.mesh = _cache[key]
	m.position = pos
	m.scale = dims
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(m)
	return m

func _label(parent: Node3D, title: String, color: Color, h: float) -> Label3D:
	var tag := Label3D.new()
	tag.font_size = 48
	tag.pixel_size = .0062
	tag.outline_size = 21
	tag.outline_modulate = Color("0c152b")
	tag.modulate = color
	tag.text = title
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.position = Vector3(0,h,.32)
	parent.add_child(tag)
	return tag

func start(ids: Array) -> void:
	for i in ids.size():
		var actor := Actor.new()
		add_child(actor)
		actor.setup(ids[i])
		var color: Color = COLORS[i]
		var guard := _mesh(actor,"ball",Color(color,.24),Vector3.ONE*2.2,Vector3.UP*.95,.54)
		var rim := _mesh(guard,"ring",color,Vector3(1,.24,1),Vector3.ZERO,1.35)
		rim.rotation.x = PI*.5
		var feet := _mesh(actor,"ring",color,Vector3(1.04,.8,.86),Vector3.UP*.035,1.16)
		var tag := _label(actor,"P%d"%(i+1),color,2.24)
		var held := Node3D.new()
		actor.hand.add_child(held)
		var cord := _mesh(actor,"rod",Color("ffbc48"),Vector3.ONE,Vector3(0,1,.33),.6)
		cord.rotation.z = PI*.5
		var loop := _mesh(actor,"ring",Color("ffce63"),Vector3(1.1,1.5,1.1),Vector3(0,1,.33),.75)
		loop.rotation.x = 1.1
		_actors.append({"actor":actor,"held":held,"kind":-1,"guard":guard,"tag":tag,"feet":feet,"cord":cord,"loop":loop})

func _item(parent: Node3D, k: int) -> void:
	var gold := Color("ffac28")
	var steel := Color("25304d")
	match k:
		Sim.SWORD:
			_mesh(parent,"rod",steel,Vector3(.105,.46,.105),Vector3.ZERO)
			_mesh(parent,"ball",gold,Vector3.ONE*.17,Vector3.DOWN*.22,.45)
			_mesh(parent,"box",gold,Vector3(.56,.1,.16),Vector3.UP*.18,.54)
			_mesh(parent,"box",Color("a7edff"),Vector3(.175,.95,.088),Vector3.UP*.697,1.45)
			_mesh(parent,"tip",Color("d0faff"),Vector3(.18,.29,.088),Vector3.UP*1.31,1.45)
			_mesh(parent,"box",Color("0ca8ed"),Vector3(.048,.88,.1),Vector3.UP*.685,.6)
		Sim.HAMMER:
			_mesh(parent,"rod",gold,Vector3(.16,1.17,.16),Vector3.UP*.33)
			_mesh(parent,"box",steel,Vector3(.88,.51,.49),Vector3.UP*.93)
			for s in [-1,1]:
				_mesh(parent,"box",Color("ff5752"),Vector3(.14,.55,.52),Vector3(.35*s,.93,0),.72)
			_mesh(parent,"box",gold,Vector3(.25,.28,.54),Vector3.UP*.93,.54).rotation.z = PI*.25
		Sim.BOMB:
			_mesh(parent,"ball",steel,Vector3.ONE*.62,Vector3.UP*.13)
			_mesh(parent,"rod",gold,Vector3(.09,.23,.09),Vector3.UP*.5)
			_mesh(parent,"ball",Color("ff632a"),Vector3.ONE*.17,Vector3.UP*.65,3.)
			_mesh(parent,"ring",Color("ff3525"),Vector3(.615,1.6,.615),Vector3.UP*.13,2.)
		Sim.BOOST:
			_mesh(parent,"rod",Color("06bfb8"),Vector3(.38,.68,.38),Vector3.UP*.22,.4)
			for y in [-.12,.56]:
				_mesh(parent,"rod",Color.WHITE,Vector3(.39,.06,.39),Vector3.UP*y,.4)
			_mesh(parent,"box",gold,Vector3(.13,.39,.4),Vector3.UP*.22,1.).rotation.z = -.45
		Sim.RAY:
			_mesh(parent,"ball",Color("53edff"),Vector3(1.35,.2,.2),Vector3.ZERO,3.)
			_mesh(parent,"ball",Color.WHITE,Vector3(.94,.1,.22),Vector3.ZERO,3.)

func _update_prop(n: int, it: Dictionary) -> void:
	if n >= _props.size():
		var node := Node3D.new()
		add_child(node)
		var prop := Node3D.new()
		node.add_child(prop)
		var glow := _mesh(node,"ring",Color("ffe26c"),Vector3.ONE,Vector3.ZERO,1.86)
		_props.append({"node":node,"prop":prop,"glow":glow,"label":_label(node,"",Color("ffe480"),1.9),"kind":-1})
	var v: Dictionary = _props[n]
	var ground: bool = it.owner < 0
	if v.kind != it.kind:
		for m in v.prop.get_children(): m.queue_free()
		_item(v.prop,it.kind)
		v.kind = it.kind
		v.label.text = Sim.ITEM_NAMES[it.kind].to_upper()
	v.node.visible = true
	v.node.position = Vector3(it.pos.x,it.pos.y,.43)
	v.label.visible = ground
	v.glow.visible = ground
	v.glow.position.y = -.13
	v.glow.scale = Vector3.ONE*(1.08+.19*sin(_time*5.))
	v.prop.position.y = .2+.08*sin(_time*4.) if ground else 0.
	v.prop.rotation = Vector3(0,.6*sin(3.*_time),-.32) if ground else Vector3(0,0,0 if it.kind == Sim.RAY else _time*15.)
	v.label.position.y = 1.98 if it.kind < 2 else 1.25

func sync(sim: RefCounted, delta: float, remote: bool) -> void:
	_time += delta
	_flash = maxf(0.,_flash-delta)
	var lo := Vector2(-9.6,-1.4)
	var hi := Vector2(9.6,7.9)
	if temple:
		lo = Vector2(-7.,-.82)
		hi = Vector2(7.,6.8)
	for i in sim.fighters.size():
		var f: Dictionary = sim.fighters[i]
		var v: Dictionary = _actors[i]
		var actor: Node3D = v.actor
		var active: bool = f.lives > 0 and f.respawn <= 0.
		var point := Vector3(f.pos.x,f.pos.y,.014*i)
		if remote and actor.visible and point.distance_to(actor.position) < 1.75:
			point = actor.position.lerp(point,1.-exp(-48.*delta))
		actor.visible = active
		if not active: continue
		var anticipate: Vector2 = f.pos + f.vel.limit_length(19.)*.066
		lo = lo.min(anticipate - Vector2(1.39,.62))
		hi = hi.max(anticipate + Vector2(1.39,2.96))
		actor.position = point
		var k: int = f.weapon if f.action == "attack" else f.item
		if k != v.kind:
			for m in v.held.get_children(): m.queue_free()
			v.kind = k
			_item(v.held,k)
		actor.pose(f.action, f.face, f.vel, delta, f.age, f.aim, k)
		v.guard.visible = f.action == "guard"
		v.guard.scale = Vector3.ONE*(1.48+.75*f.guard)
		v.feet.visible = f.grounded
		v.feet.scale = Vector3.ONE*(1.+.14*sin(_time*18.) if f.boost > 0 else 1.)
		v.tag.modulate = Color.WHITE if (f.invuln>0 or f.boost>0) and sin(_time*24.)>0 else COLORS[i]
		var rope: bool = f.id == 1 and f.action == "special" and f.aim != 1
		v.cord.visible = rope
		v.loop.visible = rope
		if rope:
			var dist := 5.34*clampf(minf(f.age/.13,(.47-f.age)/.18),.1,1.)
			v.cord.scale = Vector3(.05,dist,.05)
			v.cord.position.x = dist*f.face*.5
			v.loop.position.x = dist*f.face
	for n in sim.items.size(): _update_prop(n, sim.items[n])
	for n in range(sim.items.size(),_props.size()): _props[n].node.visible = false
	var size := get_viewport().get_visible_rect().size
	var h := maxf((hi.y-lo.y)/.77,(hi.x-lo.x)*size.y/size.x)
	var z := h*.5/tan(deg_to_rad(camera.fov*.5))
	var target := Vector3((hi.x+lo.x)*.5,(hi.y+lo.y)*.5-h*.056,z)
	if temple:
		target.z = 28.
		camera.size = lerpf(camera.size,h,1.-exp(-delta*(12. if h>camera.size else 3.8)))
		camera.position = camera.position.lerp(target,1.-exp(-delta*8.))
	else:
		camera.position = camera.position.lerp(target,1.-exp(-delta*(12. if z>camera.position.z else 4.)))
	camera.h_offset = _flash*sin(_time*109.)*.52

func effects(events: Array) -> void:
	for e: Dictionary in events:
		var point := Vector3(e.pos.x,e.pos.y,.64)
		var tone: Color = COLORS[e.i] if e.i >= 0 and e.i < COLORS.size() else Color("ffde47")
		if SOUNDS.has(e.type):
			var volume := -13. if e.type in ["jump","hit","drop","special"] else -6.
			Sfx.play_at(self,SOUNDS[e.type],point,volume,1.21 if e.type == "hit" else 1.)
		var blast: bool = e.type in ["ko","blast","win"]
		if e.type == "ko":
			var radius := camera.size*.5 if temple else camera.position.z*tan(deg_to_rad(camera.fov*.5))
			var width := radius*get_viewport().get_visible_rect().size.aspect()
			point.x = camera.position.x+clampf(point.x-camera.position.x,-width+.5,width-.5)
			point.y = camera.position.y+clampf(point.y-camera.position.y,-.6*radius,.86*radius)
		if e.type == "hit" or blast:
			tone = Color("ff9d34") if e.type != "ko" else tone
			_flash = .16 if blast else .052
		var burst := Node3D.new()
		add_child(burst)
		burst.position = point
		var ring := _mesh(burst,"ring",tone,Vector3.ONE,Vector3.ZERO,1.55)
		ring.rotation.x = .42 if e.type in ["jump","spawn","drop","pickup"] else PI*.5
		var count := 15 if blast else (8 if e.type in ["block","hit"] else 0)
		for j in count:
			var a := TAU*j/count
			var spark := _mesh(burst,"tip",tone if j%2==0 else Color.WHITE,Vector3(.077,.53,.068),Vector3(sin(a),cos(a),0)*.52,2.)
			spark.rotation.z = -a
		var t := create_tween()
		burst.scale = Vector3.ONE*.23
		var duration := .33 if blast else .21
		t.tween_property(burst,"scale",Vector3.ONE*(4.5 if blast else 1.55),duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		t.parallel().tween_property(ring,"transparency",1.,duration)
		t.tween_callback(burst.queue_free)
