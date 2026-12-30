class_name Scoreboard
extends Control
## Placar com as estatísticas de cada jogador, como no RL.
## Durante a partida aparece segurando TAB; no fim do jogo vira a tela de encerramento
## (vencedor, MVP e botões para jogar de novo ou sair).

const COLS := [["PONTOS", -1], ["GOLS", MatchSim.Stat.GOALS], ["ASSIST.", MatchSim.Stat.ASSISTS],
	["DEFESAS", MatchSim.Stat.SAVES], ["CHUTES", MatchSim.Stat.SHOTS], ["DEMOLIÇÕES", MatchSim.Stat.DEMOS]]

## Modo "Quem toma gol sai": não existe parceiro, então não tem assistência
const STAYS_COLS := [["GOLS", MatchSim.Stat.GOALS], ["PONTOS", -1],
	["DEFESAS", MatchSim.Stat.SAVES], ["CHUTES", MatchSim.Stat.SHOTS], ["DEMOLIÇÕES", MatchSim.Stat.DEMOS]]

const DEATHS := -2
const BATTLE_COLS := [["ELIMINAÇÕES", MatchSim.Stat.DEMOS], ["MORTES", DEATHS]]

var sim: MatchSim
var local_index := 0
var final_mode := false
var on_again: Callable          # jogar de novo (vazio = não mostra o botão)
var on_menu: Callable

var _title: Label
var _sub: Label
var _tables: VBoxContainer
var _buttons: HBoxContainer
var _shown_points := PackedInt32Array()
var _shown_stats := []
var _shown_deaths := PackedInt32Array()
var _shown_score := PackedInt32Array()
var _shown_teams := PackedInt32Array()
var _shown_bench := -1


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UI.theme()
	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.color = Color(0, 0, 0, 0.35)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(800 if sim.battle_only else 980, 0)
	col.add_theme_constant_override("separation", 10)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(col)
	_title = UI.label("", 58)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_title)
	_sub = UI.label("", 22, UI.TEXT_DIM)
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_sub)
	_tables = VBoxContainer.new()
	_tables.add_theme_constant_override("separation", 14)
	col.add_child(_tables)
	_buttons = HBoxContainer.new()
	_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	_buttons.add_theme_constant_override("separation", 16)
	col.add_child(_buttons)


func show_final(winner: int) -> void:
	final_mode = true
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	(get_node("Dim") as ColorRect).color = Color(0, 0, 0, 0.6)
	var team_name := "AZUL" if winner == 0 else "LARANJA"
	_title.text = "VITÓRIA DO TIME %s" % team_name
	_title.add_theme_color_override("font_color", Car.TEAM_COLORS[winner].lightened(0.35))
	if sim.winner_stays:
		_title.text = "%s VENCEU!" % sim.car_name[sim.active_car(winner)].to_upper()
		_sub.text = "Fez %d gols primeiro" % MatchSim.STAYS_GOALS
	elif not sim.battle_only:
		var mvp := _mvp(winner)
		_sub.text = "%d  x  %d" % [sim.score[0], sim.score[1]] + ("     MVP: %s" % sim.car_name[mvp] if mvp >= 0 else "")
	for c in _buttons.get_children():
		c.queue_free()
	if on_again.is_valid():
		var b := UI.button("Jogar de novo", on_again, 56, 22)
		b.custom_minimum_size.x = 260
		_buttons.add_child(b)
	var m := UI.button("Sair para o menu", on_menu, 56, 22)
	m.custom_minimum_size.x = 260
	_buttons.add_child(m)
	_shown_score.clear()   # inclua o destaque do vencedor mesmo sem mudança nos números
	refresh()


func hide_board() -> void:
	final_mode = false
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_live() -> void:
	if final_mode:
		return
	visible = true
	(get_node("Dim") as ColorRect).color = Color(0, 0, 0, 0.35)
	_title.text = "TWISTED METAL" if sim.battle_only else "PLACAR"
	_title.remove_theme_color_override("font_color")
	if sim.battle_only:
		_sub.text = _battle_score()
	elif sim.winner_stays:
		_sub.text = "O primeiro a fazer %d gols ganha" % MatchSim.STAYS_GOALS
	else:
		_sub.text = "%d  x  %d" % [sim.score[0], sim.score[1]]
	for c in _buttons.get_children():
		c.queue_free()
	refresh()


func _process(_delta: float) -> void:
	if visible:
		refresh()


## Melhor jogador: mais pontos no time que venceu.
func _mvp(winner: int) -> int:
	var best := -1
	for i in sim.cars.size():
		if sim.car_team[i] == winner and (best < 0 or sim.points[i] > sim.points[best]):
			best = i
	return best


func refresh() -> void:
	# Compare os números diretamente enquanto TAB estiver pressionado.
	if _shown_points == sim.points and _shown_stats == sim.stats and _shown_score == sim.score \
			and (not sim.battle_only or _shown_deaths == sim.deaths) \
			and _shown_teams == sim.car_team and _shown_bench == sim.bench:
		return
	if sim.battle_only:
		_shown_deaths = sim.deaths.duplicate()
		_sub.text = _battle_score()
	_shown_points = sim.points.duplicate()
	_shown_score = sim.score.duplicate()
	_shown_teams = sim.car_team.duplicate()
	_shown_bench = sim.bench
	_shown_stats.clear()
	for row: PackedInt32Array in sim.stats:
		_shown_stats.append(row.duplicate())
	for c in _tables.get_children():
		c.queue_free()
	if sim.winner_stays:
		_tables.add_child(_stays_table())
		return
	var mvp := _mvp(sim.winner) if not sim.battle_only and final_mode and sim.winner >= 0 else -1
	for team in 2:
		_tables.add_child(_team_table(team, mvp))


func _team_table(team: int, mvp: int) -> Control:
	var color: Color = Car.TEAM_COLORS[team]
	var rows := []
	for i in sim.cars.size():
		if sim.car_team[i] == team:
			rows.append(i)
	var title := "TIME %s   %d" % ["AZUL" if team == 0 else "LARANJA", sim.score[team]]
	if sim.battle_only:
		rows.sort_custom(_battle_order)
		return _table(title, color, BATTLE_COLS, rows, -1)
	rows.sort_custom(func(a, b): return sim.points[a] > sim.points[b])
	return _table(title, color, COLS, rows, mvp)


func _battle_score() -> String:
	if final_mode and sim.winner >= 0 and sim.score[sim.winner] <= sim.score[1 - sim.winner]:
		return "O time adversário saiu da partida"
	return "AZUL    %d   ×   %d    LARANJA" % [sim.score[0], sim.score[1]]


func _battle_order(a: int, b: int) -> bool:
	var diff: int = sim.stats[a][MatchSim.Stat.DEMOS] - sim.stats[b][MatchSim.Stat.DEMOS]
	if diff != 0:
		return diff > 0
	return sim.deaths[a] < sim.deaths[b] if sim.deaths[a] != sim.deaths[b] else a < b


## Modo "Quem toma gol sai": os três juntos, do que tem mais gols para o que tem menos.
func _stays_table() -> Control:
	var rows := range(sim.cars.size())
	rows.sort_custom(func(a, b): return [sim.stats[a][MatchSim.Stat.GOALS], sim.points[a]] > [sim.stats[b][MatchSim.Stat.GOALS], sim.points[b]])
	var champion := sim.active_car(sim.winner) if final_mode and sim.winner >= 0 else -1
	return _table("JOGADORES", UI.ACCENT, STAYS_COLS, rows, champion)


func _table(title: String, color: Color, cols: Array, rows: Array, star: int) -> Control:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(color.r * 0.18, color.g * 0.18, color.b * 0.22, 0.9)
	sb.border_color = color
	sb.border_width_left = 6
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 10
	sb.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", sb)
	var grid := GridContainer.new()
	grid.columns = cols.size() + 1
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 6)
	panel.add_child(grid)
	var head := UI.label(title, 22, color.lightened(0.4))
	head.custom_minimum_size.x = 300
	if sim.battle_only:
		head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	grid.add_child(head)
	for c in cols:
		var l := UI.label(c[0], 18 if sim.battle_only else 15, UI.TEXT_DIM)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.custom_minimum_size.x = 172 if sim.battle_only else 92
		grid.add_child(l)
	for i in rows:
		var name_text: String = sim.car_name[i]
		if i == star:
			name_text = "★ " + name_text + ("" if sim.winner_stays else "  (MVP)")
		elif i == sim.bench and not final_mode:
			name_text += "  (de fora)"
		var nl := UI.label(name_text, 22, Color(1, 0.9, 0.45) if i == star else (Color.WHITE if i == local_index else UI.TEXT))
		if sim.battle_only:
			nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		grid.add_child(nl)
		for k in cols.size():
			var stat: int = cols[k][1]
			var v: int
			match stat:
				DEATHS: v = sim.deaths[i]
				-1: v = sim.points[i]
				_: v = sim.stats[i][stat]
			var l := UI.label(str(v), 24 if k == 0 else 22, Color.WHITE if k == 0 else UI.TEXT)
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			grid.add_child(l)
	return panel
