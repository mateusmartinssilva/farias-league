extends SceneTree
## Duas SceneMultiplayer com o protocolo real do lobby e transporte local em memória.
## Não abre portas nem toca no servidor da rede.
class Link extends MultiplayerPeerExtension:
	var id := 0
	var target := 0
	var remote: Link
	var queue: Array[PackedByteArray] = []
	var channel := 0
	var mode := MultiplayerPeer.TRANSFER_MODE_RELIABLE

	func _get_available_packet_count() -> int: return queue.size()
	func _get_max_packet_size() -> int: return 65535
	func _get_packet_script() -> PackedByteArray: return queue.pop_front()
	func _put_packet_script(data: PackedByteArray) -> Error:
		if target == 0 or target == remote.id:
			remote.queue.append(data.duplicate())
		return OK
	func _get_packet_channel() -> int: return 0
	func _get_packet_mode() -> MultiplayerPeer.TransferMode: return MultiplayerPeer.TRANSFER_MODE_RELIABLE
	func _set_transfer_channel(v: int) -> void: channel = v
	func _get_transfer_channel() -> int: return channel
	func _set_transfer_mode(v: MultiplayerPeer.TransferMode) -> void: mode = v
	func _get_transfer_mode() -> MultiplayerPeer.TransferMode: return mode
	func _set_target_peer(v: int) -> void: target = v
	func _get_packet_peer() -> int: return remote.id
	func _is_server() -> bool: return id == 1
	func _poll() -> void: pass
	func _close() -> void: pass
	func _disconnect_peer(_peer: int, _force: bool) -> void: pass
	func _get_unique_id() -> int: return id
	func _set_refuse_new_connections(_v: bool) -> void: pass
	func _is_refusing_new_connections() -> bool: return false
	func _is_server_relay_supported() -> bool: return false
	func _get_connection_status() -> MultiplayerPeer.ConnectionStatus: return MultiplayerPeer.CONNECTION_CONNECTED


func _initialize() -> void:
	_run.call_deferred()


func _branch(label: String) -> Node:
	var n := Node.new()
	n.name = label
	root.add_child(n)
	set_multiplayer(MultiplayerAPI.create_default_interface(), n.get_path())
	var net = load("res://scripts/net.gd").new()
	net.name = "Net"
	n.add_child(net)
	return net


func _run() -> void:
	var host = _branch("Host")
	var client = _branch("Client")
	var a := Link.new()
	var b := Link.new()
	a.remote = b
	b.remote = a
	a.id = 1
	b.id = 24
	host.mode = host.Mode.HOST
	host.players = {1: {"name": "Host", "version": "1.4.15", "car": -1, "boost": 0, "team": 0, "skin": "octane.glb"}}
	host.local_ball = "robot"
	host.multiplayer.multiplayer_peer = a
	client.mode = client.Mode.CLIENT
	client.local_name = "Rafael"
	client.local_ball = "trionda"
	client.multiplayer.multiplayer_peer = b
	a.peer_connected.emit(b.id)
	b.peer_connected.emit(a.id)
	var stage := 0
	for f in 100:
		await process_frame
		if stage == 0 and client.garage_available():
			client.request_garage(true)
			stage = 1
		elif stage == 1 and client.in_garage(b.id) and host.in_garage(b.id):
			host.host_start_game()
			if host._match_started:
				break
			client.request_garage(false, "Lucas", "cj_tronco.glb", 1)
			stage = 2
		elif stage == 2 and not client.in_garage(b.id) and not host.in_garage(b.id):
			if host.players[b.id].name == "Lucas" and client.players[b.id].skin == "cj_tronco.glb" and host.players[b.id].boost == 1 and host.local_ball == "robot" and client.local_ball == "trionda" and not host.players[b.id].has("ball"):
				stage = 3
			break
	host.leave()
	client.leave()
	a.remote = null
	b.remote = null
	print("garage_rpc_test: ", stage, "/3")
	quit(0 if stage == 3 else 1)
