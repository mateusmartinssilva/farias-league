extends Control
## Seleção comum às partidas locais, contra bots e na rede. Só o último
## passo entrega as opções à Net. Voltar nunca abre uma sala nem troca a arena salva.
signal dismissed
signal confirmed(kind: String, rule: int, arena: String, config: Dictionary)
signal preview(arena: String, ball: bool)

const MODES := {
	Net.Rules.TEAMS: ["Futebol", "Cinco minutos para marcar mais gols."],
	Net.Rules.MIXED: ["Misto", "Futebol com metralhadora e bazuca."],
	Net.Rules.TWISTED_METAL: ["Twisted Metal", "Sem bola. Vence o time com mais eliminações."],
	Net.Rules.KART: ["Corrida de Kart", "Disputa individual com itens e voltas à sua escolha."],
	Net.Rules.BRAWL: ["Rixa dos Pilotos", "A pé nas plataformas. Lance os rivais para fora!"],
	Net.Rules.WINNER_STAYS: ["Quem toma gol sai", "Três jogadores. Quem sofre o gol dá lugar ao próximo."],
}
const PLACES := {
	Maps.MARSH: "Sol, salgueiros e poças de barro escorregadio",
	Maps.TEMPLE: "Ruínas suspensas   /   Passagens em vários níveis",
	Maps.RING: "Estaleiro suspenso   /   4 plataformas",
	Maps.FARIAS: "Gramado ao ar livre",
	Maps.CHAMPIONS: "Estádio de campeonato",
	Maps.DISTRICT: "Zona industrial com traves",
	Maps.PORT: "Arena aberta com obstáculos, sem traves",
	Maps.KART: "541 m por volta   /   11 curvas",
	Maps.WALUIGI: "662 m por volta   /   Terra e dois viadutos",
}
const IMAGES := {
	Maps.MARSH: preload("res://assets/menu/brejo.jpg"),
	Maps.TEMPLE: preload("res://assets/menu/templo.jpg"),
	Maps.RING: preload("res://assets/menu/altamar.jpg"),
	Maps.FARIAS: preload("res://assets/menu/farias.jpg"),
	Maps.CHAMPIONS: preload("res://assets/menu/champions.jpg"),
	Maps.DISTRICT: preload("res://assets/menu/district13.jpg"),
	Maps.PORT: preload("res://assets/menu/porto.jpg"),
	Maps.KART: preload("res://assets/kart/preview.jpg"),
	Maps.WALUIGI: preload("res://assets/kart/waluigi.jpg"),
}
const HIGHLIGHTS := {
	Net.Rules.BRAWL: Maps.TEMPLE,
	Net.Rules.TEAMS: Maps.FARIAS,
	Net.Rules.MIXED: Maps.DISTRICT,
	Net.Rules.TWISTED_METAL: Maps.PORT,
	Net.Rules.KART: Maps.KART,
	Net.Rules.WINNER_STAYS: Maps.CHAMPIONS,
}
# As instruções são compartilhadas entre a seleção do modo, o mapa e os bots.
const GUIDES := {
	Net.Rules.BRAWL: [
		"RIXA DOS PILOTOS     /     3 VIDAS",
		["Objetivo", "Escolha o motorista e lute a pé. Cada golpe aumenta a porcentagem de dano do rival. Quanto maior o dano, mais longe ele voa. Lance-o para fora da arena."],
		["Defesa", "Segure Shift ou LB para bloquear. Mova-se enquanto bloqueia para esquivar. Se cair, use o segundo pulo e o especial para cima para voltar à plataforma."],
		["Itens", "Pegue espadas, martelos, bombas e latas de boost com E ou RB. Aperte de novo para arremessar. Sem item, o mesmo botão agarra um piloto próximo."],
		"Pular   Espaço / A       Atacar   J / X       Especial   K / Y       Item   E / RB",
	],
	Net.Rules.TEAMS: [
		"FUTEBOL     /     5 MINUTOS",
		["Objetivo", "Marque mais gols que o outro time. Se a bola estiver no ar quando o relógio zerar, a jogada continua até ela cair ou entrar no gol."],
		["Desempate", "Se o placar terminar empatado, começa a prorrogação. O primeiro gol decide a partida."],
		["Em campo", "Alterne entre atacar e defender. Pegue boost no caminho de volta e guarde um pouco para alcançar as bolas altas."],
		"Pulo   Botão direito / A       Boost   Botão esquerdo / B       Focar bola   Espaço / Y",
	],
	Net.Rules.MIXED: [
		"MISTO     /     FUTEBOL COM ARMAS",
		["Objetivo", "Faça mais gols em 5 minutos. Eliminar um adversário abre espaço para o chute, mas só os gols mudam o placar. No empate, o próximo gol vence."],
		["Na mira", "Aponte a frente do carro para o rival. As setas amarelas indicam a mira. Os tiros não atingem aliados nem desviam a bola."],
		["Armas", "Segure a metralhadora para tirar 8 de vida por acerto. A bazuca causa até 60 de dano em área e leva 5 s para recarregar."],
		"Metralhadora   F / L3       Bazuca   G / Direcional ↑       Focar bola   Espaço / Y",
	],
	Net.Rules.TWISTED_METAL: [
		"TWISTED METAL     /     COMBATE EM EQUIPES",
		["Objetivo", "Cada rival destruído vale um ponto. Vence a equipe com mais eliminações em 5 minutos. No empate, ganha a primeira a abrir vantagem."],
		["Combate", "Cada carro tem 100 de vida. Use a metralhadora, acerte a bazuca ou bata em velocidade supersônica. A bazuca recarrega em 5 s."],
		["Radar", "Os losangos são rivais e os círculos são aliados. Siga as indicações na borda para encontrar quem está longe."],
		"Metralhadora   F / L3       Bazuca   G / Direcional ↑       Placar   Tab / Select",
	],
	Net.Rules.WINNER_STAYS: [
		"QUEM TOMA GOL SAI     /     3 JOGADORES",
		["Objetivo", "Seja o primeiro a marcar 5 gols. Não há limite de tempo. Cada piloto conserva os próprios gols, inclusive enquanto espera para entrar."],
		["Rodízio", "O sorteio define quem começa no 1 contra 1. Quem marca fica em campo. Quem toma o gol cede a vaga ao terceiro piloto, inclusive em gol contra."],
		["Na espera", "Assista pela câmera dos dois carros e alterne a visão para estudar a próxima jogada. Ao entrar, você assume a cor de quem saiu."],
		"Trocar câmera na espera   Botão direito / A       Placar   Tab / Select",
	],
	Net.Rules.KART: [
		"CORRIDA DE KART     /     DISPUTA INDIVIDUAL",
		["Objetivo", "Escolha de 1 a 10 voltas e cruze a linha de chegada em primeiro. A areia e a grama freiam o carro. Solte o boost por 1,5 s na pista para recarregar."],
		["Caixas", "Cada piloto tem 4 caixas por volta. Com o espaço livre, pegue um item e ganhe 8 de boost. Ative em até 15 s. O efeito dura até 10 s."],
		["Itens", "Use o cogumelo para esmagar rivais e a banana para fazê-los rodar. Segure o botão para atirar com a metralhadora. A bazuca dá até 2 disparos."],
		"Pular   Espaço / RB     Câmera   V / Y     Item   Clique direito, F / A     Descartar   R / ↓",
	],
}
const TRAINING := [
	"TREINO     /     CAMPO LIVRE",
	["Objetivo", "Escolha uma arena e pratique chutes, defesas e saltos com a bola. Você controla o carro azul e pode repetir a saída quantas vezes quiser."],
	["Exercício", "Acelere em direção à bola e pule perto dela. Segure a direção e pule de novo para virar o carro e dar força ao chute."],
	["Recomeçar", "Use o carro laranja parado para testar colisões. Reinicie a saída quando quiser repetir a jogada com a bola no centro."],
	"Reiniciar   R / Select       Pulo   Botão direito / A       Focar bola   Espaço / Y",
]
const KINDS := {"local":"Multiplayer local", "host":"Hospedar partida", "bots":"Jogar contra bots", "training":"Treino"}
var kind := "local"
var rule := Net.Rules.TEAMS
var arena := ""
var step := 0
var config := {"per_team":2, "level":1, "team":0, "opponents":5, "laps":Net.DEFAULT_KART_LAPS}
var _backdrop := TextureRect.new()
var _column: VBoxContainer
var _info: PanelContainer
var _picture: TextureRect
var _line: Label
var _terms: Array[Label] = []
var _details: Array[Label] = []
var _keys: Label
var _buttons: Array[Button] = []


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_backdrop.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_backdrop.modulate = Color(.48,.51,.61)
	add_child(_backdrop)
	var shade := ColorRect.new()
	shade.color = Color(.01, .025, .065, .41)
	shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(shade)
	_column = VBoxContainer.new()
	_column.position = Vector2(72, 197)
	_column.custom_minimum_size.x = 550
	_column.add_theme_constant_override("separation", 12)
	add_child(_column)
	_info = PanelContainer.new()
	_info.add_theme_stylebox_override("panel", UI._box(Color("071327f5"), UI.ACCENT, 0, 0, 5, 0, 10, 3))
	_info.set_anchors_preset(PRESET_CENTER_RIGHT)
	_info.offset_left = -856
	_info.offset_right = -76
	_info.offset_top = -325
	_info.offset_bottom = 325
	_info.grow_vertical = GROW_DIRECTION_BOTH
	add_child(_info)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 11)
	_info.add_child(content)
	_picture = TextureRect.new()
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_picture.custom_minimum_size.y = 311
	content.add_child(_picture)
	_line = UI.label("", 24, UI.ACCENT2)
	content.add_child(_line)
	for k in 3:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 16)
		row.size_flags_vertical = SIZE_EXPAND_FILL
		content.add_child(row)
		var tag := UI.label("", 17, UI.ACCENT.lightened(.35))
		tag.custom_minimum_size = Vector2(114, 51)
		tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(tag)
		_terms.append(tag)
		var body := UI.label("", 20)
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.size_flags_horizontal = SIZE_EXPAND_FILL
		body.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.add_child(body)
		_details.append(body)
	var controls := PanelContainer.new()
	controls.add_theme_stylebox_override("panel", UI._box(Color("122945")))
	content.add_child(controls)
	_keys = UI.label("", 17, Color("dbedff"))
	_keys.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	controls.add_child(_keys)
	_show_step(1 if kind == "training" else 0)


func _show_step(index: int) -> void:
	step = index
	_buttons.clear()
	for child in _column.get_children():
		child.hide()
		child.queue_free()
	var title := ["Escolha o modo", "Escolha o mapa", "Configure a partida"]
	if rule == Net.Rules.KART:
		title[1] = "Pista e voltas"
	var name_mode: String = MODES[rule][0] if step > 0 and kind != "training" else ""
	var header: String = KINDS[kind]
	if name_mode != "":
		header += "   /   " + name_mode
	if step == 2:
		header += "   /   " + Maps.NAMES[arena]
	_column.add_child(UI.header(header.to_upper(), UI.ACCENT2))
	var heading := UI.label(title[step].to_upper(), 32)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_column.add_child(heading)
	var focus := 0
	match step:
		0:
			for id in MODES:
				if id == Net.Rules.WINNER_STAYS and kind != "host":
					continue
				if id == rule:
					focus = _buttons.size()
				_card(MODES[id], _pick_mode.bind(id), _preview.bind(id, ""))
		1:
			if rule == Net.Rules.KART:
				var options: Array[String] = []
				for laps in range(1, Net.MAX_KART_LAPS + 1):
					options.append(str(laps))
				_choice("Número de voltas", "laps", options, 1)
				_column.add_child(UI.header("Selecione a pista para continuar"))
			var choices := Maps.for_rules(rule)
			for i in choices.size():
				var id: String = choices[i]
				if id == arena:
					focus = _buttons.size()
				_card([Maps.NAMES[id], PLACES[id]], _pick_map.bind(id), _preview.bind(rule, id), "%02d" % (i + 1))
		2:
			_preview(rule, arena)
			if rule in [Net.Rules.KART, Net.Rules.BRAWL]:
				_choice("Adversários", "opponents", ["1","2","3","4","5"], 1)
			else:
				_choice("Formato", "per_team", ["1 × 1","2 × 2","3 × 3"], 1)
				_choice("Seu time", "team", ["Azul","Laranja"])
			_choice("Dificuldade", "level", ["Fácil","Médio","Difícil"])
			var start_text := "ESCOLHER PILOTO" if rule == Net.Rules.BRAWL else "JOGAR"
			var play := UI.button("LARGAR" if rule == Net.Rules.KART else start_text, _confirm, 60, 23)
			focus = _buttons.size()
			_add(play)
	_add(UI.button("VOLTAR", _back, 45, 17))
	for i in _buttons.size():
		var button := _buttons[i]
		button.focus_next = button.get_path_to(_buttons[(i+1)%_buttons.size()])
		button.focus_previous = button.get_path_to(_buttons[i-1])
	_buttons[focus].grab_focus()


func _add(b: Button) -> void:
	_buttons.append(b)
	_column.add_child(b)


func _card(lines: Array, action: Callable, show_info: Callable, number := "") -> void:
	var b := UI.nav_button(lines[0], action, lines[1], number if number != "" else "%02d" % (_buttons.size()+1))
	b.custom_minimum_size.y = 70
	b.mouse_entered.connect(b.grab_focus)
	b.focus_entered.connect(show_info)
	_add(b)


func _choice(title: String, key: String, options: Array, first := 0) -> void:
	_column.add_child(UI.header(title))
	var row := HBoxContainer.new()
	_column.add_child(row)
	var group := ButtonGroup.new()
	for i in options.size():
		var value := first + i
		var b := UI.button(options[i], _set_option.bind(key, value), 48, 18)
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.toggle_mode = true
		b.button_group = group
		b.set_pressed_no_signal(config[key] == value)
		_buttons.append(b)
		row.add_child(b)


func _set_option(key: String, value: int) -> void:
	config[key] = value
	if key == "laps":
		_preview(rule, arena)


func _preview(id: int, place: String) -> void:
	var guide: Array = TRAINING if kind == "training" else GUIDES[id]
	_picture.texture = IMAGES[HIGHLIGHTS[id] if place == "" else place]
	_backdrop.visible = id == Net.Rules.BRAWL
	if _backdrop.visible: _backdrop.texture = _picture.texture
	_line.text = guide[0]
	for k in 3:
		_terms[k].text = guide[k+1][0].to_upper()
		_details[k].text = guide[k+1][1]
	_keys.text = guide[4]
	if place == Maps.MARSH:
		_line.text = "BREJO DO SOL     /     CAMPO DE FUTEBOL"
		_terms[2].text = "BARRO"
		_details[2].text = "As poças marrons reduzem a aderência. Alivie a direção nas curvas ou salte por cima do barro. O caminho central fica seco."
	if id == Net.Rules.BRAWL:
		if place != "": _line.text = Maps.NAMES[place].to_upper() + "     /     3 VIDAS"
		preview.emit("", false)
	elif id == Net.Rules.KART:
		if step > 0:
			arena = place
			var laps := Net.laps_text(config.laps)
			_line.text = Maps.NAMES[place].to_upper() + "     /     " + laps.to_upper()
			_details[0].text = "Complete %s antes dos rivais. Após a primeira chegada, os outros têm 30 s para terminar. Na pista, solte o boost por 1,5 s e recupere 4 pontos por segundo." % laps
		preview.emit("", false)
	else:
		preview.emit(place, id != Net.Rules.TWISTED_METAL)


func _pick_mode(id: int) -> void:
	rule = id as Net.Rules
	arena = Maps.KART if id == Net.Rules.KART else Net.selected_map(id == Net.Rules.TWISTED_METAL)
	if arena not in Maps.for_rules(id):
		arena = Maps.for_rules(id)[0]
	_show_step(1)


func _pick_map(id: String) -> void:
	if id not in Maps.for_rules(rule):
		return
	arena = id
	if kind == "bots":
		_show_step(2)
	else:
		_confirm()


func _confirm() -> void:
	confirmed.emit(kind, rule, arena, config.duplicate())


func _back() -> void:
	if step == 0 or kind == "training":
		dismissed.emit()
	else:
		_show_step(step - 1)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		_back()
