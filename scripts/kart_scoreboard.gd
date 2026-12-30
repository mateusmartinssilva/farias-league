extends Scoreboard
const Race := preload("res://scripts/kart_race.gd")
const Hud := preload("res://scripts/kart_hud.gd")
var _refresh_tick := -100


func refresh() -> void:
	var r := sim as Race
	if not final_mode and abs(r.tick - _refresh_tick) < 12 and _tables.get_child_count() > 0:
		return
	_refresh_tick = r.tick
	if final_mode:
		_title.text = "%s VENCEU!" % r.car_name[r.winner].to_upper()
		_title.add_theme_color_override("font_color", Race.COLORS[r.winner])
	else:
		_title.text = "CLASSIFICAÇÃO"
	_sub.text = Maps.NAMES[Net.map].to_upper() + "    ·    " + Net.laps_text(r.lap_limit).to_upper() + "    ·    " + Hud.stamp(r.clock)
	for row in _tables.get_children():
		_tables.remove_child(row)
		row.queue_free()
	for i in r.order:
		var slot := r.slots[i]
		var line := PanelContainer.new()
		line.add_theme_stylebox_override("panel", UI._box(Color("102643f0") if i == local_index else Color("061225ef")))
		_tables.add_child(line)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 24)
		line.add_child(h)
		var pos := UI.label("%dº" % slot.rank, 29, Race.COLORS[i])
		pos.custom_minimum_size = Vector2(90, 55)
		h.add_child(pos)
		var name_label := UI.label(r.car_name[i], 25)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(name_label)
		var timing := "Volta %d/%d    ·    %d m" % [mini(slot.laps+1,r.lap_limit), r.lap_limit, maxi(0, int(slot.s))]
		if slot.finish >= 0:
			timing = Hud.stamp(slot.finish)
		elif slot.gone:
			timing = "Saiu"
		elif final_mode:
			timing = "Não concluiu"
		var right := UI.label(timing, 22, UI.TEXT_DIM)
		right.custom_minimum_size.x = 248
		h.add_child(right)


func _process(_delta: float) -> void:
	if visible and not final_mode:
		refresh()


func show_final(winner: int) -> void:
	final_mode = true
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	(get_node("Dim") as ColorRect).color = Color(0,0,0,.65)
	for child in _buttons.get_children():
		_buttons.remove_child(child)
		child.queue_free()
	if on_again.is_valid() and not Net.is_host():
		_buttons.add_child(UI.button("Correr de novo", on_again, 56, 23))
	if Net.is_host():
		_buttons.add_child(UI.button("Voltar ao lobby", Net.back_to_lobby, 56, 23))
	_buttons.add_child(UI.button("Sair para o menu", on_menu, 56, 23))
	for child in _buttons.get_children():
		child.custom_minimum_size.x = 260
	refresh()
	_buttons.get_child(0).grab_focus()


func show_live() -> void:
	_refresh_tick = -100
	super.show_live()
