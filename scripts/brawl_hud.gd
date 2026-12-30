extends Control
## Placar compartilhado para dois a seis pilotos, independente da resolução.
const View := preload("res://scripts/brawl_view.gd")
const Sim := preload("res://scripts/brawl_sim.gd")
var _slots := []
var _timer: Label
var _banner: Label
var _last_time := -1
var _last_count := -1

func _panel(at: Vector2, dims: Vector2, tone: Color) -> Panel:
	var p := Panel.new()
	add_child(p)
	p.position = at
	p.size = dims
	p.add_theme_stylebox_override("panel",UI._box(Color("081129ed"),tone,0,0,6,.04,5,4))
	return p

func _tag(parent: Control, s: String, rect: Rect2, size_px: int, color: Color, align := HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var t := UI.label(s,size_px,color)
	parent.add_child(t)
	t.position = rect.position
	t.size = rect.size
	t.horizontal_alignment = align
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	t.clip_text = true
	return t

func setup(names: Array, ids: Array) -> void:
	var slab := _panel(Vector2(697,18),Vector2(206,64),Color("ffb14c"))
	_timer = _tag(slab,"3:00",Rect2(0,4,206,55),38,Color.WHITE)
	_banner = _tag(self,"",Rect2(20,275,1560,167),114,Color("ffd867"))
	_banner.add_theme_color_override("font_outline_color",Color("121931"))
	_banner.add_theme_constant_override("outline_size",19)
	var count := ids.size()
	var width := minf(324.,1548./count)
	for i in count:
		var tone: Color = View.COLORS[i]
		var slot := _panel(Vector2(800.-count*width*.5+i*width+6,758),Vector2(width-12.,120),tone)
		var handle := "P%d  %s" % [i+1, str(names[i]).left(13)]
		_tag(slot,handle,Rect2(15,8,width-100.,28),19,tone,HORIZONTAL_ALIGNMENT_LEFT)
		_tag(slot,View.PILOTS[ids[i]].to_upper(),Rect2(15,37,width-125,37),20,Color.WHITE,HORIZONTAL_ALIGNMENT_LEFT)
		var dmg := _tag(slot,"0%",Rect2(width-132,33,105,44),34,Color.WHITE,HORIZONTAL_ALIGNMENT_RIGHT)
		var icon := _tag(slot,"",Rect2(12,76,width-36,27),17,UI.TEXT_DIM,HORIZONTAL_ALIGNMENT_LEFT)
		var lives := []
		for j in Sim.STOCKS:
			var pip := ColorRect.new()
			pip.size = Vector2(15,10)
			pip.position = Vector2(width-85+j*21,17)
			slot.add_child(pip)
			lives.append(pip)
		var bar := ColorRect.new()
		slot.add_child(bar)
		bar.position = Vector2(14,107)
		bar.color = tone
		bar.size = Vector2(width-40,4)
		_slots.append({"slot":slot,"lives":lives,"dmg":dmg,"icon":icon,"bar":bar,"color":tone})

func sync(sim: RefCounted, countdown: float) -> void:
	var secs := ceili(sim.remaining)
	if secs != _last_time:
		_last_time = secs
		_timer.text = "DESEMPATE" if sim.overtime else "%d:%02d" % [secs/60,secs%60]
		_timer.add_theme_font_size_override("font_size",24 if sim.overtime else 38)
		_timer.modulate = Color("ff8359") if secs <= 15 else Color.WHITE
	var count := ceili(countdown)
	if count != _last_count:
		_last_count = count
		_banner.text = str(count) if count > 0 else "LUTE!"
		if count >= 0: Sfx.play_ui(self,"pad_big" if count==0 else "pad_small",-10.,1.14)
	_banner.visible = countdown > -.65
	for i in _slots.size():
		var f: Dictionary = sim.fighters[i]
		var s: Dictionary = _slots[i]
		s.dmg.text = "%d%%" % int(f.damage)
		s.dmg.modulate = Color.WHITE.lerp(Color("ff5034"),clampf(f.damage/115.,0.,1.))
		s.slot.modulate = Color.WHITE if f.lives>0 else Color(.67,.67,.67,.74)
		s.bar.size.x = (s.slot.size.x-28.)*f.guard
		for j in Sim.STOCKS:
			s.lives[j].color = s.color if f.lives > j else Color("394460")
		var status: String = Sim.SPECIAL_NAMES[f.id]
		if f.cooldown > 0: status += "  %.1f s"%f.cooldown
		if f.boost > 0.: status = "Boost  %.1f s"%f.boost
		if f.item >= 0: status = "%s  ×%d"%[Sim.ITEM_NAMES[f.item],f.uses]
		if f.respawn > 0: status = "Volta em %.1f s"%f.respawn
		if f.lives <= 0: status = "Eliminado"
		s.icon.text = status
		s.icon.modulate = Color("ffdb64") if f.item>=0 or f.boost>0. else Color.WHITE
