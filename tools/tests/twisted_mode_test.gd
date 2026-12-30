extends SceneTree
## godot --headless --path . --script res://tools/tests/twisted_mode_test.gd
## Exercita a seleção de modos sem abrir portas nem salvar preferências.

var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FALHA: ", label)


func _run() -> void:
	var net = root.get_node("Net")
	var teams: int = net.Rules.TEAMS
	var stays: int = net.Rules.WINNER_STAYS
	var mixed: int = net.Rules.MIXED
	var combat: int = net.Rules.TWISTED_METAL
	_check(teams == 0 and stays == 1 and mixed == 2 and combat == 3, "identificadores de rede")
	_check(net.has_weapons(mixed) and net.has_weapons(combat), "os dois modos têm armas")
	_check(not net.has_weapons(teams) and not net.has_weapons(stays), "outros modos sem armas")
	# A preferência real por arena não pode influenciar a simulação de versões.
	net.local_map = "district13"
	net._port_selected = true
	net.start_bots({"rules": combat})
	_check(net.map == "porto", "preferência do porto para combate")
	net.start_bots({"rules": mixed})
	_check(net.map == "district13", "restaura a arena com gols no Misto")
	net.start_bots({"rules": teams, "map": "porto"})
	_check(net.map != "porto", "rejeita porto explícito no futebol")
	net.start_offline()
	_check(net.map == "district13", "treino preservado")
	var cfg := {"per_team": 2, "team": 1, "level": 2, "rules": combat}
	net.start_bots(cfg)
	cfg["rules"] = teams
	_check(net.rules == combat and net.bot_match.rules == combat, "modo offline independente do menu")
	_check(net.bot_match.per_team == 2 and net.bot_match.team == 1 and net.bot_match.level == 2, "opções dos bots")
	net.start_bots({"rules": mixed})
	_check(net.rules == mixed and net.bot_match.rules == mixed, "Misto contra bots")
	net.start_offline()
	_check(net.rules == teams and net.bot_match.is_empty(), "treino sem armas")
	net.start_bots({"per_team": 1, "team": 0, "level": 1})
	_check(net.rules == teams, "configuração anterior continua no futebol")
	net.leave()

	# Simula um lobby local sem iniciar um servidor ENet.
	net.mode = net.Mode.HOST
	net.players = {1: {"name": "Host", "team": 0, "version": "1.4.11"}}
	_check(net.next_rules(1) == mixed and net.next_rules(-1) == combat, "host pode pré-selecionar os dois modos")
	net.host_set_rules(combat)
	_check(net.rules == combat and not net.combat_problem(combat, true).is_empty(), "faltam adversários")
	net.players[2] = {"name": "Piloto", "team": 1}
	net._check_rules()
	_check(net.rules == combat and not net.combat_problem(combat, true).is_empty(), "aguarda versão do cliente")
	net.players[2]["version"] = "1.4.9"
	net._check_rules()
	_check(net.rules == teams and net.next_rules(1) == teams, "versão antiga retorna ao futebol")
	net.host_set_rules(combat)
	_check(net.rules == teams, "host não força combate com versões incompatíveis")
	net.players[2]["version"] = "1.4.10"
	net.host_set_rules(combat)
	_check(net.rules == teams and net.next_rules(-1) == mixed, "1.4.10 ainda não conhece a arena sem bola")
	net.host_set_rules(mixed)
	_check(net.rules == mixed and net.combat_problem(mixed, true) == "", "1.4.10 mantém o futebol com armas")
	net.players[2]["version"] = "1.4.11"
	net.host_set_rules(combat)
	_check(net.rules == combat and net.combat_problem(combat, true) == "", "combate 1x1")
	_check(net.map == "district13", "preferência pelo porto não impede combate em versões antigas")
	net.host_shuffle_teams()
	_check(net.shuffling, "sorteio em combate")
	net._finish_shuffle()
	_check(net.rules == combat and net.combat_problem(combat, true) == "", "times após o sorteio")
	net.players[3] = {"name": "Piloto 3", "team": 1, "version": "1.4.11"}
	_check(net.next_rules(1) == teams and net.next_rules(-1) == mixed, "ciclo dos modos")
	net.host_set_rules(stays)
	_check(net.rules == stays and net.next_rules(1) == mixed, "preserva Quem toma gol sai")
	net.host_set_rules(mixed)
	_check(net.next_rules(1) == combat and net.next_rules(-1) == stays, "quatro modos disponíveis")
	net.host_set_rules(combat)
	net.players[3]["version"] = "1.4.10"
	net._check_rules()
	_check(net.rules == teams and net.next_rules(-1) == mixed, "entrada tardia da 1.4.10 impede combate sem bola")
	net.host_set_rules(stays)
	net.players.erase(3)
	net._check_rules()
	_check(net.rules == teams and net.next_rules(-1) == combat, "volta para dois jogadores")
	net.mode = net.Mode.CLIENT
	net.host_set_rules(combat)
	_check(net.rules == teams, "cliente não troca o modo")
	net._rx_zz_map("porto")
	_check(net.map != "porto", "a confirmação do modo pode vir depois do mapa")
	net._rx_zz_rules(combat)
	_check(net.rules == combat, "cliente recebe o modo do host")
	_check(net.map == "porto", "cliente acompanha o mapa")
	_check(net.combat_problem(combat, true).contains("1.4.14"), "porto exige versão com colisões")
	for p in net.players.values():
		p["version"] = "1.4.14"
	_check(net.combat_problem(combat, true) == "", "porto com jogadores compatíveis")
	net._rx_zz_rules(2)
	_check(net.rules == mixed, "host antigo selecionou futebol com armas")
	_check(net.map != "porto", "cliente não entra no porto com bola")
	net._rx_zz_rules(99)
	_check(net.rules == teams, "modo desconhecido não ativa combate")
	net.leave()
	_check(net.rules == teams, "saída do lobby limpa o modo")
	print("twisted_mode_test: ", checks - failures, "/", checks)
	quit(0 if failures == 0 else 1)
