extends SceneTree
## Execute com --headless --audio-driver Dummy e perfil de teste.
## Confere o playback real, não só se o mesmo MP3 está carregado.

var checks := 0
var failed := 0
var net: Node
var settings: Node


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, reason: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		print("FALHA: ", reason)


func _enter_lobby() -> void:
	net.start_offline()
	net.mode = net.Mode.HOST
	net.players[1].version = root.get_node("Boot").version
	change_scene_to_file("res://scenes/lobby.tscn")
	await scene_changed


func _run() -> void:
	net = root.get_node("Net")
	settings = root.get_node("Settings")
	settings.menu_track = settings.DEFAULT_TRACK
	change_scene_to_file("res://scenes/menu.tscn")
	await scene_changed
	var player: AudioStreamPlayer = settings.get_node("MusicaMenu")
	_check(player.playing and player.bus == "Music", "início no menu")
	var original := player.get_stream_playback()
	player.seek(18.0)
	await create_timer(.12).timeout
	original = player.get_stream_playback()
	var before := player.get_playback_position()
	await _enter_lobby()
	await create_timer(.15).timeout
	_check(player.playing and player.get_stream_playback() == original, "menu → lobby sem reiniciar")
	var after := player.get_playback_position()
	print("Menu %.2f s → lobby %.2f s" % [before, after])
	_check(before >= 17.9 and after > before, "o tempo avançou no lobby")
	current_scene._open_garage()
	_check(current_scene._garage_panel.visible, "garagem aberta na sala")
	current_scene._close_garage()
	_check(player.get_stream_playback() == original, "garagem mantém a faixa")
	current_scene._leave()
	await scene_changed
	_check(player.get_stream_playback() == original and player.playing, "lobby → menu sem reiniciar")
	settings.menu_track = ""
	settings.menu_track_changed.emit()
	_check(not player.playing and player.stream == null, "desligar no menu")
	await _enter_lobby()
	_check(not player.playing, "desligada no lobby")
	current_scene._leave()
	await scene_changed
	settings.menu_track = settings.DEFAULT_TRACK
	settings.menu_track_changed.emit()
	_check(player.playing, "religar pelo menu")
	await _enter_lobby()
	net.host_start_game()
	await scene_changed
	_check(not player.playing and player.stream == null, "sem música de menu na partida")
	settings.menu_track_changed.emit()
	_check(not player.playing, "alterar preferência na pausa não toca na partida")
	net.back_to_lobby()
	await scene_changed
	_check(player.playing and player.stream != null, "partida → lobby com música")
	await create_timer(.8).timeout
	_check(is_equal_approx(player.volume_db, -10.0), "volume após a transição")
	current_scene._leave()
	await scene_changed
	settings.stop_menu_music()
	await create_timer(.2).timeout
	print("lobby_music_test: ", checks - failed, "/", checks)
	quit(1 if failed else 0)
