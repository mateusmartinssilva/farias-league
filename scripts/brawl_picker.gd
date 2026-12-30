extends Control
## Seleção da Rixa dos Pilotos. O host resolve as escolhas e confirmações.
signal picked(id: int)
signal confirmed_local
signal cancelled

const Actor := preload("res://scripts/brawl_actor.gd")
const Sim := preload("res://scripts/brawl_sim.gd")
const NAMES := ["Buzz", "Woody", "Shrek", "John Wick"]
const MOVES := [
	"Dispara em linha reta para acertar\ninimigos à distância.",
	"Puxa o adversário para perto.\nEmende um golpe assim que ele chegar.",
	"Abala o chão e lança para longe\nquem estiver ao redor.",
	"Avança com uma voadora para\nsurpreender quem está à frente."
]
const TONES := [Color("50c4ff"), Color("ffad47"), Color("afdf56"), Color("e79aff")]
const INK := Color("091328")
const CARD_X := 56
const CARD_Y := 126
const CARD_W := 357
const STEP := 377
const CARD_H := 506

var _actors: Array[Node3D] = []
var _cards: Array[Button] = []
var _strips: Array[Panel] = []
var _roster := Control.new()
var _back: Button
var _ok: Button
var _counter: Label
var _preview: SubViewport
var _elapsed := 0.
var _signature: Array = []


func _text(parent: Node, content: String, px: int, color: Color, box: Rect2, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var label := UI.label(content, px, color)
	label.horizontal_alignment = align
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.position = box.position
	label.size = box.size
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.clip_text = true
	parent.add_child(label)
	return label


func _panel(parent: Node, rect: Rect2, style: StyleBoxFlat) -> Panel:
	var panel := Panel.new()
	panel.position = rect.position
	panel.size = rect.size
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(panel)
	return panel


func _button(content: String, rect: Rect2, callback: Callable) -> Button:
	var button := UI.button(content, callback, 0, 22)
	button.focus_mode = FOCUS_NONE
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	button.position = rect.position
	button.size = rect.size
	add_child(button)
	return button


func _ready() -> void:
	size = Vector2(1600, 900)
	theme = UI.theme()
	var bg := ColorRect.new()
	bg.color = Color("071326")
	bg.position = Vector2(-2400,-900)
	bg.size = Vector2(6400,2700)
	bg.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(bg)
	var glow := Gradient.new()
	glow.colors = PackedColorArray([Color("14447b"), Color("10274b"), Color("071326")])
	var tex := GradientTexture2D.new()
	tex.gradient = glow
	tex.width = 512
	tex.height = 256
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(.34,.42)
	tex.fill_to = Vector2(.34,1.05)
	var art := TextureRect.new()
	art.texture = tex
	art.size = size
	art.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(art)
	art.draw.connect(_draw_back.bind(art))
	_text(self,"RIXA DOS PILOTOS",19,UI.ACCENT2,Rect2(58,20,480,27))
	_text(self,"ESCOLHA SEU PILOTO",48,Color.WHITE,Rect2(55,42,920,63))
	_counter = _text(self,"",23,UI.TEXT,Rect2(1020,43,523,60),HORIZONTAL_ALIGNMENT_RIGHT)
	for id in 4:
		_card(id)
	_stage()
	add_child(_roster)
	_roster.mouse_filter = MOUSE_FILTER_IGNORE
	_roster.size = size
	_back = _button("VOLTAR",Rect2(62,794,191,63),cancelled.emit)
	_ok = _button("CONFIRMAR ESCOLHA",Rect2(1212,794,326,63),confirmed_local.emit)
	_ok.add_theme_color_override("font_disabled_color", UI.TEXT_DIM)
	_ok.add_theme_stylebox_override("normal", UI._box(Color("1d68d0"),Color("66bcff"),0,2,4,.12,5))
	_ok.add_theme_stylebox_override("hover", UI._box(Color("248aff"),Color("acf2ff"),0,2,4,.12,6))
	var hints := [["←  →   /   A  D", "Escolher"], ["Enter   /   A", "Confirmar"], ["Esc   /   B", "Desfazer ou voltar"]]
	for i in 3:
		var x: int = [286,560,849][i]
		_panel(self,Rect2(x,806,123,38),UI._box(Color("1a3355"),Color("335780"),0,1,4))
		_text(self,hints[i][0],18,Color.WHITE,Rect2(x,806,123,38),HORIZONTAL_ALIGNMENT_CENTER)
		_text(self,hints[i][1],18,UI.TEXT_DIM,Rect2(x+135,806,207,38))


func _draw_back(art: TextureRect) -> void:
	for i in 7:
		var x := 680.+i*70.
		art.draw_line(Vector2(x,0),Vector2(x-503,900),Color(.28,.57,.89,.048),35.)
	for i in 4:
		var x := 1340.+i*26.
		art.draw_line(Vector2(x,0),Vector2(x-67,120),Color(.45,.7,1.,.06),12.)
	art.draw_line(Vector2(56,770),Vector2(1544,770),Color("385375"),1.)


func _card(id: int) -> void:
	var card := _button("",Rect2(CARD_X+id*STEP,CARD_Y,CARD_W,CARD_H),picked.emit.bind(id))
	_cards.append(card)
	card.clip_contents = true
	var tone: Color = TONES[id]
	card.add_theme_stylebox_override("normal",UI._box(INK,Color(tone,.57),0,1,6,0,9,4))
	card.add_theme_stylebox_override("hover",UI._box(Color("11254a"),tone,0,3,6,0,12,4))
	card.add_theme_stylebox_override("pressed",UI._box(Color("1b3258"),Color.WHITE,0,3,6,0,12,4))
	var art := Control.new()
	art.size = Vector2(CARD_W-8,347)
	art.position = Vector2(4,5)
	art.mouse_filter = MOUSE_FILTER_IGNORE
	art.clip_contents = true
	card.add_child(art)
	art.draw.connect(_poster.bind(art,tone,id))
	_text(card,NAMES[id].to_upper(),37,Color.WHITE,Rect2(18,350,CARD_W-36,50))
	_text(card,Sim.SPECIAL_NAMES[id].to_upper(),19,tone,Rect2(20,400,CARD_W-40,28))
	_text(card,MOVES[id],17,UI.TEXT_DIM,Rect2(20,428,CARD_W-39,62))
	var strip := _panel(card,Rect2(0,0,CARD_W,CARD_H),UI._box(Color.TRANSPARENT,Color.WHITE,0,3,6))
	strip.hide()
	_strips.append(strip)


func _poster(art: Control, tone: Color, id: int) -> void:
	var mid := art.size.x*.5
	var foot := Vector2(mid,317)
	var center := Vector2(mid,172)
	art.draw_rect(Rect2(Vector2.ZERO,art.size),INK.lerp(tone,.125))
	for i in 24:
		art.draw_circle(center,309.-i*11.,Color(tone,.023))
	for i in 4:
		var x := 130.+96.*i
		art.draw_line(Vector2(x,-20),Vector2(x-214.,370.),Color(INK,.17),36.)
	art.draw_arc(center,131.,0.,TAU,100,Color(tone,.32),1.5,true)
	art.draw_arc(center,140.,-2.8,-.65,72,Color(tone,.6),4.,true)
	art.draw_arc(center,140.,.26,2.5,72,Color(tone,.54),4.,true)
	for row in 11:
		for col in 9-row:
			art.draw_circle(Vector2(338-col*11,284+row*9),1.5,Color(tone,.38))
	art.draw_set_transform(foot,0.,Vector2(1,.125))
	art.draw_circle(Vector2.ZERO,144,Color(INK,.84))
	art.draw_circle(Vector2.ZERO,142,Color(tone,.92),false,3.)
	art.draw_circle(Vector2.ZERO,130,Color(tone,.18))
	art.draw_circle(Vector2.ZERO,[73.,64.,92.,73.][id],Color(INK,.63))
	art.draw_set_transform(Vector2.ZERO)


# Uma única câmera ortográfica renderiza as quatro poses com o mesmo custo de composição.
func _stage() -> void:
	_preview = SubViewport.new()
	_preview.size = Vector2i(STEP*4,350)
	_preview.transparent_bg = true
	_preview.own_world_3d = true
	_preview.msaa_3d = Viewport.MSAA_2X
	_preview.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_preview)
	var cam := Camera3D.new()
	_preview.add_child(cam)
	cam.position = Vector3(0,.915,6)
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 2.18
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("e1e5ff")
	env.ambient_light_energy = .61
	cam.environment = env
	var sun := DirectionalLight3D.new()
	_preview.add_child(sun)
	sun.rotation_degrees = Vector3(-39,27,0)
	sun.light_energy = 1.07
	sun.light_color = Color("fff3e2")
	var rim := DirectionalLight3D.new()
	_preview.add_child(rim)
	rim.rotation_degrees = Vector3(-30,147,0)
	rim.light_color = Color("99ceff")
	rim.light_energy = 1.67
	for id in 4:
		var actor := Actor.new()
		_preview.add_child(actor)
		actor.position.x = (id-1.5)*STEP*cam.size / 350.
		actor.setup(id)
		_actors.append(actor)
	var picture := TextureRect.new()
	picture.texture = _preview.get_texture()
	picture.position = Vector2(CARD_X+(CARD_W-STEP)*.5,CARD_Y)
	picture.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(picture)


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed < 1./30. or not is_visible_in_tree():
		return
	for actor in _actors:
		actor.preview(_elapsed)
	_elapsed = 0.
	_preview.render_target_update_mode = SubViewport.UPDATE_ONCE


func _badge(parent: Node, idx: int, color: Color, rect: Rect2) -> void:
	_panel(parent,rect,UI._box(color,INK,0,1,3,.12))
	_text(parent,"P%d" % (idx+1),19,INK if color.get_luminance() > .29 else Color.WHITE,rect,HORIZONTAL_ALIGNMENT_CENTER)


func refresh(names: Array, colors: Array, ids: Array, confirmed: Array, local: Array, bot: Array) -> void:
	var signature := [names, colors, ids, confirmed, local, bot]
	if signature == _signature:
		return
	_signature = signature.duplicate(true)
	for old in _roster.get_children():
		old.queue_free()
	var players := ids.size()
	var first := -1 if local.is_empty() else int(local[0])
	var locked: bool = first >= 0 and confirmed[first]
	_back.text = "DESFAZER" if locked else "VOLTAR"
	_ok.text = "AGUARDANDO..." if locked or first < 0 else "CONFIRMAR ESCOLHA"
	_ok.disabled = locked or first < 0
	_counter.text = "%d / %d   PRONTOS" % [confirmed.count(true), players]
	for id in 4:
		_strips[id].visible = first >= 0 and ids[first] == id
		_cards[id].mouse_filter = MOUSE_FILTER_IGNORE if _ok.disabled else MOUSE_FILTER_STOP
	if players == 0:
		return
	var per_card := [0,0,0,0]
	var width := minf(400., (1498.-10.*players)/players)
	for i in players:
		var color: Color = colors[i]
		var pilot := clampi(int(ids[i]),0,3)
		var offset: int = per_card[pilot]
		per_card[pilot] += 1
		_badge(_roster,i,color,Rect2(CARD_X+pilot*STEP+14+floori(offset / 3.)*(CARD_W-70),CARD_Y+15+(offset%3)*35,43,30))
		var x := 800. - (players*(width+10.)-10.)*.5 + i*(width+10.)
		var rect := Rect2(x,658,width,90)
		var mine := i in local
		var border := color if mine else Color(color,.66)
		_panel(_roster,rect,UI._box(INK.lerp(color,.15 if mine else .035),border,4,2 if mine else 1,5))
		_badge(_roster,i,color,Rect2(x+15,670,43,28))
		var line := _text(_roster,str(names[i]),19,Color.WHITE,Rect2(x+69,669,width-82,31))
		line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var state := "PRONTO" if confirmed[i] else "ESCOLHENDO"
		_text(_roster,NAMES[pilot],17,UI.TEXT,Rect2(x+15,704,width-122,30))
		_text(_roster,"BOT" if bot[i] else state,14,Color("8ef0b5") if confirmed[i] else UI.ACCENT2,Rect2(x+width-115,704,102,30),HORIZONTAL_ALIGNMENT_RIGHT)
