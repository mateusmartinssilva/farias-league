extends VBoxContainer
## O menu e o lobby usam o mesmo formulário e a mesma prévia.
signal changed
signal done

var stage: MenuStage
var name_edit: LineEdit
var skin_label: Label
var skins := PackedStringArray()
var preview_team := 0
var _skin_index := 0
var _balls: Array[Button] = []
var _boosts: Array[Button] = []


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	add_child(UI.header("Seu nome"))
	name_edit = LineEdit.new()
	name_edit.text = Net.local_name
	name_edit.max_length = 16
	name_edit.custom_minimum_size = Vector2(0, 50)
	name_edit.add_theme_font_size_override("font_size", 24)
	name_edit.text_changed.connect(func(t):
		Net.local_name = t.strip_edges() if not t.strip_edges().is_empty() else "Jogador"
		changed.emit())
	add_child(name_edit)
	add_child(UI.spacer(6))
	add_child(UI.header("Carro"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var prev := UI.button("◀", func(): _step_skin(-1), 56, 22)
	prev.custom_minimum_size = Vector2(70, 56)
	row.add_child(prev)
	skin_label = UI.label("", 25, Color.WHITE)
	skin_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	skin_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(skin_label)
	var nxt := UI.button("▶", func(): _step_skin(1), 56, 22)
	nxt.custom_minimum_size = Vector2(70, 56)
	row.add_child(nxt)
	add_child(row)
	var colors := HBoxContainer.new()
	colors.add_theme_constant_override("separation", 10)
	for team in [0, 1]:
		var cb := UI.button("Ver em azul" if team == 0 else "Ver em laranja", func():
			preview_team = team
			_update_preview(), 46, 18)
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cb.add_theme_color_override("font_color", Car.TEAM_COLORS[team].lightened(0.45))
		colors.add_child(cb)
	add_child(colors)
	add_child(UI.spacer(6))
	add_child(UI.header("Bola  ·  só para você"))
	var balls := HBoxContainer.new()
	balls.add_theme_constant_override("separation", 10)
	var choices := ButtonGroup.new()
	for i in BallLooks.IDS.size():
		var button := UI.button(BallLooks.LABELS[i], func(): choose_ball(i), 46, 19)
		button.toggle_mode = true
		button.button_group = choices
		button.button_pressed = Net.local_ball == BallLooks.IDS[i]
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.tooltip_text = "Só muda a aparência da bola na sua tela."
		balls.add_child(button)
		_balls.append(button)
	add_child(balls)
	add_child(UI.spacer(6))
	add_child(UI.header("Propulsor"))
	var boosts := HBoxContainer.new()
	boosts.add_theme_constant_override("separation", 10)
	var group := ButtonGroup.new()
	for style in [Car.Boost.FIRE, Car.Boost.SMOKE]:
		var bb := UI.button("Fogo" if style == Car.Boost.FIRE else "Fumaça", func():
			Net.local_boost = style
			changed.emit(), 46, 18)
		bb.toggle_mode = true
		bb.button_group = group
		bb.button_pressed = Net.local_boost == style
		bb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		boosts.add_child(bb)
		_boosts.append(bb)
	add_child(boosts)
	add_child(UI.spacer(6))
	var r2 := HBoxContainer.new()
	r2.add_theme_constant_override("separation", 10)
	var f := UI.button("Abrir pasta de skins", func(): OS.shell_open(SkinLoader.skins_dir()), 46, 18)
	f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r2.add_child(f)
	var rl := UI.button("Recarregar", reload_skins, 46, 18)
	rl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r2.add_child(rl)
	add_child(r2)
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(fill)
	add_child(UI.button("PRONTO", func(): done.emit(), 54, 22))


func refresh(team: int) -> void:
	preview_team = team
	name_edit.text = Net.local_name
	_boosts[Net.local_boost].button_pressed = true
	_balls[BallLooks.IDS.find(Net.local_ball)].button_pressed = true
	reload_skins()


func reload_skins() -> void:
	skins = SkinLoader.list_skins()
	if skins.is_empty():
		skins.append(SkinLoader.DEFAULT_SKIN)
	_skin_index = maxi(skins.find(Net.local_skin), 0)
	choose_skin(_skin_index)


func _step_skin(d: int) -> void:
	choose_skin(wrapi(_skin_index + d, 0, skins.size()))


func choose_ball(i: int) -> void:
	Net.local_ball = BallLooks.IDS[i]
	_balls[i].button_pressed = true
	stage.set_ball(Net.local_ball)


func choose_skin(i: int) -> void:
	_skin_index = i
	Net.local_skin = skins[i]
	skin_label.text = SkinLoader.display_name(skins[i])
	_update_preview()


func _update_preview() -> void:
	stage.set_cars([{"skin": Net.local_skin, "team": preview_team}])
	changed.emit()
