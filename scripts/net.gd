extends Node
## Autoload "Net": conexão LAN (ENet), lobby, descoberta automática de partidas e
## o tráfego do jogo (inputs dos clientes e estado do host).
##
## Host autoritativo: o host roda a MatchSim oficial. Os clientes mandam só os inputs
## e recebem o estado ~60 vezes por segundo. O cliente prevê o próprio carro e interpola o resto.

signal players_changed
signal connection_failed(reason: String)
signal connected_to_host
signal game_starting
signal map_changed
signal rules_changed
signal shuffle_started    # o host mandou embaralhar os times
signal shuffle_finished   # os times novos já estão em `players`
signal host_left
signal servers_changed

const GAME_PORT := 7777
const DISCOVERY_PORT := 7778
const MAX_PLAYERS := 4
const GAME_ID := "FariasLeague1"
## Quanto tempo a tela "Embaralhando" fica sorteando antes de mostrar os times (s).
const SHUFFLE_TIME := 3.0

enum Mode { OFFLINE, HOST, CLIENT }
## Os números são compartilhados na rede. Mantenha os modos anteriores na mesma ordem.
enum Rules { TEAMS, WINNER_STAYS, MIXED, TWISTED_METAL, KART, BRAWL }
const RULES_NAMES := ["Times", "Quem toma gol sai", "Misto", "Twisted Metal", "Corrida de Kart", "Rixa dos Pilotos"]
const ARENA_VERSION := "1.4.23"
const KART_VERSION := "1.4.24"
const DEFAULT_KART_LAPS := 3
const MAX_KART_LAPS := 10
const STAYS_PLAYERS := 3
const STAYS_VERSION := "1.4.4"   # primeira versão do jogo que conhece esse modo
## O valor 2 da versão 1.4.10 continua sendo o futebol com armas, agora chamado Misto.
const COMBAT_VERSIONS := {Rules.MIXED: "1.4.10", Rules.TWISTED_METAL: "1.4.11"}
const GARAGE_VERSION := "1.4.15"
const PORT_VERSION := "1.4.14"   # colisões e posições dos boosts mudam neste mapa
const TWISTED_CONTROLS := "Metralhadora (segure F/L3)   ·   Bazuca (G/↑, recarga de 5 s)"

var mode := Mode.OFFLINE
var local_name := "Jogador"
var local_skin := SkinLoader.DEFAULT_SKIN
var local_ball := "original"
var local_map := Maps.FARIAS   # último mapa compartilhado com o treino
var _port_selected := false    # escolha exclusiva do Twisted Metal
var _preset_room := false
var _pending_port := false     # ao entrar, o mapa pode chegar antes da confirmação do modo
var _pending_ring := ""
var _pending_track := ""
var map := Maps.FARIAS         # mapa da partida (em rede, quem escolhe é o host)
var rules := Rules.TEAMS       # nos bots, o jogador escolhe. Na rede, o host escolhe.
var kart_laps := DEFAULT_KART_LAPS:
	set(value):
		kart_laps = clampi(value, 1, MAX_KART_LAPS)
var local_boost := Car.Boost.FIRE   # efeito do propulsor: fogo ou fumaça
## id do peer -> {"name", "team", "skin", "boost", "car", "version" (só versões 1.4.4 em diante)}
var players := {}
# A ordem da lista é a ordem das telas e dos carros, independente do time.
var local_players: Array = []
var match_seed := 0
var shuffling := false    # sorteio dos times em andamento
var found_servers := {}   # ip -> {"name", "players", "time"}

# Jogo em andamento (preenchido pela cena do jogo)
var game: Node = null
# Inclui a transição de cena, antes que o nó da partida exista.
var _match_started := false

var _peer: ENetMultiplayerPeer
var _broadcast: PacketPeerUDP
var _listen: PacketPeerUDP
var _broadcast_timer := 0.0
var _shuffle_left := 0.0


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(func(): _fail("Não consegui conectar ao host."))
	multiplayer.server_disconnected.connect(_on_server_gone)
	_load_settings()


# ---------------------------------------------------------------- Configurações locais
func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("user://settings.cfg") == OK:
		local_name = cfg.get_value("player", "name", local_name)
		local_skin = cfg.get_value("player", "skin", local_skin)
		local_ball = BallLooks.valid(str(cfg.get_value("player", "ball", local_ball)))
		local_map = Maps.valid(str(cfg.get_value("player", "map", local_map)))
		_port_selected = bool(cfg.get_value("player", "port_selected", false))
		local_boost = clampi(int(cfg.get_value("player", "boost", local_boost)), 0, Car.Boost.size() - 1)


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load("user://settings.cfg")
	cfg.set_value("player", "name", local_name)
	cfg.set_value("player", "skin", local_skin)
	cfg.set_value("player", "ball", local_ball)
	cfg.set_value("player", "map", local_map)
	cfg.set_value("player", "port_selected", _port_selected)
	cfg.set_value("player", "boost", local_boost)
	cfg.save("user://settings.cfg")


func selected_map(battle: bool) -> String:
	return Maps.PORT if battle and _port_selected else Maps.valid(local_map, battle)


func choose_map(id: String, battle: bool) -> void:
	if battle:
		_port_selected = id == Maps.PORT
	if id != Maps.PORT:
		local_map = Maps.valid(id)
	save_settings()


## Endereços IPv4 desta máquina na rede local (para mostrar na tela do host).
static func local_ips() -> PackedStringArray:
	var out := PackedStringArray()
	for ip in IP.get_local_addresses():
		if ip.contains(":") or ip.begins_with("127.") or ip.begins_with("169.254."):
			continue
		if ip.begins_with("192.168.") or ip.begins_with("10.") or ip.begins_with("172."):
			out.append(ip)
	return out


# ---------------------------------------------------------------- Host / cliente
func host(rule: int = Rules.TEAMS, arena := "", laps := DEFAULT_KART_LAPS) -> Error:
	leave()
	if rule < 0 or rule >= Rules.size() or (arena != "" and arena not in Maps.for_rules(rule)):
		return ERR_INVALID_PARAMETER
	_preset_room = arena != ""
	rules = rule as Rules
	if rules == Rules.BRAWL:
		map = arena if arena in Maps.BRAWL_LIST else Maps.TEMPLE
	elif rules == Rules.KART:
		map = Maps.valid_track(arena)
		kart_laps = laps
	elif _preset_room:
		map = arena
		choose_map(arena, rules == Rules.TWISTED_METAL)
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_server(GAME_PORT, MAX_PLAYERS - 1)
	if err != OK:
		_fail("Não consegui abrir a porta %d (erro %d). Já tem outro jogo aberto?" % [GAME_PORT, err])
		return err
	multiplayer.multiplayer_peer = _peer
	mode = Mode.HOST
	players = {1: {"name": local_name, "team": 0, "skin": local_skin, "boost": local_boost, "car": -1, "version": Boot.version}}
	if rules == Rules.KART:
		# A ficha do host chega antes do modo e de novo na largada, pelos RPCs existentes.
		players[1]["laps"] = kart_laps
	_broadcast = PacketPeerUDP.new()
	_broadcast.set_broadcast_enabled(true)
	_broadcast.set_dest_address("255.255.255.255", DISCOVERY_PORT)
	players_changed.emit()
	return OK


func join(ip: String) -> Error:
	leave()
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_client(ip.strip_edges(), GAME_PORT)
	if err != OK:
		_fail("Endereço inválido: %s" % ip)
		return err
	multiplayer.multiplayer_peer = _peer
	mode = Mode.CLIENT
	map = Maps.FARIAS   # até o host dizer qual é (um host de versão antiga só tem esse)
	return OK


func leave() -> void:
	_preset_room = false
	if _peer != null:
		_peer.close()
		_peer = null
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if _broadcast != null:
		_broadcast.close()
		_broadcast = null
	mode = Mode.OFFLINE
	local_players = []
	players = {}
	shuffling = false
	rules = Rules.TEAMS
	kart_laps = DEFAULT_KART_LAPS
	_pending_port = false
	_pending_ring = ""
	_pending_track = ""
	map = selected_map(false)
	game = null
	_match_started = false


## Partida offline com bots: per_team, level, team e rules. Vazio = treino.
var bot_match := {}


func start_offline() -> void:
	leave()
	mode = Mode.OFFLINE
	bot_match = {}
	players = {1: {"name": local_name, "team": 0, "skin": local_skin, "boost": local_boost, "car": -1}}


## Partida presencial, sem abrir portas, alterar o limite LAN ou salvar os controles.
func start_local(roster: Array, arena: String, rule: int, laps := DEFAULT_KART_LAPS) -> bool:
	if roster.size() < 2 or roster.size() > 6 or rule not in [Rules.TEAMS, Rules.MIXED, Rules.TWISTED_METAL, Rules.KART, Rules.BRAWL]:
		return false
	var used := {}
	var teams := [0, 0]
	for slot: Dictionary in roster:
		if not slot.has_all(["device", "team", "skin", "boost", "name"]):
			return false
		var device: int = slot.device
		if device < -1 or used.has(device) or slot.team not in [0, 1]:
			return false
		used[device] = true
		teams[slot.team] += 1
	if rule not in [Rules.KART, Rules.BRAWL] and (teams.min() < 1 or teams.max() > 3):
		return false
	start_offline()
	local_players = roster.duplicate(true)
	rules = rule as Rules
	if rules == Rules.KART:
		kart_laps = laps
	map = arena if arena in Maps.for_rules(rule) else Maps.for_rules(rule)[0]
	return true


func start_bots(config: Dictionary) -> void:
	start_offline()
	bot_match = config.duplicate()
	var choice := int(bot_match.get("rules", Rules.TEAMS))
	if has_weapons(choice) or choice in [Rules.KART, Rules.BRAWL]:
		rules = choice as Rules
	if rules == Rules.BRAWL:
		map = str(bot_match.get("map",Maps.TEMPLE))
	elif rules == Rules.KART:
		kart_laps = int(bot_match.get("laps", DEFAULT_KART_LAPS))
		bot_match["laps"] = kart_laps
		map = Maps.valid_track(str(bot_match.get("map", Maps.KART)))
		bot_match["map"] = map
	else:
		var battle := rules == Rules.TWISTED_METAL
		map = Maps.valid(str(bot_match.get("map", selected_map(battle))), battle)
	if map not in Maps.for_rules(rules):
		map = Maps.for_rules(rules)[0]
	bot_match["rules"] = rules


func match_scene() -> String:
	if rules == Rules.BRAWL:
		return "res://scenes/brawl.tscn"
	return "res://scenes/kart.tscn" if rules == Rules.KART else "res://scenes/game.tscn"


static func laps_text(count: int) -> String:
	return "1 volta" if count == 1 else "%d voltas" % count


func kart_problem() -> String:
	if players.size() < 2:
		return "Aguardando mais um piloto."
	for p in players.values():
		if not p.has("version"):
			return "Aguardando a versão de %s." % p.name
		if Boot.compare(p.version, KART_VERSION) < 0:
			return "%s precisa atualizar para a versão %s." % [p.name, KART_VERSION]
	return ""


func is_host() -> bool:
	return mode == Mode.HOST


func my_id() -> int:
	return multiplayer.get_unique_id() if mode != Mode.OFFLINE else 1


func _fail(reason: String) -> void:
	leave()
	connection_failed.emit(reason)


func _on_connected() -> void:
	connected_to_host.emit()
	_rx_hello.rpc_id(1, local_name, local_skin, GAME_ID)
	_rx_zz_version.rpc_id(1, Boot.version)


func _on_server_gone() -> void:
	leave()
	host_left.emit()


func _on_peer_connected(_id: int) -> void:
	pass  # espera o "hello" com o nome


func _on_peer_disconnected(id: int) -> void:
	if mode == Mode.HOST:
		players.erase(id)
		_sync_players()
		if game != null:
			game.on_peer_left(id)


@rpc("any_peer", "call_remote", "reliable")
func _rx_hello(player_name: String, skin: String, game_id: String) -> void:
	if mode != Mode.HOST:
		return
	var id := multiplayer.get_remote_sender_id()
	if players.has(id):
		return
	if game_id != GAME_ID or players.size() >= MAX_PLAYERS or game != null or _match_started:
		_rx_kick.rpc_id(id, "Partida cheia ou já começou." if game_id == GAME_ID else "Versão diferente do jogo.")
		_peer.disconnect_peer.call_deferred(id)
		return
	# Coloca no time com menos jogadores
	var counts := [0, 0]
	for p in players.values():
		counts[p["team"]] += 1
	players[id] = {"name": player_name.substr(0, 16), "team": 0 if counts[0] <= counts[1] else 1, "skin": skin, "boost": Car.Boost.FIRE, "car": -1}
	_sync_players()
	_rx_zz_map.rpc_id(id, map)
	# Aguarde a versão antes de enviar um modo que o cliente possa interpretar errado.
	if not has_weapons(rules) and rules not in [Rules.KART, Rules.BRAWL]:
		_rx_zz_rules.rpc_id(id, rules)
	if shuffling:
		_rx_team_shuffle.rpc_id(id, true)


@rpc("authority", "call_remote", "reliable")
func _rx_kick(reason: String) -> void:
	_fail(reason)


func _sync_players() -> void:
	_check_rules()
	players_changed.emit()
	if mode == Mode.HOST:
		_rx_players.rpc(players)


@rpc("authority", "call_remote", "reliable")
func _rx_players(p: Dictionary) -> void:
	_set_roster(p)
	players_changed.emit()


func _set_roster(p: Dictionary) -> void:
	players = p
	kart_laps = int(players.get(1, {}).get("laps", DEFAULT_KART_LAPS))


## Pedido do jogador local para trocar time/skin (o host decide). team = -1 mantém o time.
func request_change(team: int, skin: String) -> void:
	local_skin = skin
	save_settings()
	if mode == Mode.HOST:
		_apply_change(1, team, skin)
	else:
		_rx_change.rpc_id(1, team, skin)


@rpc("any_peer", "call_remote", "reliable")
func _rx_change(team: int, skin: String) -> void:
	if mode == Mode.HOST:
		_apply_change(multiplayer.get_remote_sender_id(), team, skin)


func _apply_change(id: int, team: int, skin: String) -> void:
	if not players.has(id) or in_garage(id) or _match_started:
		return
	var count := 0
	for pid in players:
		if pid != id and players[pid]["team"] == team and team >= 0:
			count += 1
	if team >= 0 and count < 2 and not shuffling:
		players[id]["team"] = clampi(team, 0, 1)
	players[id]["skin"] = skin
	_sync_players()


## Conta ao host o efeito de propulsor escolhido na garagem, para todos verem o mesmo.
func send_boost_style() -> void:
	if mode == Mode.HOST:
		_apply_boost_style(1, local_boost)
	elif mode == Mode.CLIENT:
		_rx_z_boost_style.rpc_id(1, local_boost)


## O nome começa com "_rx_z" para ficar por último na ordem alfabética: assim as versões
## anteriores do jogo continuam entendendo os outros RPCs.
@rpc("any_peer", "call_remote", "reliable")
func _rx_z_boost_style(style: int) -> void:
	if mode == Mode.HOST:
		_apply_boost_style(multiplayer.get_remote_sender_id(), style)


func _apply_boost_style(id: int, style: int) -> void:
	if players.has(id) and not in_garage(id) and not _match_started:
		players[id]["boost"] = clampi(style, 0, Car.Boost.size() - 1)
		_sync_players()


func garage_available() -> bool:
	if mode == Mode.OFFLINE or _match_started or game != null or not players.has(my_id()):
		return false
	return mode == Mode.HOST or Boot.compare(players.get(1, {}).get("version", "0.0.0"), GARAGE_VERSION) >= 0


func in_garage(id: int) -> bool:
	return players.has(id) and players[id].get("garage", false)


func garage_users() -> PackedStringArray:
	var names := PackedStringArray()
	for id in players:
		if in_garage(id):
			names.append(players[id]["name"])
	return names


## A janela só abre depois que o host confirmar em _rx_players. Ao fechar,
## a escolha e a liberação da vaga vão no mesmo pacote confiável.
func request_garage(open: bool, pilot := "", skin := "", boost := 0) -> void:
	if not garage_available() or (open and shuffling) or in_garage(my_id()) == open:
		return
	if mode == Mode.HOST:
		_apply_garage(1, open, pilot, skin, boost)
	elif mode == Mode.CLIENT:
		_rx_zzz_garage.rpc_id(1, open, pilot, skin, boost)


# O sufixo mantém os IDs dos RPCs anteriores. Um cliente só altera a própria vaga.
@rpc("any_peer", "call_remote", "reliable")
func _rx_zzz_garage(open: bool, pilot: String, skin: String, boost: int) -> void:
	_apply_garage(multiplayer.get_remote_sender_id(), open, pilot, skin, boost)


func _apply_garage(id: int, open: bool, pilot: String, skin: String, boost: int) -> void:
	if mode != Mode.HOST or _match_started or game != null or not players.has(id):
		return
	if open == in_garage(id) or (open and shuffling):
		return
	var p: Dictionary = players[id]
	if open:
		p["garage"] = true
	else:
		var nick := pilot.replace("\n", " ").replace("\r", " ").strip_edges().left(16)
		p["name"] = nick if not nick.is_empty() else "Jogador"
		if skin == skin.get_file() and not skin.contains(":") and skin.get_extension().to_lower() in ["glb", "gltf"]:
			p["skin"] = skin
		p["boost"] = clampi(boost, 0, Car.Boost.size() - 1)
		p.erase("garage")
	_sync_players()


## Host: sorteia os times de novo. Todos veem a tela "Embaralhando" e, no fim, o mesmo resultado.
func host_shuffle_teams() -> void:
	if mode != Mode.HOST or shuffling or game != null or _match_started or rules in [Rules.WINNER_STAYS, Rules.KART, Rules.BRAWL] or players.size() < 2 or not garage_users().is_empty():
		return
	_shuffle_left = SHUFFLE_TIME
	_rx_team_shuffle.rpc(true)
	_rx_team_shuffle(true)


## O sorteio só acontece no fim da animação, com quem estiver no lobby nessa hora.
func _finish_shuffle() -> void:
	var teams := draw_teams(players)
	for id in teams:
		players[id]["team"] = teams[id]
	_sync_players()
	_rx_team_shuffle.rpc(false)
	_rx_team_shuffle(false)


## Sorteia times equilibrados (diferença de no máximo um jogador), sempre diferentes dos atuais.
## Devolve id -> time.
static func draw_teams(current: Dictionary) -> Dictionary:
	var ids := current.keys()
	var out := {}
	var changed := false
	while not changed:
		ids.shuffle()
		var first := randi() % 2
		for i in ids.size():
			out[ids[i]] = (i + first) % 2
		changed = ids.size() < 2 or ids.any(func(id): return out[id] != current[id]["team"])
	return out


## O nome fica por último na ordem alfabética dos RPCs de propósito: a Godot numera os RPCs
## nessa ordem, e assim os outros mantêm o número das versões anteriores do jogo.
@rpc("authority", "call_remote", "reliable")
func _rx_team_shuffle(running: bool) -> void:
	shuffling = running
	if running:
		shuffle_started.emit()
	else:
		_check_rules()
		shuffle_finished.emit()


## Host: troca o mapa da próxima partida e avisa todo mundo.
func host_set_map(id: String) -> void:
	if _preset_room or rules in [Rules.KART, Rules.BRAWL] or mode != Mode.HOST or game != null:
		return
	var battle := rules == Rules.TWISTED_METAL
	if id not in Maps.for_rules(rules):
		return
	choose_map(id, battle)
	_publish_map(selected_map(battle))


func _publish_map(id: String) -> void:
	map = id
	_rx_zz_map.rpc(map)
	map_changed.emit()


## Nome escolhido para ficar por último na ordem alfabética (veja _rx_team_shuffle).
@rpc("authority", "call_remote", "reliable")
func _rx_zz_map(id: String) -> void:
	if id in Maps.BRAWL_LIST:
		if rules == Rules.BRAWL:
			map = id
			map_changed.emit()
		else:
			_pending_ring = id
		return
	if rules == Rules.BRAWL or (id == Maps.MARSH and rules != Rules.TEAMS):
		return
	if id in Maps.KART_LIST and rules != Rules.KART:
		_pending_track = id
		return # O modo só é confirmado depois de verificar a versão.
	_pending_port = id == Maps.PORT and rules != Rules.TWISTED_METAL
	if _pending_port:
		return
	map = Maps.valid_track(id) if rules == Rules.KART else Maps.valid(id, rules == Rules.TWISTED_METAL)
	map_changed.emit()


## Por que o modo "Quem toma gol sai" não pode ser jogado agora ("" = pode).
func stays_problem() -> String:
	if players.size() != STAYS_PLAYERS:
		return "precisa de %d jogadores no lobby" % STAYS_PLAYERS
	for p in players.values():
		if Boot.compare(p.get("version", "0.0.0"), STAYS_VERSION) < 0:
			return "%s precisa atualizar o jogo" % p["name"]
	return ""


static func has_weapons(r: int) -> bool:
	return COMBAT_VERSIONS.has(r)


## O host pode escolher combate antes de os amigos entrarem na sala.
func combat_problem(r: Rules, check_teams := false) -> String:
	var port := r == Rules.TWISTED_METAL and map == Maps.PORT
	var required: String = PORT_VERSION if port else COMBAT_VERSIONS[r]
	var teams := [false, false]
	for p in players.values():
		if Boot.compare(p.get("version", "0.0.0"), required) < 0:
			if port:
				if not p.has("version"):
					return "Porto de Ferro exige a versão %s. Aguardando confirmação de %s." % [required, p["name"]]
				return "Para jogar no Porto de Ferro, %s precisa da versão %s ou mais recente." % [p["name"], required]
			return "%s precisa da versão %s ou mais recente." % [p["name"], required]
		teams[p["team"]] = true
	if check_teams and not (teams[0] and teams[1]):
		return "Para começar, coloque ao menos um jogador em cada time."
	return ""


func _rules_available(r: Rules) -> bool:
	match r:
		Rules.TEAMS:
			return true
		Rules.WINNER_STAYS:
			return stays_problem() == ""
		Rules.MIXED, Rules.TWISTED_METAL:
			return combat_problem(r) == ""
	return false


## As setas pulam os modos indisponíveis para a composição atual da sala.
func next_rules(step: int) -> Rules:
	for i in range(1, Rules.size()):
		var candidate := wrapi(rules + step * i, 0, Rules.size()) as Rules
		if _rules_available(candidate):
			return candidate
	return rules


## Host: troca o modo de jogo da próxima partida e avisa todo mundo.
func host_set_rules(r: Rules) -> void:
	if _preset_room or mode != Mode.HOST or game != null or shuffling or r == rules:
		return
	if not _rules_available(r):
		return
	rules = r
	var next_map := selected_map(rules == Rules.TWISTED_METAL)
	if next_map not in Maps.for_rules(rules):
		next_map = Maps.FARIAS
	# Uma preferência salva no modo contra bots não deve impedir uma sala
	# com versões anteriores de entrar no combate dos mapas originais.
	if next_map == Maps.PORT:
		for p in players.values():
			if Boot.compare(p.get("version", "0.0.0"), PORT_VERSION) < 0:
				next_map = selected_map(false)
				break
	# Ao sair do porto, envie primeiro o cenário comum. Ao entrar, confirme
	# antes o modo de combate para o cliente não montar a arena errada.
	if map == Maps.PORT and next_map != map:
		_publish_map(next_map)
	_rx_zz_rules.rpc(rules)
	if next_map != map:
		_publish_map(next_map)
	rules_changed.emit()


## Uma entrada ainda sem versão não desfaz a escolha do host. A partida fica
## bloqueada até chegar a confirmação da versão de todos os jogadores.
func _check_rules() -> void:
	if _preset_room or mode != Mode.HOST or game != null:
		return
	if rules == Rules.WINNER_STAYS and stays_problem() != "":
		host_set_rules(Rules.TEAMS)
	elif has_weapons(rules):
		for p in players.values():
			if p.has("version") and Boot.compare(p["version"], COMBAT_VERSIONS[rules]) < 0:
				host_set_rules(Rules.TEAMS)
				return


## Nomes escolhidos para ficar por último na ordem alfabética (veja _rx_team_shuffle).
@rpc("authority", "call_remote", "reliable")
func _rx_zz_rules(r: int) -> void:
	if r == Rules.KART and mode == Mode.CLIENT and Boot.compare(players.get(1, {}).get("version", "0.0.0"), KART_VERSION) < 0:
		_fail("O host precisa atualizar para a versão %s para jogar a corrida." % KART_VERSION)
		return
	rules = (r if r >= 0 and r < Rules.size() else Rules.TEAMS) as Rules
	if rules == Rules.BRAWL:
		_rx_zz_map(_pending_ring if _pending_ring != "" else (map if map in Maps.BRAWL_LIST else Maps.TEMPLE))
	elif rules == Rules.KART:
		_rx_zz_map(Maps.valid_track(_pending_track if _pending_track != "" else map))
	elif _pending_port and rules == Rules.TWISTED_METAL:
		_rx_zz_map(Maps.PORT)
	elif map in Maps.BRAWL_LIST or (map == Maps.MARSH and rules != Rules.TEAMS):
		_rx_zz_map(Maps.FARIAS)
	elif map in Maps.KART_LIST or (map == Maps.PORT and rules != Rules.TWISTED_METAL):
		_rx_zz_map(Maps.valid(map))
	_pending_port = false
	_pending_ring = ""
	_pending_track = ""
	rules_changed.emit()


## Cliente -> host: versão do jogo de quem entrou.
@rpc("any_peer", "call_remote", "reliable")
func _rx_zz_version(version: String) -> void:
	var id := multiplayer.get_remote_sender_id()
	if mode == Mode.HOST and players.has(id) and Boot.is_version(version):
		players[id]["version"] = version
		_sync_players()
		if (rules == Rules.BRAWL or map == Maps.MARSH) and game == null:
			if Boot.compare(version, ARENA_VERSION) < 0:
				_rx_kick.rpc_id(id, "Esta arena requer a versão %s. Use Verificar atualizações." % ARENA_VERSION)
				if _peer:
					_peer.disconnect_peer.call_deferred(id)
				return
			_rx_zz_rules.rpc_id(id, rules)
		elif rules == Rules.KART and game == null:
			if Boot.compare(version, KART_VERSION) < 0:
				_rx_kick.rpc_id(id, "A corrida requer a versão %s. Use Verificar atualizações." % KART_VERSION)
				if _peer:
					_peer.disconnect_peer.call_deferred(id)
				return
			_rx_zz_rules.rpc_id(id, rules)
		elif has_weapons(rules) and game == null and Boot.compare(version, COMBAT_VERSIONS[rules]) >= 0:
			_rx_zz_rules.rpc_id(id, rules)


func arena_problem() -> String:
	if rules != Rules.BRAWL and map != Maps.MARSH:
		return ""
	if rules == Rules.BRAWL and players.size() < 2:
		return "Aguardando mais um piloto."
	for p in players.values():
		if Boot.compare(p.get("version","0.0.0"), ARENA_VERSION) < 0:
			return "%s precisa da versão %s ou mais recente." % [p.name, ARENA_VERSION]
	return ""


## Host: começa a partida para todo mundo.
func host_start_game() -> void:
	if mode != Mode.HOST or game != null or _match_started or shuffling or not garage_users().is_empty():
		return
	if map not in Maps.for_rules(rules) or arena_problem() != "":
		return
	if rules == Rules.KART and kart_problem() != "":
		return
	if rules == Rules.WINNER_STAYS and stays_problem() != "":
		return
	# Ainda não há vaga para um peer que não enviou o "hello".
	for id in multiplayer.get_peers():
		if not players.has(id):
			return
	if has_weapons(rules) and combat_problem(rules, true) != "":
		return
	match_seed = randi()
	# Ordem fixa dos carros: por time, depois por id
	var ids := players.keys()
	ids.sort_custom(func(a, b): return [players[a]["team"], a] < [players[b]["team"], b])
	for i in ids.size():
		players[ids[i]]["car"] = i
	_rx_start.rpc(players, match_seed)
	_rx_start(players, match_seed)


@rpc("authority", "call_remote", "reliable")
func _rx_start(p: Dictionary, seed_value: int) -> void:
	_match_started = true
	_set_roster(p)
	match_seed = seed_value
	game_starting.emit()
	get_tree().change_scene_to_file(match_scene())


func back_to_lobby() -> void:
	if mode == Mode.HOST:
		_rx_back_to_lobby.rpc()
		_rx_back_to_lobby()


@rpc("authority", "call_remote", "reliable")
func _rx_back_to_lobby() -> void:
	_match_started = false
	game = null
	_check_rules()   # alguém pode ter saído durante a partida
	get_tree().change_scene_to_file("res://scenes/lobby.tscn")


# ---------------------------------------------------------------- Tráfego do jogo
## Cliente -> host: inputs (os últimos 4, para aguentar pacote perdido).
func send_inputs(data: PackedByteArray) -> void:
	_rx_inputs.rpc_id(1, data)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rx_inputs(data: PackedByteArray) -> void:
	if mode == Mode.HOST and game != null:
		game.on_remote_inputs(multiplayer.get_remote_sender_id(), data)


## Host -> clientes: estado do jogo.
func send_snapshot(data: PackedByteArray) -> void:
	_rx_snapshot.rpc(data)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rx_snapshot(data: PackedByteArray) -> void:
	if mode == Mode.CLIENT and game != null:
		game.on_snapshot(data)


func send_events(events: Array) -> void:
	_rx_events.rpc(events)


@rpc("authority", "call_remote", "reliable")
func _rx_events(events: Array) -> void:
	if mode == Mode.CLIENT and game != null:
		game.on_events(events)


func send_host_command(cmd: String) -> void:
	_rx_command.rpc_id(1, cmd)


@rpc("any_peer", "call_remote", "reliable")
func _rx_command(cmd: String) -> void:
	if mode == Mode.HOST and game != null:
		game.on_command(multiplayer.get_remote_sender_id(), cmd)


# ---------------------------------------------------------------- Descoberta na rede
func start_listening() -> void:
	stop_listening()
	_listen = PacketPeerUDP.new()
	var err := _listen.bind(DISCOVERY_PORT)
	if err != OK:
		_listen = null
	found_servers = {}


func stop_listening() -> void:
	if _listen != null:
		_listen.close()
		_listen = null


func _process(delta: float) -> void:
	if mode == Mode.HOST and shuffling:
		_shuffle_left -= delta
		if _shuffle_left <= 0.0:
			_finish_shuffle()
	# Host anuncia a partida a cada segundo
	if mode == Mode.HOST and _broadcast != null and game == null:
		_broadcast_timer -= delta
		if _broadcast_timer <= 0.0:
			_broadcast_timer = 1.0
			var msg := JSON.stringify({"game": GAME_ID, "name": local_name, "players": players.size(), "rules": rules, "map": map})
			_broadcast.put_packet(msg.to_utf8_buffer())
	# Cliente escuta anúncios
	if _listen != null:
		var changed := false
		while _listen.get_available_packet_count() > 0:
			var pkt := _listen.get_packet()
			var ip := _listen.get_packet_ip()
			var data = JSON.parse_string(pkt.get_string_from_utf8())
			if data is Dictionary and data.get("game", "") == GAME_ID:
				found_servers[ip] = {"name": str(data.get("name", "?")), "players": int(data.get("players", 0)), "rules": clampi(int(data.get("rules", 0)), 0, Rules.size() - 1), "map": str(data.get("map","")), "time": Time.get_ticks_msec()}
				changed = true
		for ip in found_servers.keys():
			if Time.get_ticks_msec() - found_servers[ip]["time"] > 4000:
				found_servers.erase(ip)
				changed = true
		if changed:
			servers_changed.emit()
