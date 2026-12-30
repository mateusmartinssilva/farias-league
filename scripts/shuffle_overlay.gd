extends Control
## Tela "Embaralhando": os nomes pulam entre as colunas azul e laranja enquanto o host sorteia
## os times. Quando o resultado chega, mostra os times definidos e se fecha sozinha.
## (Sem class_name: o lobby carrega com preload.)

const RESULT_TIME := 2.4   # quanto tempo o resultado fica na tela (s)

var _title: Label
var _columns: Array[VBoxContainer] = []
var _time := 0.0
var _next_swap := 0.0
var _swaps := 0
var _done := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP   # segura os cliques nos botões do lobby
	get_viewport().gui_release_focus()

	var bg := ColorRect.new()
	bg.color = Color(0.01, 0.02, 0.05, 0.93)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var box := UI.center_column(self, 1000)
	box.add_theme_constant_override("separation", 44)
	_title = UI.title("EMBARALHANDO")
	_title.add_theme_font_size_override("font_size", 76)
	box.add_child(_title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 40)
	box.add_child(row)
	row.add_child(_team_column("TIME AZUL", Car.TEAM_COLORS[0]))
	row.add_child(_team_column("TIME LARANJA", Car.TEAM_COLORS[1]))

	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.2)
	Net.shuffle_finished.connect(_show_result)


func _team_column(title: String, color: Color) -> PanelContainer:
	var p := UI.panel(Vector2(480, 250))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(color.r * 0.25, color.g * 0.25, color.b * 0.3, 0.9)
	sb.border_color = color
	sb.border_width_top = 6
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(22)
	p.add_theme_stylebox_override("panel", sb)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 18)
	p.add_child(col)
	col.add_child(UI.label(title, 28, color.lightened(0.35)))
	var names := VBoxContainer.new()
	names.add_theme_constant_override("separation", 10)
	col.add_child(names)
	_columns.append(names)
	return p


func _process(delta: float) -> void:
	if _done:
		return
	_time += delta
	_title.text = "EMBARALHANDO" + ".".repeat(int(_time * 3.0) % 4)
	if _time >= _next_swap:
		# Começa rápido e vai freando até o resultado
		_next_swap = _time + lerpf(0.07, 0.3, clampf(_time / Net.SHUFFLE_TIME, 0.0, 1.0))
		_swaps += 1
		var ids := Net.players.keys()
		ids.shuffle()
		var teams := {}
		for i in ids.size():
			teams[ids[i]] = (i + _swaps) % 2
		_show_names(teams, 0.6)
		Sfx.play_ui(self, "ui_hover", -14.0, randf_range(0.9, 1.2))


func _show_names(teams: Dictionary, alpha: float) -> void:
	for c in _columns:
		for l in c.get_children():
			c.remove_child(l)
			l.queue_free()
	for id in teams:
		var l := UI.label(str(Net.players[id]["name"]), 36, Color(1, 0.9, 0.4) if id == Net.my_id() else Color.WHITE)
		l.modulate.a = alpha
		_columns[teams[id]].add_child(l)


func _show_result() -> void:
	if _done:
		return
	_done = true
	_title.text = "TIMES DEFINIDOS!"
	var teams := {}
	var ids := Net.players.keys()
	ids.sort()
	for id in ids:
		teams[id] = Net.players[id]["team"]
	_show_names(teams, 1.0)
	Sfx.play_ui(self, "ui_click", -6.0)
	var tw := create_tween()
	tw.tween_interval(RESULT_TIME)
	tw.tween_property(self, "modulate:a", 0.0, 0.3)
	tw.tween_callback(queue_free)
