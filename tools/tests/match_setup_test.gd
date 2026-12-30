extends SceneTree
## Exercita modo → mapa → sala, sem abrir janelas ou precisar de controles físicos.
## godot --headless --path . --script res://tools/tests/match_setup_test.gd
var checks := 0
var failures := 0


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		print("FALHA: ", label)
		failures += 1


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var catalog = load("res://scripts/maps.gd")
	var net = root.get_node("Net")
	var menu = load("res://scenes/menu.tscn").instantiate()
	root.add_child(menu)
	for kind in ["local", "host", "bots", "training"]:
		menu._open_match(kind)
		var setup = menu._match_setup
		check(setup.step == (1 if kind == "training" else 0), kind + " etapa inicial")
		check(not menu._local_setup and not net.is_host(), kind + " sem sala antecipada")
		var mode_count := 6 if kind == "host" else 5
		if kind == "training":
			check(setup._buttons.size() == 5, "treino nas arenas")
			check(setup._line.text.contains("TREINO") and setup._picture.texture != null, "guia do treino")
		else:
			var previews := {}
			for i in mode_count:
				setup._buttons[i].grab_focus()
				previews[setup._picture.texture.resource_path] = true
				check(setup._info.visible and setup._details[0].text.length() > 60 and setup._details[2].text.length() > 60 and setup._keys.text.length() > 20, "regras, controles e dica do modo")
			check(previews.size() == mode_count, "imagem por modo")
			for rule in [net.Rules.TEAMS, net.Rules.MIXED, net.Rules.TWISTED_METAL, net.Rules.KART, net.Rules.BRAWL]:
				check(setup._buttons.size() == mode_count + 1, "quantidade de modos em " + kind)
				setup._pick_mode(rule)
				var maps: Array = catalog.for_rules(rule)
				var laps_count: int = net.MAX_KART_LAPS if rule == net.Rules.KART else 0
				check(setup.step == 1 and setup._buttons.size() == maps.size() + 1 + laps_count, "quantidade de mapas e opções")
				if rule == net.Rules.KART:
					check(setup.config.laps == 3 and setup._buttons[2].button_pressed, "padrão de três voltas")
					check(maps == [catalog.KART, catalog.WALUIGI], "circuito padrão e estádio de terra")
					check(setup._picture.texture.resource_path == "res://assets/kart/preview.jpg" and setup._line.text.begins_with("CIRCUITO LÍDER"), "imagem da pista padrão")
					setup._buttons[laps_count + 1].grab_focus()
					check(setup._picture.texture.resource_path == "res://assets/kart/waluigi.jpg" and setup._line.text.begins_with("WALUIGI STADIUM"), "imagem da pista de terra")
					setup._buttons[0].pressed.emit()
					check(setup.config.laps == 1 and setup._line.text.ends_with("1 VOLTA"), "uma volta")
					setup._buttons[9].pressed.emit()
					check(setup.config.laps == 10 and setup._line.text.ends_with("10 VOLTAS"), "dez voltas")
					check(setup.arena == catalog.WALUIGI and setup._picture.texture.resource_path.ends_with("waluigi.jpg"), "troca de voltas preserva a pista")
					check(setup.step == 1 and not menu._local_setup and not net.is_host(), "escolha de voltas não abre sala")
				check((catalog.MARSH in maps) == (rule == net.Rules.TEAMS), "pântano no futebol")
				check((catalog.RING in maps) == (rule == net.Rules.BRAWL), "luta exclusiva")
				check((catalog.TEMPLE in maps) == (rule == net.Rules.BRAWL), "Templo exclusivo da Rixa")
				check((catalog.KART in maps) == (rule == net.Rules.KART), "exclusividade do circuito")
				check((catalog.WALUIGI in maps) == (rule == net.Rules.KART), "exclusividade da pista de terra")
				check((catalog.PORT in maps) == (rule == net.Rules.TWISTED_METAL), "exclusividade do porto")
				setup._pick_map(catalog.FARIAS if rule == net.Rules.KART else catalog.KART)
				check(setup.step == 1 and not menu._local_setup and not net.is_host(), "recusa de mapa incompatível")
				if kind == "local":
					setup._pick_map(maps[-1])
					var room = menu._local_setup
					check(room._players.is_empty() and room._rules == rule and room._map_id == maps[-1], "sala com escolhas anteriores")
					if rule == net.Rules.KART:
						check(room._laps == 10, "voltas no lobby local")
					room._dismiss()
					check(setup.step == 1 and setup.visible and not menu._local_setup, "retorno para mapa")
					if rule == net.Rules.KART:
						check(setup._buttons[9].button_pressed, "voltas preservadas ao voltar da sala")
						check(setup.arena == catalog.WALUIGI and setup._line.text.begins_with("WALUIGI STADIUM"), "pista preservada ao voltar da sala")
				elif kind == "bots":
					var selected: String = maps[-1] if rule == net.Rules.KART else maps[0]
					setup._pick_map(selected)
					check(setup.step == 2 and setup.arena == selected, "configurar bots depois do mapa")
					if rule == net.Rules.KART:
						check(setup.config.laps == 10 and setup._line.text.ends_with("10 VOLTAS"), "voltas na configuração de bots")
						check(setup._line.text.begins_with("WALUIGI STADIUM") and setup._picture.texture.resource_path.ends_with("waluigi.jpg"), "pista na configuração de bots")
					setup._back()
				setup._back()
				await process_frame
		setup._back()
		check(not menu._match_setup and menu._navigation.visible, "voltar de " + kind)
		await process_frame
	for count in [0, 1, 5, 10, 11]:
		net.start_bots({"rules":net.Rules.KART, "laps":count})
		check(net.kart_laps == clampi(count, 1, 10), "limites de voltas em partida de bots")
	net.start_bots({"rules":net.Rules.KART})
	check(net.kart_laps == 3 and net.map == "lider", "padrão sem parâmetro")
	net.start_bots({"rules":net.Rules.KART, "map":"waluigi", "laps":2})
	check(net.map == "waluigi" and net.kart_laps == 2, "corrida no Waluigi Stadium")
	net.start_bots({"rules":net.Rules.KART, "map":"porto"})
	check(net.map == "lider", "pista padrão para mapa incompatível")
	root.get_node("Settings").stop_menu_music()
	menu.queue_free()
	await create_timer(.18).timeout
	print("match_setup_test: ", checks - failures, "/", checks)
	quit(1 if failures else 0)
