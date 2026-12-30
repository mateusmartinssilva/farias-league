extends Node
## Autoload "Updater": atualização do jogo pela rede local, de jogador para jogador.
##
## Todo jogo aberto responde "tenho a versão X" (UDP 7779) e entrega os próprios arquivos (TCP 7779).
## Quem clica em "Verificar atualizações" pergunta para a rede, escolhe a versão mais nova, baixa,
## confere a assinatura e o SHA-256 e guarda em user://updates. Quem abre a versão baixada é o boot.gd.

signal changed

enum State { IDLE, SEARCHING, DOWNLOADING, READY }

const PORT := 7779
const MAGIC := "FariasLeagueUpdate1"
const SEARCH_TIME := 2.5
const TIMEOUT := 8.0             # s sem receber nada
const MAX_MANIFEST := 65536
const MAX_CLIENTS := 8
const CHUNK := 65536
const NOT_FOUND := -1

var state := State.IDLE
var message := ""
var progress := 0.0              # 0..1 durante o download
var new_version := ""            # versão baixada, esperando reabrir

# Servidor
var _udp: PacketPeerUDP
var _tcp: TCPServer
var _clients: Array[Dictionary] = []   # {"peer", "request", "file", "left", "pending", "time"}
var _manifest := {}

# Busca
var _query: PacketPeerUDP
var _found := {}                 # ip -> {"version", "name"}
var _job := 0                    # muda a cada busca ou cancelamento; o trabalho antigo percebe e para
var _bytes_done := 0
var _bytes_total := 1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # continua servindo e baixando com o jogo pausado
	_start_server()


func _process(_delta: float) -> void:
	_serve_queries()
	_serve_clients()
	_read_answers()


# ---------------------------------------------------------------- Servidor
func _start_server() -> void:
	if OS.has_feature("editor"):
		return
	_manifest = Boot.read_manifest(Boot.manifest_path)
	# Só oferece o que está rodando mesmo: cópia sem assinatura ou com .pck trocado não vira servidor.
	if _manifest.is_empty() or _manifest["version"] != Boot.version \
			or FileAccess.get_sha256(Boot.pck_path) != _manifest["pck"]["sha256"]:
		_manifest = {}
		return
	_tcp = TCPServer.new()
	_udp = PacketPeerUDP.new()
	# Se a porta estiver ocupada (outro jogo aberto neste PC), o outro já está servindo.
	if _tcp.listen(PORT) != OK or _udp.bind(PORT) != OK:
		_tcp.stop()
		_udp.close()
		_tcp = null
		_udp = null


func _serve_queries() -> void:
	if _udp == null:
		return
	while _udp.get_available_packet_count() > 0:
		var pkt := _udp.get_packet()
		if pkt.get_string_from_utf8() != MAGIC + "?":
			continue
		_udp.set_dest_address(_udp.get_packet_ip(), _udp.get_packet_port())
		_udp.put_packet(JSON.stringify({"game": MAGIC, "version": Boot.version, "name": Net.local_name}).to_utf8_buffer())


func _serve_clients() -> void:
	if _tcp == null:
		return
	while _tcp.is_connection_available():
		var peer := _tcp.take_connection()
		if _clients.size() < MAX_CLIENTS:
			_clients.append({"peer": peer, "request": "", "file": null, "left": 0,
				"pending": PackedByteArray(), "time": Time.get_ticks_msec()})
	for c in _clients.duplicate():
		if not _serve(c):
			_clients.erase(c)


## Avança um download. Devolve false quando acabou (a conexão fecha sozinha ao ser solta).
func _serve(c: Dictionary) -> bool:
	var peer: StreamPeerTCP = c["peer"]
	peer.poll()
	if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED or Time.get_ticks_msec() - c["time"] > TIMEOUT * 1000.0:
		return false
	if c["file"] == null:
		var n := mini(peer.get_available_bytes(), 256)
		if n > 0:
			c["request"] += (peer.get_data(n)[1] as PackedByteArray).get_string_from_ascii()
		if not c["request"].contains("\n"):
			return c["request"].length() < 256
		c["file"] = _open_requested(c["request"].get_slice("\n", 0))
		var size := NOT_FOUND
		if c["file"] != null:
			size = c["file"].get_length()
			c["left"] = size
		var head := PackedByteArray()
		head.resize(8)
		head.encode_s64(0, size)
		c["pending"] = head
		if c["file"] == null:
			peer.put_data(head)
			peer.disconnect_from_host()
			return false
	# No meio de uma partida manda menos por quadro para não travar quem está jogando.
	var budget := CHUNK if Net.game != null else CHUNK * 8
	while budget > 0:
		if c["pending"].is_empty():
			if c["left"] <= 0:
				peer.disconnect_from_host()
				return false
			c["pending"] = (c["file"] as FileAccess).get_buffer(mini(CHUNK, c["left"]))
			if c["pending"].is_empty():
				return false
			c["left"] -= c["pending"].size()
		var res := peer.put_partial_data(c["pending"])
		if res[0] != OK:
			return false
		if res[1] == 0:
			break
		c["pending"] = c["pending"].slice(res[1])
		c["time"] = Time.get_ticks_msec()
		budget -= res[1]
	return true


## Só entrega o manifesto, o jogo e as skins oficiais listadas no manifesto, nunca outro arquivo do PC.
func _open_requested(request: String) -> FileAccess:
	if request == MAGIC + " manifest":
		return FileAccess.open(Boot.manifest_path, FileAccess.READ)
	if request == MAGIC + " pck":
		return FileAccess.open(Boot.pck_path, FileAccess.READ)
	for s in _manifest["skins"]:
		if request == MAGIC + " skin " + s["name"]:
			return FileAccess.open(SkinLoader.skin_path(s["name"]), FileAccess.READ)
	return null


# ---------------------------------------------------------------- Quem procura
func is_busy() -> bool:
	return state == State.SEARCHING or state == State.DOWNLOADING


## Botão "Verificar atualizações". "extra_ip" é opcional, para quando a busca automática não acha.
func check(extra_ip := "") -> void:
	if is_busy() or state == State.READY:
		return
	if OS.has_feature("editor"):
		_set_state(State.IDLE, "A atualização pela rede só funciona no jogo exportado.")
		return
	extra_ip = extra_ip.strip_edges()
	if extra_ip != "" and not extra_ip.is_valid_ip_address():
		_set_state(State.IDLE, "Esse IP não é válido. Exemplo: 192.168.1.5")
		return
	_job += 1
	var job := _job
	_set_state(State.SEARCHING, "Procurando jogadores na rede...")
	await _search(job, extra_ip)
	if job != _job:
		return
	await _update_from_found(job)


func cancel() -> void:
	if is_busy():
		_job += 1
		_close_query()
		_set_state(State.IDLE, "Busca cancelada. O jogo continua na versão %s." % Boot.version)


## Fecha e abre de novo, já na versão baixada.
func reopen_game() -> void:
	Net.save_settings()
	Net.leave()
	OS.set_restart_on_exit(true)
	get_tree().quit()


func _set_state(s: State, text: String) -> void:
	state = s
	message = text
	changed.emit()


func _search(job: int, extra_ip: String) -> void:
	_found = {}
	_query = PacketPeerUDP.new()
	_query.bind(0)
	_query.set_broadcast_enabled(true)
	# Além do endereço geral, um por placa de rede: com VPN ou duas placas o geral sai só por uma.
	var targets := PackedStringArray(["255.255.255.255"])
	for ip in Net.local_ips():
		targets.append(ip.get_basename() + ".255")
	if extra_ip != "":
		targets.append(extra_ip)
	for i in 3:
		for t in targets:
			_query.set_dest_address(t, PORT)
			_query.put_packet((MAGIC + "?").to_utf8_buffer())
		await get_tree().create_timer(SEARCH_TIME / 3.0).timeout
		if job != _job:
			return
	_read_answers()
	_close_query()


func _close_query() -> void:
	if _query != null:
		_query.close()
		_query = null


func _read_answers() -> void:
	if _query == null:
		return
	while _query.get_available_packet_count() > 0:
		var data := Boot.parse_dict(_query.get_packet().get_string_from_utf8())
		var ip := _query.get_packet_ip()
		if data.get("game", "") == MAGIC and Boot.is_version(str(data.get("version", ""))) and _found.size() < 64:
			_found[ip] = {"version": str(data["version"]), "name": str(data.get("name", "?")).substr(0, 16)}


func _update_from_found(job: int) -> void:
	var newer: Array = _found.keys().filter(func(ip): return Boot.compare(_found[ip]["version"], Boot.version) > 0)
	if newer.is_empty():
		var mine := Net.local_ips()
		var others := _found.keys().filter(func(ip): return not mine.has(ip) and ip != "127.0.0.1").size()
		if others == 0:
			_set_state(State.IDLE, "Não achei ninguém com o jogo aberto na rede.")
		else:
			_set_state(State.IDLE, "Você já está na versão mais nova da rede (%s)." % Boot.version)
		return
	newer.sort_custom(func(a, b): return Boot.compare(_found[a]["version"], _found[b]["version"]) > 0)
	var problem := ""
	for ip in newer:
		var who: String = _found[ip]["name"]
		_bytes_done = 0
		progress = 0.0
		_set_state(State.DOWNLOADING, "Baixando a versão %s de %s..." % [_found[ip]["version"], who])
		var error: String = await _download_from(job, ip, newer)
		if job != _job:
			return
		if error == "":
			return
		push_warning("Atualização de %s (%s): %s" % [who, ip, error])
		if problem == "":
			problem = error
	_set_state(State.IDLE, problem + "\nNada mudou: o jogo continua na versão %s." % Boot.version)


## Baixa tudo de um jogador. Devolve "" se deu certo ou o motivo da falha.
func _download_from(job: int, ip: String, peers: Array) -> String:
	DirAccess.make_dir_recursive_absolute(Boot.DIR)
	var tmp_manifest := Boot.DIR + "/manifest.part"
	if not await _fetch(job, ip, "manifest", tmp_manifest, MAX_MANIFEST, ""):
		return "Não consegui baixar de %s. O jogo ainda está aberto lá?" % _found[ip]["name"]
	var info := Boot.read_manifest(tmp_manifest)
	if info.is_empty():
		return "A versão oferecida por %s não tem a assinatura do Farias League, então não instalei." % _found[ip]["name"]
	var ver: String = info["version"]
	if Boot.compare(ver, Boot.version) <= 0:
		return "%s não tem uma versão mais nova." % _found[ip]["name"]
	if info["engine"] != Boot.engine_id() or info["base"] != Boot.base:
		return "A versão %s mudou a base do jogo e precisa ser instalada pelo arquivo completo (zip ou .deb)." % ver

	var skins := []
	for s in info["skins"]:
		if FileAccess.get_sha256(SkinLoader.skin_path(s["name"])) != s["sha256"]:
			skins.append(s)
	_bytes_total = int(info["pck"]["size"])
	for s in skins:
		_bytes_total += int(s["size"])

	var dir := Boot.DIR.path_join(ver)
	DirAccess.make_dir_recursive_absolute(dir)
	var pck := dir.path_join(Boot.PCK_NAME)
	if FileAccess.get_sha256(pck) != info["pck"]["sha256"]:   # pode ter sobrado de uma tentativa anterior
		if not await _fetch(job, ip, "pck", pck + ".part", int(info["pck"]["size"]), info["pck"]["sha256"]):
			return "O download de %s falhou no meio." % _found[ip]["name"]
		if DirAccess.rename_absolute(pck + ".part", pck) != OK:
			return "Não consegui gravar a atualização no disco."

	# Skin que falta não impede de jogar: tenta com todos os que têm uma versão nova e avisa no fim.
	var missing := PackedStringArray()
	if not skins.is_empty():
		DirAccess.make_dir_recursive_absolute(Boot.SKINS_DIR)
	for s in skins:
		var path := Boot.SKINS_DIR.path_join(s["name"])
		var ok := false
		var before := _bytes_done
		for from in [ip] + peers.filter(func(p): return p != ip):
			_bytes_done = before
			ok = await _fetch(job, from, "skin " + s["name"], path + ".part", int(s["size"]), s["sha256"])
			if job != _job:
				return "cancelado"
			if ok:
				break
		if not ok or DirAccess.rename_absolute(path + ".part", path) != OK:
			missing.append(SkinLoader.display_name(s["name"]))

	if job != _job:
		return "cancelado"
	# Só agora a versão nova passa a valer, na próxima vez que o jogo abrir.
	if DirAccess.rename_absolute(tmp_manifest, dir.path_join(Boot.MANIFEST_NAME)) != OK \
			or not Boot.write_json(Boot.STATE_PATH, {"version": ver, "tries": 0}):
		return "Não consegui gravar a atualização no disco."
	new_version = ver
	progress = 1.0
	var text := "Versão %s pronta. Reabra o jogo para usar." % ver
	if not missing.is_empty():
		text += "\nNão consegui baixar: %s." % ", ".join(missing)
	_set_state(State.READY, text)
	return ""


## Baixa um arquivo para "path". Com "sha" vazio, "size" é o tamanho máximo; senão, o tamanho exato.
func _fetch(job: int, ip: String, what: String, path: String, size: int, sha: String) -> bool:
	var ok := await _fetch_to(job, ip, what, path, size, sha)
	if not ok:
		DirAccess.remove_absolute(path)
	return ok


func _fetch_to(job: int, ip: String, what: String, path: String, size: int, sha: String) -> bool:
	var peer := StreamPeerTCP.new()
	if peer.connect_to_host(ip, PORT) != OK:
		return false
	var file: FileAccess = null
	var hasher := HashingContext.new()
	hasher.start(HashingContext.HASH_SHA256)
	var asked := false
	var left := 0
	var last := Time.get_ticks_msec()
	while Time.get_ticks_msec() - last < TIMEOUT * 1000.0:
		peer.poll()
		var status := peer.get_status()
		if status == StreamPeerTCP.STATUS_ERROR:
			return false
		if status == StreamPeerTCP.STATUS_CONNECTED and not asked:
			peer.put_data((MAGIC + " " + what + "\n").to_ascii_buffer())
			asked = true
		if asked and file == null and peer.get_available_bytes() >= 8:
			left = peer.get_64()
			if left <= 0 or left > size or (sha != "" and left != size):
				return false
			file = FileAccess.open(path, FileAccess.WRITE)
			if file == null:
				return false
		if file != null:
			var n := mini(peer.get_available_bytes(), left)
			if n > 0:
				var data: PackedByteArray = peer.get_data(n)[1]
				if not file.store_buffer(data):   # disco cheio
					return false
				hasher.update(data)
				left -= n
				last = Time.get_ticks_msec()
				if sha != "":
					_bytes_done += n
					progress = clampf(float(_bytes_done) / _bytes_total, 0.0, 1.0)
					changed.emit()
			if left == 0:
				file.close()
				return sha == "" or hasher.finish().hex_encode() == sha
		if asked and status == StreamPeerTCP.STATUS_NONE:
			return false
		await get_tree().process_frame
		if job != _job:
			return false
	return false
