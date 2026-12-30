extends Node3D
## Visual compartilhado por todas as câmeras da corrida. A simulação é a única
## fonte do estado dos itens, tanto na máquina do host quanto nos clientes.

const BOX := preload("res://assets/kart/items/box.glb")
const PEEL := preload("res://assets/kart/items/banana.glb")
const MUSHROOM := preload("res://assets/kart/items/mushroom.glb")
const LAUNCHER := preload("res://assets/weapons/bazooka.glb")
const GUN := preload("res://assets/weapons/machine_gun.glb")
const BOMB := preload("res://assets/weapons/bomb.glb")
const COLORS := [Color("ffb20a"), Color("20dfed"), Color("ff4976"), Color("8b65ff"), Color("45e593")]
const RED := Color("ff6434")
const GOLD := Color("ffd95c")


class Rig:
	var gun: Node3D
	var launcher: Node3D
	var loaded: Node3D
	var flash: MeshInstance3D
	var tracer: MeshInstance3D
	var spark: MeshInstance3D
	var mushroom: MeshInstance3D
	var gunfire: AudioStreamPlayer3D
	var last_wait := 0.0


var _race
var _cars: Array[Car]
var _time := 0.0
var _ring_count := 0
var _star_count := 0
var _rigs: Array[Rig] = []
var _projectiles: Array[Node3D] = []
var _boxes: Array[MeshInstance3D] = []
var _halos: Array[MeshInstance3D] = []
var _views: Array = []
var _peels: MultiMesh
var _rings: MultiMesh
var _stars: MultiMesh
var _was_available := PackedInt32Array()
var _burst := PackedFloat32Array()
var _ground: Array[Basis] = []
var _orange := CombatView._paint(Color(1.8, .45, .035))
var _gold := CombatView._paint(Color(1.55, .94, .39))


func setup(race, car_nodes: Array[Car], views: Array) -> void:
	_views = views
	_race = race
	_cars = car_nodes
	# sync() já roda por quadro. Armas filhas dos carros acompanham a suspensão.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var count: int = race.boxes.size()
	_was_available.resize(count)
	_burst.resize(count)
	for point: Vector3 in race.boxes:
		_ground.append(_road_basis(point))
	var box_mesh := _mesh(BOX)
	# Quatro caixas com camada por câmera. Coletar na tela de um piloto
	# não faz a caixa sumir na tela de quem ainda não passou por ela.
	var halo_mesh := _ring_mesh()
	var paint := _box_material(box_mesh)
	for k in count:
		var box := MeshInstance3D.new()
		box.mesh = box_mesh
		box.material_override = paint
		box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(box)
		box.set_instance_shader_parameter("tint", COLORS[k % COLORS.size()])
		_boxes.append(box)
		var halo := MeshInstance3D.new()
		halo.mesh = halo_mesh
		halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(halo)
		_halos.append(halo)
	_peels = _batch(_mesh(PEEL), maxi(8, car_nodes.size() * 2))
	_rings = _batch(_ring_mesh(), count + 32, true)
	_stars = _batch(_star_mesh(), (count + car_nodes.size()) * 8, true)
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color("414654")
	steel.metallic = .45
	var mushroom := _mesh(MUSHROOM)
	for i in car_nodes.size():
		_add_rig(car_nodes[i], race.mounts.slots[i], steel, mushroom)
		_add_bomb()
	sync(0.0)


# Cada GLB de item é uma única malha com origem e escala já ajustadas.
static func _mesh(scene: PackedScene) -> Mesh:
	var root := scene.instantiate()
	var mesh: Mesh = root.find_children("*", "MeshInstance3D", true, false)[0].mesh
	root.free()
	return mesh


func _batch(mesh: Mesh, capacity: int, colors := false, paint: Material = null) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = colors
	batch.mesh = mesh
	batch.instance_count = capacity
	batch.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.material_override = paint
	add_child(node)
	return batch


# A cor varia só no metal amarelo da textura original. A interrogação e
# seus rebites mantêm o contraste mesmo à sombra ou com brilho desligado.
static func _box_material(mesh: Mesh) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
uniform sampler2D albedo : source_color, filter_linear_mipmap;
instance uniform vec4 tint : source_color = vec4(1.0);
void fragment() {
	vec3 base = texture(albedo, UV).rgb;
	float paint = smoothstep(0.025, 0.20, base.g - base.b);
	vec3 enamel = tint.rgb * (0.40 + base.r * 0.5);
	ALBEDO = mix(base * 0.9, enamel, paint);
	EMISSION = ALBEDO * mix(0.15, 0.21, paint);
	ROUGHNESS = 0.36;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	var source := mesh.surface_get_material(0) as StandardMaterial3D
	mat.set_shader_parameter("albedo", source.albedo_texture)
	return mat


static func _colored() -> SurfaceTool:
	var st := SurfaceTool.new()
	var mat := CombatView._paint(Color.WHITE)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	return st


# Faixa interrompida no asfalto, com três segmentos mais claros.
static func _ring_mesh() -> Mesh:
	var st := _colored()
	for k in 36:
		if k % 12 == 0:
			continue
		var a := Vector3.RIGHT.rotated(Vector3.UP, TAU * k / 36)
		var b := Vector3.RIGHT.rotated(Vector3.UP, TAU * (k + 1) / 36)
		var inner := .85 if k % 12 == 1 else .944
		st.set_color(Color.WHITE if k % 12 <= 2 else Color(.66, .66, .66))
		for v: Vector3 in [a, b, a * inner, b, b * inner, a * inner]:
			st.add_vertex(v)
	return st.commit()


static func _star_mesh() -> Mesh:
	var st := _colored()
	for k in 4:
		var a := Vector3.RIGHT.rotated(Vector3.UP, PI * .5 * k)
		var b := a.rotated(Vector3.UP, PI * .5)
		for tip: Vector3 in [Vector3.UP, Vector3.DOWN]:
			st.set_color(Color.WHITE)
			st.add_vertex(tip)
			st.set_color(Color(.75, .75, .75))
			st.add_vertex(.48 * a)
			st.add_vertex(.48 * b)
	return st.commit()


# Inclinação do asfalto amostrada uma vez por caixa, não a cada quadro.
func _road_basis(p: Vector3) -> Basis:
	var at := Vector2(p.x, p.z)
	var dx: float = _race.track.height_at(at + .35 * Vector2.RIGHT) - _race.track.height_at(at - .35 * Vector2.RIGHT)
	var dz: float = _race.track.height_at(at + .35 * Vector2.DOWN) - _race.track.height_at(at - .35 * Vector2.DOWN)
	return Basis(Quaternion(Vector3.UP, Vector3(-dx, .7, -dz).normalized()))


# O tamanho dos lotes só cresce quando a quantidade simultânea bate um recorde.
static func _reserve(batch: MultiMesh, needed: int) -> void:
	if needed > batch.instance_count:
		batch.instance_count = maxi(needed, batch.instance_count * 2)


static func _place(batch: MultiMesh, n: int, basis: Basis, pos: Vector3, color: Color) -> void:
	batch.set_instance_transform(n, Transform3D(basis, pos))
	batch.set_instance_color(n, color)


func _burst_stars(center: Vector3, amount: float, radius: float, color: Color) -> void:
	for k in 8:
		var v := Vector3.RIGHT.rotated(Vector3.UP, k * PI * .25 + amount)
		var pos := center + v * radius * (.35 + .65 * amount)
		pos.y += radius * (sin(amount * PI) * .48 + (k % 3) * .15)
		var size := radius * (.14 - .135 * amount)
		_place(_stars, _star_count, Basis.IDENTITY.scaled(Vector3.ONE * size), pos, color if k % 2 else GOLD)
		_star_count += 1


func _pickups(delta: float) -> void:
	for i in _boxes.size():
		var pos: Vector3 = _race.boxes[i]
		var mask := 0
		var available := 0
		for j in _views.size():
			var hud = _views[j]
			var pilot: int = hud.watching if hud.watching >= 0 else hud.me
			if _race.slots[pilot].picked & (1 << i):
				continue
			var layer := (1 << (j + 8)) if _race.local_multiplayer else 1
			available |= layer
			# Ao passar com um item guardado a caixa continua disponível,
			# mas não deve aparecer entre a câmera e o piloto.
			var eye: Vector3 = hud.cam.global_position
			var focus: Vector3 = _cars[pilot].global_position + .33 * Vector3.UP
			var box_origin := pos + .65 * Vector3.UP
			if box_origin.distance_squared_to(focus) < 81.0:
				var nearest := Geometry3D.get_closest_point_to_segment(box_origin, eye, focus)
				if box_origin.distance_squared_to(nearest) < 1.04:
					continue
			mask |= layer
		if _was_available[i] & ~available:
			_burst[i] = .35
		_was_available[i] = available
		if _burst[i] > 0:
			_burst_stars(pos + .65 * Vector3.UP, 1.0 - _burst[i] / .35, .86, COLORS[i % COLORS.size()])
			_burst[i] = maxf(0, _burst[i] - delta)
		_boxes[i].layers = mask
		_halos[i].layers = mask
		if not mask:
			continue
		var phase := _time * 2.1 + i * 1.38
		var bob := sin(phase)
		var spin := Basis(Vector3.UP, phase * .81) * Basis(Vector3.FORWARD, .11 * bob)
		var center := pos + Vector3.UP * (.655 + .068 * bob)
		_boxes[i].transform = Transform3D(spin, center)
		var ring := _ground[i] * Basis(Vector3.UP, -phase * .56)
		_halos[i].transform = Transform3D(ring.scaled(Vector3.ONE * (.64 + bob * .03)), pos + .027 * Vector3.UP)


func _traps() -> void:
	_reserve(_peels, _race.bananas.size())
	var n := 0
	for b: Dictionary in _race.bananas:
		var pos: Vector3 = b.pos
		var phase := _time * 4.0 + pos.x
		var pulse := .97 + .03 * sin(phase * 2.0)
		var yaw := Basis(Vector3.UP, phase * .58)
		var pose := yaw.scaled_local(Vector3(1, pulse, 1))
		_peels.set_instance_transform(n, Transform3D(pose, pos + .015 * Vector3.UP))
		n += 1
		var ring := yaw.scaled(Vector3.ONE * (.47 + .03 * sin(phase)))
		_place(_rings, _ring_count, ring, pos + .039 * Vector3.UP, GOLD if b.ttl > 1.0 or sin(phase * 5) > 0 else RED)
		_ring_count += 1
	_peels.visible_instance_count = n


func _add_rig(car: Car, mount: CombatSim.Slot, steel: Material, mushroom: Mesh) -> void:
	var rig := Rig.new()
	_rigs.append(rig)
	rig.gun = CombatView._model(car, GUN, mount.gun)
	rig.launcher = CombatView._model(car, LAUNCHER, mount.launcher)
	for weapon: Node3D in [rig.gun, rig.launcher]:
		var support := CombatView._box(weapon, steel, Vector3(.074, .105, .13))
		support.position.y = -.075
		weapon.hide()
	rig.loaded = CombatView._model(rig.launcher, BOMB, Vector3(0, 0, .0774))
	rig.loaded.scale = Vector3.ONE * .32275
	rig.flash = CombatView._flare(rig.gun, _orange, .09, .23)
	rig.flash.rotation.y = PI
	rig.flash.position = CombatSim.GUN_TIP
	rig.gunfire = AudioStreamPlayer3D.new()
	rig.gunfire.stream = Sfx.get_stream("gunfire")
	rig.gunfire.bus = "Effects"
	rig.gunfire.volume_db = -13
	rig.gunfire.max_db = -8
	rig.gunfire.unit_size = 6
	rig.gun.add_child(rig.gunfire)
	rig.gunfire.position = CombatSim.GUN_TIP
	rig.tracer = CombatView._box(self, _gold, Vector3.ONE)
	rig.spark = CombatView._flare(self, _gold, .14, .2)
	rig.mushroom = MeshInstance3D.new()
	rig.mushroom.mesh = mushroom
	rig.mushroom.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(rig.mushroom)


# Compartilha modelos, suportes, boca dos canos e clarões com o combate da arena.
func _weapon(i: int, slot: Dictionary, active: bool) -> void:
	var rig := _rigs[i]
	var wait: float = slot.gun_wait
	rig.launcher.visible = active and slot.item == _race.Item.BAZOOKA
	rig.loaded.visible = rig.launcher.visible and slot.ammo > 0 and wait <= 0.0
	rig.gun.visible = active and slot.item == _race.Item.GUN
	# Um tiro por reinício do intervalo, mesmo se vários quadros compartilharem
	# o pacote de rede. O áudio é do carro e não se repete por câmera.
	if rig.gun.visible and wait > rig.last_wait:
		rig.gunfire.pitch_scale = randf_range(.94, 1.06)
		rig.gunfire.play()
	rig.last_wait = wait if rig.gun.visible else 0.0
	var firing := rig.gun.visible and wait > .044
	rig.flash.visible = firing and wait > .087
	rig.tracer.visible = firing
	rig.spark.visible = firing and slot.hit
	if not firing:
		return
	var start := rig.gun.get_global_transform_interpolated() * CombatSim.GUN_TIP
	var path: Vector3 = slot.end - start
	var distance := path.length()
	if distance < .03:
		rig.tracer.hide()
		rig.spark.hide()
		return
	var dir := path / distance
	var facing := CombatView._facing(dir)
	var length := minf(2.4, distance * .63)
	var t := clampf((.12 - wait) / .076, 0.0, 1.0)
	var mid := start + dir * (length * .5 + (distance - length) * t)
	rig.tracer.global_transform = Transform3D(facing.scaled_local(Vector3(.025, .025, length)), mid)
	if rig.spark.visible:
		rig.spark.global_transform = Transform3D(facing, slot.end)


func _giant(i: int, slot: Dictionary, active: bool) -> void:
	var mushroom := _rigs[i].mushroom
	var growing: bool = active and slot.item == _race.Item.GIANT
	var age: float = _race.EFFECT_TIME - slot.time
	mushroom.visible = growing and age < .85
	if not mushroom.visible:
		return
	var pose := _cars[i].get_global_transform_interpolated()
	var k := clampf(age / .85, 0.0, 1.0)
	var center := pose.origin + Vector3.UP * (float(slot.scale) * 1.04 + .12 + .48 * sin(k * PI))
	var size := .1 + 1.35 * smoothstep(0, .25, k) * (1.0 - smoothstep(.64, 1, k))
	var spin := pose.basis.orthonormalized() * Basis(Vector3.UP, sin(k * TAU) * .58)
	mushroom.global_transform = Transform3D(spin.scaled(Vector3.ONE * size), center)
	_burst_stars(pose.origin, k, 2.2, RED)


func _add_bomb() -> void:
	var model := CombatView._model(self, BOMB, Vector3.ZERO)
	model.hide()
	var tail := CombatView._flare(model, _orange, .084, .62)
	tail.position.z = .07
	_projectiles.append(model)


func _bombs() -> void:
	# Uma mesma arma pode ter duas bombas em voo. Não vincular o projétil ao
	# slot que já pode estar vazio ou com outro item quando ele atinge o alvo.
	var n := 0
	for bomb: Dictionary in _race.bombs:
		if n == _projectiles.size():
			_add_bomb()
		var model := _projectiles[n]
		var dir: Vector3 = bomb.dir
		if not dir.is_zero_approx():
			var view := CombatView._facing(dir.normalized()).scaled(Vector3.ONE * 1.27)
			model.global_transform = Transform3D(view, bomb.pos)
			model.show()
			n += 1
	for k in range(n, _projectiles.size()):
		_projectiles[k].hide()


func sync(delta: float) -> void:
	_time += delta
	_ring_count = 0
	_star_count = 0
	_reserve(_rings, _race.boxes.size() + _race.bananas.size())
	_pickups(delta)
	_traps()
	_bombs()
	for i in _rigs.size():
		var slot: Dictionary = _race.slots[i]
		if slot.is_empty():
			_rigs[i].spark.hide()
			_rigs[i].tracer.hide()
			_rigs[i].mushroom.hide()
			continue
		var active: bool = slot.active and _cars[i].visible and not _race.cars[i].is_demoed
		_weapon(i, slot, active)
		_giant(i, slot, active)
	_rings.visible_instance_count = _ring_count
	_stars.visible_instance_count = _star_count
