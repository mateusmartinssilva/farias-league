extends Control
## Painel de cada piloto, desenhado na resolução da interface.
const Race := preload("res://scripts/kart_race.gd")
const INK := Color("071223eb")
const WHITE := Color("f7fbff")
const DIM := Color("afc3dc")
const GOLD := Color("ffcb63")
const MINT := Color("6de7c3")
var race: Race
var cam: GameCamera
var me: int
var watching := -1
var _compact := false
var _route := PackedVector2Array()
var _boxes := PackedVector2Array()
var _center := Vector2.ZERO
var _scale := 1.0
var _font: Font
var _panels := {}


func setup(r: Race, index: int, camera: GameCamera) -> void:
	race = r
	me = index
	cam = camera
	_compact = race.local_multiplayer
	theme = UI.theme()
	_font = get_theme_default_font()
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	var rect := Rect2(r.track.point(0), Vector2.ZERO)
	for n in 361:
		var p := r.track.point(r.track.length * n / 360.0)
		rect = rect.expand(p)
		_route.append(p)
	_center = rect.get_center()
	_scale = (122.0 if _compact else 200.0) / maxf(rect.size.x, rect.size.y)
	for p in race.boxes:
		_boxes.append((Race.xz(p) - _center) * _scale)
	for i in _route.size():
		_route[i] = (_route[i] - _center) * _scale


static func stamp(t: float) -> String:
	var cs := floori(t * 100)
	return "%d:%02d.%02d" % [cs / 6000, cs / 100 % 60, cs % 100]


func _box(p: Vector2, dims: Vector2, color := INK) -> void:
	if not _panels.has(color):
		var style := StyleBoxFlat.new()
		style.bg_color = color
		style.set_corner_radius_all(9)
		_panels[color] = style
	draw_style_box(_panels[color], Rect2(p, dims))


func _text(p: Vector2, label: String, px: int, color := WHITE, width := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(_font, p, label, align, width, px, color)


func _map() -> void:
	var extent := 150.0 if _compact else 242.0
	var at := Vector2(size.x - extent - 14, 14)
	_box(at, Vector2(extent, extent), Color("071223be"))
	draw_set_transform(at + Vector2.ONE * extent * .5)
	var w := 3.0 if _compact else 5.0
	draw_polyline(_route, Color("081323"), w + 2, true)
	draw_polyline(_route, Color("c5d6dc"), w, true)
	draw_rect(Rect2(_route[0] - Vector2(5,2), Vector2(10,4)), GOLD)
	var pilot := watching if watching >= 0 else me
	for k in _boxes.size():
		if not (race.slots[pilot].picked & (1 << k)):
			var radius := 3.2 if _compact else 4.6
			draw_circle(_boxes[k], radius + 1.5, INK, true, -1, true)
			draw_circle(_boxes[k], radius, MINT, true, -1, true)
	for n in range(race.cars.size(), -1, -1):
		var i := n - 1 if n > 0 else me
		if (n > 0 and i == me) or race.slots[i].gone or race.slots[i].finish >= 0:
			continue
		var point := (Race.xz(race.cars[i].pos) - _center) * _scale
		if i == (watching if watching >= 0 else me):
			var f := Race.xz(race.cars[i].forward())
			var side := Vector2(-f.y, f.x)
			draw_circle(point, 9.0, INK, true, -1, true)
			draw_colored_polygon(PackedVector2Array([point + f * 10, point - f*6 + side*6, point - f*3, point - f*6 - side*6]), GOLD)
		else:
			draw_circle(point, 5.5, INK, true, -1, true)
			draw_circle(point, 4.0, Race.COLORS[i], true, -1, true)
	draw_set_transform(Vector2.ZERO)


func _draw() -> void:
	var s := race.slots[me]
	var driver := watching if watching >= 0 else me
	var car := race.cars[driver]
	var color: Color = Race.COLORS[me]
	var z := .74 if _compact else 1.0
	var margin := 14.0 if _compact else 25.0
	_map()
	draw_set_transform(Vector2.ONE * margin, 0.0, Vector2.ONE * z)
	_box(Vector2.ZERO, Vector2(288,92))
	draw_rect(Rect2(0, 9, 5, 73), color)
	_text(Vector2(14, 60), "%dº" % s.rank, 51, color)
	_text(Vector2(94, 36), "VOLTA  %d / %d" % [mini(race.lap_limit, s.laps + 1), race.lap_limit], 24)
	_text(Vector2(94, 67), ("J%d   " % (me+1) if _compact else "") + race.car_name[me], 21, DIM, 180)
	draw_rect(Rect2(14,80,260,4), Color("40506a"))
	draw_rect(Rect2(14,80,260 * clampf(s.meters / (race.track.length * race.lap_limit),0,1),4), color)
	if not _compact:
		_box(Vector2(0,100), Vector2(288,53))
		_text(Vector2(15,135), "TEMPO", 18, DIM)
		_text(Vector2(91,137), stamp(race.clock), 29, WHITE, 183, HORIZONTAL_ALIGNMENT_RIGHT)
		for pos in race.order.size():
			var i := race.order[pos]
			if race.slots[i].gone:
				continue
			var p := Vector2(0, 166 + 37 * pos)
			_box(p, Vector2(234,34), INK if i == me else Color("071223ba"))
			_text(p + Vector2(12,25), str(pos+1), 20, Race.COLORS[i])
			_text(p + Vector2(45,25), race.car_name[i], 20, WHITE if i == me else DIM, 181)
	draw_set_transform(size - Vector2.ONE * margin - Vector2(229,106) * z, 0.0, Vector2.ONE * z)
	_box(Vector2.ZERO, Vector2(229,106))
	_text(Vector2(12, 42), str(roundi(Race.xz(car.vel).length() * 3.6)), 39, WHITE, 65, HORIZONTAL_ALIGNMENT_RIGHT)
	_text(Vector2(84, 40), "km/h", 17, DIM)
	_text(Vector2(143, 37), str(race.slots[driver].hp), 20, MINT if race.slots[driver].hp > 26 else Color("ff887c"), 37, HORIZONTAL_ALIGNMENT_RIGHT)
	_text(Vector2(185,37), "HP", 16, DIM)
	_text(Vector2(15, 75), "BOOST", 20, GOLD)
	if not car.is_boosting and not race.slots[driver].grass and car.boost < 99.9 and race.slots[driver].finish < 0:
		var wait := maxf(0, Race.BOOST_DELAY - car.time_since_boosted)
		var status := "+4/s" if wait <= 0 else ("SOLTE" if car.last_controls.boost else "%.1fs" % wait)
		_text(Vector2(86, 74), status, 16, MINT if wait <= 0 else DIM, 65, HORIZONTAL_ALIGNMENT_CENTER)
	_text(Vector2(139,75), str(roundi(car.boost)), 24, GOLD, 74, HORIZONTAL_ALIGNMENT_RIGHT)
	draw_rect(Rect2(16,84,197,8), Color("41536b"))
	draw_rect(Rect2(16,84,1.97 * car.boost,8), GOLD)
	draw_set_transform(Vector2(margin, size.y - margin - (138 if s.item and watching < 0 else 110)*z), 0, Vector2.ONE*z)
	if watching >= 0:
		_box(Vector2.ZERO, Vector2(288, 110))
		_text(Vector2(15, 40), "ACOMPANHANDO", 19, DIM)
		_text(Vector2(15, 83), race.car_name[watching], 24, Race.COLORS[watching], 260)
	else:
		_item(s)
	draw_set_transform(Vector2.ZERO)
	var msg := ""
	var tint := GOLD
	if s.finish >= 0:
		msg = "%dº LUGAR   ·   %s" % [s.rank, stamp(s.finish)]
	elif car.is_demoed:
		msg = "RETORNO EM %.1f s" % car.demo_respawn_timer
	elif s.slip > 0:
		msg = "DERRAPANDO!"
	elif s.wrong > .65:
		msg = "SENTIDO CONTRÁRIO"
	elif s.grass:
		msg = "FORA DA PISTA   ·   MENOS TRAÇÃO"
	elif s.notice > 0:
		msg = "ÚLTIMA VOLTA" if s.laps == race.lap_limit - 1 else "VOLTA %d" % (s.laps + 1)
	elif cam.rear_allowed and GameInput.rear_pressed(cam.device):
		msg = "RETROVISOR"
	elif s.shield > 0:
		msg = "PROTEÇÃO  %.1f s" % s.shield
		tint = MINT
	elif race.finish_left >= 0 and not _compact:
		msg = "RESTAM %d s" % ceili(race.finish_left)
	if not msg.is_empty():
		var w := 370.0 if _compact else 430.0
		var p := Vector2((size.x-w)*.5, size.y - (170 if _compact else 95))
		_box(p, Vector2(w, 40))
		_text(p + Vector2(0,28), msg, 20 if _compact else 24, tint, w, HORIZONTAL_ALIGNMENT_CENTER)
	if race.state == MatchSim.State.COUNTDOWN or race.clock < .65:
		var n := str(ceili(race.state_timer)) if race.state == MatchSim.State.COUNTDOWN else "VAI!"
		var p := Vector2(size.x * .5, size.y * .34)
		var px := 56 if _compact else 94
		draw_string_outline(_font, p - Vector2(125,0), n, HORIZONTAL_ALIGNMENT_CENTER, 250, px, 13, INK)
		_text(p - Vector2(125,0), n, px, GOLD, 250, HORIZONTAL_ALIGNMENT_CENTER)


func _item(s: Dictionary) -> void:
	var pad := cam.device >= 0 or (cam.device == GameInput.ANY_DEVICE and not Input.get_connected_joypads().is_empty())
	var button := "A" if pad else "BOTÃO DIREITO"
	var item: int = s.item
	_box(Vector2.ZERO, Vector2(288, 138 if item else 110))
	if not item:
		_text(Vector2(15, 45), "? ", 39, GOLD)
		_text(Vector2(53, 38), "PEGUE UMA CAIXA", 22)
		_text(Vector2(17, 79), button + "   ·   USAR ITEM", 18, DIM)
		return
	var color: Color = Race.ITEM_COLORS[item]
	_text(Vector2(15, 33), Race.ITEMS[item], 24, color)
	if item == Race.Item.BAZOOKA:
		_text(Vector2(200, 33), "× %d" % s.ammo, 23, WHITE, 72, HORIZONTAL_ALIGNMENT_RIGHT)
	var action := button + "   ·   ATIVAR"
	if item == Race.Item.BANANA:
		action = button + "   ·   SOLTAR"
	elif item == Race.Item.BAZOOKA:
		action = button + "   ·   ATIRAR"
	elif item == Race.Item.GUN and s.active:
		action = "SEGURE " + button
	elif s.active:
		action = "ATIVO"
	_text(Vector2(15, 61), action, 18, WHITE)
	var duration := Race.EFFECT_TIME if s.active else Race.HOLD_TIME
	draw_rect(Rect2(16,82,173,9), Color("41536b"))
	draw_rect(Rect2(16,82,173 * clampf(s.time/duration,0,1),9), color)
	_text(Vector2(189,95), "%.1f s" % s.time, 21, color, 84, HORIZONTAL_ALIGNMENT_RIGHT)
	_text(Vector2(15, 122), ("DIRECIONAL ↓" if pad else "R") + "   ·   DESCARTAR", 17, DIM)
