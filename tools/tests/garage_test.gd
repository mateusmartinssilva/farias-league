extends SceneTree
## Teste das travas do host. Não abre portas nem grava as preferências locais.
var checks := 0
var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, reason: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		print("FALHA: ", reason)


func _run() -> void:
	var net = root.get_node("Net")
	net.leave()
	net.mode = net.Mode.HOST
	for id in [1, 2, 3]:
		net.players[id] = {"name": "Piloto %d" % id, "skin": "octane.glb", "boost": 0,
				"team": id % 2, "car": -1, "version": "1.4.15"}
	_check(net.garage_available(), "garagem disponível no lobby")
	net._apply_garage(55, true, "", "", 0)
	_check(net.garage_users().is_empty(), "peer sem vaga")
	net._apply_garage(2, false, "Outro", "fox.glb", 1)
	_check(net.players[2].name == "Piloto 2", "só pode salvar se abriu")
	net.request_garage(true)
	net._apply_garage(2, true, "", "", 0)
	net._apply_garage(2, true, "", "", 0)
	_check(net.garage_users().size() == 2, "duas garagens simultâneas")
	net._apply_change(2, 1, "fox.glb")
	_check(net.players[2].team == 0 and net.players[2].skin == "octane.glb", "ignora troca rápida durante edição")
	net.host_shuffle_teams()
	_check(not net.shuffling, "sem embaralhar enquanto edita")
	for rule in [0, 1, 2, 3]:
		net.host_set_rules(rule)
		_check(net.rules == rule, "modo %d" % rule)
		net.host_start_game()
		_check(not net._match_started and net.players[1].car == -1, "bloqueio no modo %d" % rule)
	net.request_garage(false, "Guia", "knuckles_kart.glb", 1)
	_check(net.players[1].name == "Guia" and net.players[1].skin == "knuckles_kart.glb" and net.players[1].boost == 1, "salva nome, carro e boost")
	net.host_start_game()
	_check(not net._match_started and net.garage_users().size() == 1, "o último cliente ainda está na garagem")
	net._apply_garage(2, false, "  ", "../errado.glb", 88)
	_check(net.players[2].name == "Jogador" and net.players[2].skin == "octane.glb" and net.players[2].boost == 1, "valida dados de retorno")
	_check(net.garage_users().is_empty(), "todos prontos")
	net._apply_garage(2, true, "", "", 0)
	net._on_peer_disconnected(2)
	_check(not net.players.has(2) and net.garage_users().is_empty(), "desconexão libera a garagem")
	net.shuffling = true
	net._apply_garage(3, true, "", "", 0)
	_check(not net.in_garage(3), "garagem indisponível no sorteio")
	net.shuffling = false
	net._match_started = true
	net._apply_garage(3, true, "", "", 0)
	_check(not net.in_garage(3) and not net.garage_available(), "entrada tardia não cruza a troca de cena")
	net._match_started = false
	net.mode = net.Mode.CLIENT
	net.players[1].version = "1.4.14"
	_check(not net.garage_available(), "host antigo")
	net.players[1].version = "1.4.15"
	_check(net.garage_available(), "host compatível")
	net.leave()
	_check(net.garage_users().is_empty() and not net.garage_available(), "saída limpa tudo")
	print("garage_test: %d/%d" % [checks - failed, checks])
	quit(1 if failed else 0)
