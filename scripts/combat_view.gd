class_name CombatView
extends Control
## Armas e indicadores do Misto e do Twisted Metal.
const AMBER := Color("ffbd46")
const MINT := Color("59e8ba")
const ALERT := Color("ff6553")
const INK := Color("0a1022e8")
const ICE := Color("85d9ff")


class Rig:
	var tracer: MeshInstance3D
	var spark: MeshInstance3D
	var flash: MeshInstance3D
	var loaded: Node3D
	var bomb: Node3D
	var gun: AudioStreamPlayer3D
	var last_gun := 0
	var last_reload := 0


var sim: MatchSim
var cars: Array[Car]
var me: int
var cam: GameCamera
var rigs: Array[Rig] = []
var _last_hp := CombatSim.HP
var _damage := 0.0
var _hit := 0.0
var _frozen := false
var show_radar := true
var _heading := Vector2.UP


func setup_hud(match_sim: MatchSim, nodes: Array[Car], local: int, camera: GameCamera) -> void:
	sim = match_sim
	cars = nodes
	me = local
	cam = camera
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func setup(game: Node3D, match_sim: MatchSim, nodes: Array[Car], local: int, camera: GameCamera) -> void:
	setup_hud(match_sim, nodes, local, camera)
	var gun_model: PackedScene = load("res://assets/weapons/machine_gun.glb")
	var launcher_model: PackedScene = load("res://assets/weapons/bazooka.glb")
	var bomb_model: PackedScene = load("res://assets/weapons/bomb.glb")
	var orange := _paint(Color(1.65, .52, .035))
	var gold := _paint(Color(1.0, .90, .46))
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color("414654")
	steel.metallic = .45
	Sfx.get_stream("bazooka")
	for i in cars.size():
		var car := cars[i]
		var slot := sim.combat.slots[i]
		var rig := Rig.new()
		rigs.append(rig)
		var launcher := _model(car, launcher_model, slot.launcher)
		_model(car, gun_model, slot.gun)
		# Abraçadeiras baixas prendem os dois modelos à carroceria.
		for pos in [slot.gun, slot.launcher]:
			var base := _box(car, steel, Vector3(.074, .105, .13))
			base.position = pos - Vector3.UP * .075
		rig.loaded = _model(launcher, bomb_model, Vector3(0, 0, .0774))
		rig.loaded.scale = Vector3.ONE * .32275
		rig.bomb = _model(game, bomb_model, Vector3.ZERO)
		rig.bomb.visible = false
		var trail := _flare(rig.bomb, orange, .07, .49)
		trail.position.z = .06
		rig.tracer = _box(game, gold, Vector3.ONE)
		rig.tracer.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		rig.spark = _flare(game, gold, .115, .16)
		rig.flash = _flare(car, orange, .063, .18)
		rig.flash.rotation.y = PI
		rig.flash.position = slot.gun + CombatSim.GUN_TIP
		rig.gun = AudioStreamPlayer3D.new()
		rig.gun.stream = Sfx.get_stream("gunfire")
		rig.gun.bus = "Effects"
		rig.gun.volume_db = -13
		rig.gun.max_db = -8
		rig.gun.unit_size = 6
		car.add_child(rig.gun)
		rig.gun.position = slot.gun


static func _model(parent_node: Node3D, scene: PackedScene, pos: Vector3) -> Node3D:
	var model: Node3D = scene.instantiate()
	parent_node.add_child(model)
	model.position = pos
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return model


static func _paint(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	return mat


## Estrela facetada com centro claro e cauda afilada. A mesma malha é
## reutilizada em todos os disparos daquele carro, inclusive no gráfico baixo.
static func _flare(parent_node: Node3D, material: Material, radius: float, length: float) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat := material.duplicate() as StandardMaterial3D
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	st.set_material(mat)
	for k in 12:
		var a := TAU * k / 12
		var b := TAU * (k + 1) / 12
		var p := Vector3(cos(a), sin(a), .5) * radius * (1.0 if k % 2 == 0 else .38)
		var q := Vector3(cos(b), sin(b), .5) * radius * (.38 if k % 2 == 0 else 1.0)
		for apex in [Vector3.ZERO, Vector3.BACK * length]:
			st.set_color(Color(1, .55, .25) if apex == Vector3.ZERO else Color(1, .34, .1))
			st.add_vertex(apex)
			st.set_color(Color.WHITE)
			st.add_vertex(p)
			st.add_vertex(q)
	var node := MeshInstance3D.new()
	node.mesh = st.commit()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent_node.add_child(node)
	return node


static func _box(parent_node: Node3D, material: Material, dimensions: Vector3) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.material = material
	box.size = dimensions
	var node := MeshInstance3D.new()
	node.mesh = box
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent_node.add_child(node)
	return node


static func _facing(dir: Vector3) -> Basis:
	return Basis.looking_at(dir, Vector3.UP if absf(dir.y) < .99 else Vector3.RIGHT)


func sync(replaying: bool, recorded: Array[CombatSim.Slot] = []) -> void:
	var playing := sim.state == MatchSim.State.PLAYING and not replaying
	visible = not replaying and sim.state != MatchSim.State.GAME_OVER and sim.state != MatchSim.State.GOAL
	# Durante os três segundos de demolição a física estaciona o carro sob o campo.
	var freeze := (not cars[me].visible or not recorded.is_empty()) and not replaying
	if not sim.local_multiplayer and _frozen != freeze:
		_frozen = freeze
		cam.set_process(not freeze)
		if not freeze:
			cam.snap()
	for i in rigs.size():
		var r := rigs[i]
		var s := sim.combat.slots[i] if recorded.is_empty() else recorded[i]
		var car := cars[i]
		r.loaded.visible = s.reload == 0
		var firing := playing and car.visible and s.gun_wait > CombatSim.GUN_INTERVAL - 7
		r.flash.visible = firing and s.gun_wait > CombatSim.GUN_INTERVAL - 4
		r.tracer.visible = firing
		r.spark.visible = firing and s.hit
		if firing:
			var start := car.global_transform * (s.gun + CombatSim.GUN_TIP)
			var path := s.end - start
			var length := path.length()
			if length > .03:
				var dir := path / length
				var streak := minf(2.4, length * .65)
				var t := (CombatSim.GUN_INTERVAL - s.gun_wait) / 6.0
				var middle := start + dir * (streak * .5 + (length - streak) * t)
				r.tracer.global_transform = Transform3D(_facing(dir).scaled_local(Vector3(.018, .018, streak)), middle)
			else:
				r.tracer.visible = false
			if s.hit:
				r.spark.global_position = s.end
				if length > .03:
					r.spark.global_basis = _facing(path / length)
				r.spark.reset_physics_interpolation()
			if s.gun_wait > r.last_gun:
				r.gun.pitch_scale = randf_range(.94, 1.06)
				r.gun.play()
				if i == me and s.hit and recorded.is_empty():
					_hit = .11
		if playing and s.reload > r.last_reload and s.reload > CombatSim.RELOAD - 12:
			Sfx.play_at(car.get_parent(), "bazooka", car.global_transform * s.launcher, -6.0)
		var flying := playing and s.flight > 0
		if flying:
			var dir := s.bomb - r.bomb.global_position if r.bomb.visible else -car.global_basis.z
			r.bomb.global_position = s.bomb
			if dir.length_squared() > .0001:
				r.bomb.global_basis = _facing(dir.normalized())
			var scale_factor := lerpf(.33, 1.13, clampf((CombatSim.RELOAD - s.reload) / 2.0, 0, 1))
			r.bomb.scale = Vector3.ONE * scale_factor
			if not r.bomb.visible:
				r.bomb.reset_physics_interpolation()
		r.bomb.visible = flying
		r.last_reload = s.reload
		r.last_gun = s.gun_wait
	if not recorded.is_empty():
		return
	var hp := sim.combat.slots[me].hp
	if hp < _last_hp:
		_damage = .25
	_last_hp = hp


func _process(delta: float) -> void:
	_damage = maxf(0, _damage - delta)
	_hit = maxf(0, _hit - delta)
	if visible:
		queue_redraw()


func _text(at: Vector2, caption: String, px: int, color := Color.WHITE) -> void:
	draw_string(ThemeDB.fallback_font, at, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)


func _draw() -> void:
	if sim.local_multiplayer:
		_draw_local()
		return
	var s := sim.combat.slots[me]
	var origin := Vector2(18, size.y - 166)
	var color := ICE if s.shield > 0 else (MINT if s.hp > 30 else ALERT)
	draw_rect(Rect2(origin, Vector2(302, 102)), INK)
	draw_rect(Rect2(origin, Vector2(4, 102)), color)
	if _damage > 0:
		draw_rect(Rect2(origin, Vector2(302, 102)), Color(ALERT, _damage * 3), false, 3)
	_text(origin + Vector2(16, 25), "VIDA", 16, color)
	_text(origin + Vector2(66, 26), str(s.hp), 21)
	if s.hp == 0:
		_text(origin + Vector2(151, 25), "VOLTA EM %.1f s" % maxf(0, sim.cars[me].demo_respawn_timer), 15, ALERT)
	elif s.shield > 0:
		_text(origin + Vector2(139, 25), "PROTEÇÃO  %.1f s" % (s.shield * RL.DT), 15, ICE)
	for k in 10:
		var bar := Rect2(origin + Vector2(16 + 27 * k, 34), Vector2(24, 8))
		draw_rect(bar, Color("354159"))
		bar.size.x *= clampf((s.hp - k * 10) * .1, 0, 1)
		draw_rect(bar, color)
	var pad := not Input.get_connected_joypads().is_empty()
	_text(origin + Vector2(16, 67), ("L3" if pad else "F") + "   METRALHADORA", 15)
	_text(origin + Vector2(219, 67), "AUTO", 15, ICE)
	_text(origin + Vector2(16, 90), ("↑" if pad else "G") + "   BAZUCA", 15)
	_text(origin + Vector2(219, 90), "PRONTA" if s.reload == 0 else "%.1f s" % (s.reload * RL.DT), 15, AMBER)
	if not cam.current or s.hp <= 0:
		return
	if sim.battle_only and show_radar:
		_draw_radar()
	_draw_targets(Vector2.ONE)


func _draw_targets(projection_scale: Vector2) -> void:
	var target := sim.combat.target(sim, me)
	for i in cars.size():
		if i == me or not cars[i].visible or sim.combat.slots[i].hp <= 0:
			continue
		var pos := cars[i].get_global_transform_interpolated().origin
		if sim.port and PortLayout.blocked(cam.global_position, pos + Vector3.UP * .35):
			continue
		if not cam.is_position_in_frustum(pos):
			continue
		var enemy := sim.combat.slots[i]
		var p := (cam.unproject_position(pos + Vector3.UP * .86) * projection_scale)
		if cam.global_position.distance_to(pos) > 7.0:
			p.y = maxf(p.y, (cam.unproject_position(pos + Vector3.UP * 1.1) * projection_scale).y + 14)
		var tint: Color = ICE if enemy.shield > 0 else Car.TEAM_COLORS[sim.car_team[i]].lightened(.20)
		draw_rect(Rect2(p - Vector2(32, 4), Vector2(64, 8)), INK)
		draw_rect(Rect2(p - Vector2(30, 2), Vector2(.60 * enemy.hp, 4)), tint)
		if i == target:
			var center := (cam.unproject_position(pos + Vector3.UP * .23) * projection_scale)
			var radius := clampf(center.distance_to(p), 20, 80)
			for side in [-1, 1]:
				var v := Vector2(side * radius, 0)
				draw_polyline(PackedVector2Array([center + v + Vector2(-side * 6, -8), center + v, center + v + Vector2(-side * 6, 8)]), Color.WHITE if _hit > 0 else AMBER, 3, true)


## Só no porto. Mantém a escala dos obstáculos, dos carros e do alcance da arma.
func _radar_port(origin: Vector3, right: Vector2, center: Vector2, radius: float) -> void:
	var scale_m := (radius - 5) / CombatSim.GUN_RANGE
	var axes := Transform2D(Vector2(right.x, -_heading.x), Vector2(right.y, -_heading.y), center)
	for box: AABB in PortLayout.BOXES:
		var mid := box.get_center() - origin
		var along_x := box.size.x > box.size.z
		var axis := Vector2.RIGHT if along_x else Vector2.DOWN
		var delta := Vector2(mid.x, mid.z)
		# Interseção do eixo maior com o círculo do radar.
		var side := delta.cross(axis)
		if absf(side) >= CombatSim.GUN_RANGE:
			continue
		var reach := sqrt(CombatSim.GUN_RANGE ** 2 - side * side)
		var half := maxf(box.size.x, box.size.z) * .5
		var a := maxf(-half, -reach - delta.dot(axis))
		var b := minf(half, reach - delta.dot(axis))
		if b > a:
			draw_line(axes * ((delta + a * axis) * scale_m), axes * ((delta + b * axis) * scale_m),
					Color("829bb6"), minf(box.size.x, box.size.z) * scale_m, true)
	for k in sim.pad_pos.size():
		if not sim.pad_big[k] or sim.pad_timer[k] > 0.0:
			continue
		var pad := sim.pad_pos[k] - origin
		var flat := Vector2(pad.x, pad.z)
		if flat.length_squared() < CombatSim.GUN_RANGE ** 2:
			var pos := axes * (flat * scale_m)
			draw_circle(pos, 4.0, Color("ffce5238"), true, -1, true)
			draw_circle(pos, 2.5, Color("ffdf66"), true, -1, true)


## O topo acompanha a frente do carro. Inimigos são losangos, aliados são
## círculos. A borda indica a direção de quem passou do alcance do tiro.
func _draw_radar() -> void:
	const CENTER := Vector2(99, 100)
	const RADIUS := 74.0
	var t := cars[me].get_global_transform_interpolated()
	var forward := Vector2(-t.basis.z.x, -t.basis.z.z)
	if forward.length_squared() > .04:
		_heading = forward.normalized()
	var right := Vector2(-_heading.y, _heading.x)
	var own: Color = Car.TEAM_COLORS[sim.car_team[me]].lightened(.25)
	draw_circle(CENTER, RADIUS + 3, Color("071225d9"), true, -1, true)
	draw_arc(CENTER, RADIUS, 0, TAU, 64, Color(own, .6), 1.8, true)
	draw_arc(CENTER, RADIUS * .5, 0, TAU, 48, Color(own, .26), 1.2, true)
	draw_line(CENTER + Vector2.LEFT * RADIUS, CENTER + Vector2.RIGHT * RADIUS, Color(own, .17), 1)
	draw_line(CENTER, CENTER + Vector2.DOWN * RADIUS, Color(own, .17), 1)
	if sim.port:
		_radar_port(t.origin, right, CENTER, RADIUS)
	var arc := acos(CombatSim.AIM_COS)
	var left_tip := CENTER + Vector2.UP.rotated(-arc) * RADIUS
	var right_tip := CENTER + Vector2.UP.rotated(arc) * RADIUS
	draw_colored_polygon(PackedVector2Array([CENTER, left_tip, right_tip]), Color(AMBER, .16))
	draw_arc(CENTER, RADIUS, -PI * .5 - arc, -PI * .5 + arc, 10, AMBER, 3, true)
	for i in cars.size():
		if i == me or not cars[i].visible or sim.combat.slots[i].hp <= 0:
			continue
		var offset := cars[i].get_global_transform_interpolated().origin - t.origin
		var flat := Vector2(offset.x, offset.z)
		var delta := Vector2(flat.dot(right), -flat.dot(_heading))
		var distance := clampf(delta.length() / CombatSim.GUN_RANGE, 0, 1)
		# Uma escala não linear deixa espaço entre os carros em combate próximo.
		var d := maxf(10, distance * (RADIUS - 5)) if sim.port else lerpf(11, RADIUS - 5, sqrt(distance))
		var pos := CENTER + delta.normalized() * d
		var tint: Color = Car.TEAM_COLORS[sim.car_team[i]].lightened(.28)
		if sim.car_team[i] == sim.car_team[me]:
			draw_circle(pos, 4, tint, true, -1, true)
		else:
			draw_colored_polygon(PackedVector2Array([pos + Vector2.UP * 6, pos + Vector2.RIGHT * 5,
					pos + Vector2.DOWN * 6, pos + Vector2.LEFT * 5]), tint)
		if sim.combat.slots[i].shield > 0:
			draw_arc(pos, 8, 0, TAU, 16, ICE, 1.5, true)
	draw_colored_polygon(PackedVector2Array([CENTER + Vector2(0, -9), CENTER + Vector2(7, 7),
			CENTER + Vector2(0, 4), CENTER + Vector2(-7, 7)]), Color.WHITE)


## Os modelos e efeitos de todas as armas são montados uma única vez.
## Os outros quadrantes só desenham informações, na escala da interface.
func _draw_local() -> void:
	var s := sim.combat.slots[me]
	if s.hp <= 0:
		return
	var hp_color := ICE if s.shield > 0 else (MINT if s.hp > 30 else ALERT)
	var pad := cam.device >= 0
	var at := Vector2(14, size.y - 73)
	draw_rect(Rect2(at, Vector2(199, 60)), INK)
	draw_rect(Rect2(at, Vector2(4, 60)), hp_color)
	_text(at + Vector2(14, 23), "VIDA  %d" % s.hp, 17, hp_color)
	draw_rect(Rect2(at + Vector2(103,12), Vector2(82,9)), Color("354159"))
	draw_rect(Rect2(at + Vector2(103,12), Vector2(.82 * s.hp,9)), hp_color)
	var key := "↑" if pad else "G"
	_text(at + Vector2(14, 48), key + "  BAZUCA", 16)
	_text(at + Vector2(116, 48), "PRONTA" if s.reload == 0 else "%.1f s" % (s.reload * RL.DT), 15, AMBER)
	if sim.battle_only and show_radar:
		var scale_radar := .65 if size.y < 600 else .83
		draw_set_transform(Vector2(size.x - 196.0 * scale_radar, 0), 0, Vector2.ONE * scale_radar)
		_draw_radar()
		draw_set_transform(Vector2.ZERO, 0)
	_draw_targets(size / cam.get_viewport().get_visible_rect().size)
