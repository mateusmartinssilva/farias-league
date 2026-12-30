extends Node
## Autoload "Settings": configurações do jogador (câmera, controles, áudio, vídeo).
## Ficam salvas em user://settings.cfg (o nome e a skin ficam no autoload Net).

signal changed
signal quality_changed
signal menu_track_changed

# Câmera (padrões do Rocket League)
var cam_fov := 110.0
var cam_distance := 270.0        # uu
var cam_height := 100.0          # uu
var cam_angle := -3.0            # graus
var cam_stiffness := 0.45
var cam_swivel := 2.5
var cam_transition := 1.2
var ball_cam_default := true
var cam_shake := true

# Controles
var mouse_sensitivity := 1.0
var stick_sensitivity := 1.0
var stick_deadzone := 0.12
var invert_look_y := false

# Áudio (0..1)
var volume_master := 0.8
var volume_effects := 1.0
var volume_engine := 0.7
var volume_music := 0.55
const DEFAULT_TRACK := "menu_01.mp3"
var menu_track := DEFAULT_TRACK

# O som pertence ao autoload para sobreviver à troca de cena entre menu e lobby.
var _menu_player := AudioStreamPlayer.new()
var _playing_track := ""
var _music_fade: Tween

# Vídeo
var fullscreen := false
var vsync := true
var quality := -1   # Quality.LOW, MEDIUM ou HIGH; -1 = ainda não escolhida (detecta pela placa de vídeo)
var adaptive_graphics := true:
	set(enabled):
		adaptive_graphics = enabled
		if is_node_ready():
			restore_graphics()
var _resolution_step := 0
var _sample_time := 0.0
var _sample_frames := 0
var _slow_frames := 0
var _fast_windows := 0

const DEFAULTS := {
	"cam_fov": 110.0, "cam_distance": 270.0, "cam_height": 100.0, "cam_angle": -3.0,
	"cam_stiffness": 0.45, "cam_swivel": 2.5, "cam_transition": 1.2, "ball_cam_default": true, "cam_shake": true,
	"mouse_sensitivity": 1.0, "stick_sensitivity": 1.0, "stick_deadzone": 0.12, "invert_look_y": false,
	"volume_master": 0.8, "volume_effects": 1.0, "volume_engine": 0.7, "volume_music": 0.55, "menu_track": DEFAULT_TRACK,
	"fullscreen": false, "vsync": true, "quality": -1, "adaptive_graphics": true,
}

const PATH := "user://settings.cfg"

## As telas são desenhadas para este tamanho e aumentam ou diminuem junto com a janela.
## (Fica aqui e não no project.godot para poder ir na atualização pela rede.)
const UI_SIZE := Vector2i(1600, 900)
const MIN_WINDOW := Vector2i(960, 540)


func _ready() -> void:
	_ensure_buses()
	_menu_player.name = "MusicaMenu"
	_menu_player.bus = "Music"
	add_child(_menu_player)
	_setup_window()
	load_settings()
	if quality < Quality.LOW or quality > Quality.HIGH:
		quality = Quality.detect()
	apply()
	_apply_quality(quality)
	get_tree().root.size_changed.connect(_apply_resolution)


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	for k in DEFAULTS:
		set(k, cfg.get_value("settings", k, DEFAULTS[k]))


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(PATH)   # mantém nome/skin gravados pelo Net
	for k in DEFAULTS:
		cfg.set_value("settings", k, get(k))
	cfg.save(PATH)


## Faixas empacotadas e músicas locais do jogador. Os nomes são relativos à
## pasta musicas, nunca vêm de outros participantes da sala.
func music_folder() -> String:
	var base := ProjectSettings.globalize_path("res://") if OS.has_feature("editor") else OS.get_executable_path().get_base_dir()
	return base.path_join("musicas")


func menu_tracks() -> Dictionary:
	var tracks := {DEFAULT_TRACK: "Main Menu Sound 1"}
	var folder := music_folder()
	if DirAccess.dir_exists_absolute(folder):
		for file in DirAccess.get_files_at(folder):
			if file.get_extension().to_lower() in ["mp3", "ogg"] and file != DEFAULT_TRACK:
				tracks[file] = file.get_basename().replace("_", " ")
	tracks[""] = "Desligada"
	return tracks


func selected_track() -> String:
	return menu_track if menu_tracks().has(menu_track) else DEFAULT_TRACK


func menu_stream(file: String) -> AudioStream:
	if file.is_empty():
		return null
	var stream: AudioStream
	if file == DEFAULT_TRACK:
		stream = load("res://assets/music/menu_01.mp3")
	elif file == file.get_file() and menu_tracks().has(file):
		var path := music_folder().path_join(file)
		if file.get_extension().to_lower() == "mp3":
			stream = AudioStreamMP3.load_from_file(path)
		else:
			stream = AudioStreamOggVorbis.load_from_file(path)
	if stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true
	elif stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	return stream


## Reutiliza a reprodução em andamento. Retorna false se a faixa escolhida falhou.
func play_menu_music() -> bool:
	var track := selected_track()
	if _menu_player.playing and _playing_track == track:
		return true
	stop_menu_music()
	if track.is_empty():
		return true
	var stream := menu_stream(track)
	var found := stream != null
	if not found:
		stream = menu_stream(DEFAULT_TRACK)
	if stream != null:
		_playing_track = track
		_menu_player.stream = stream
		_menu_player.volume_db = -34.0
		_menu_player.play()
		_music_fade = create_tween()
		_music_fade.tween_property(_menu_player, "volume_db", -10.0, .65)
	return found


func stop_menu_music() -> void:
	if _music_fade != null:
		_music_fade.kill()
		_music_fade = null
	_menu_player.stop()
	_menu_player.stream = null
	_playing_track = ""


func reset_camera() -> void:
	for k in ["cam_fov", "cam_distance", "cam_height", "cam_angle", "cam_stiffness", "cam_swivel", "cam_transition", "ball_cam_default", "cam_shake"]:
		set(k, DEFAULTS[k])
	apply()


## Aplica o que não é lido a cada quadro (volume, janela).
func apply() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume_master, 0.0001)))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Effects"), linear_to_db(maxf(volume_effects, 0.0001)))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Engine"), linear_to_db(maxf(volume_engine, 0.0001)))
	var music_bus := AudioServer.get_bus_index("Music")
	AudioServer.set_bus_mute(music_bus, volume_music <= 0.0)
	AudioServer.set_bus_volume_db(music_bus, linear_to_db(maxf(volume_music, 0.0001)))
	if not Engine.is_editor_hint() and DisplayServer.get_name() != "headless":
		var want := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != want and not (want == DisplayServer.WINDOW_MODE_WINDOWED and DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_MAXIMIZED):
			DisplayServer.window_set_mode(want)
		_fit_window.call_deferred()
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	changed.emit()


func _setup_window() -> void:
	var w := get_tree().root
	w.content_scale_size = UI_SIZE
	w.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS   # só a interface; o 3D segue na resolução da janela
	w.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	if DisplayServer.get_name() != "headless":
		w.min_size = MIN_WINDOW


## Se a janela (com a barra de título) não couber no monitor, diminui e centraliza.
func _fit_window() -> void:
	var w := get_tree().root
	if w.mode != Window.MODE_WINDOWED:
		return
	var free := DisplayServer.screen_get_usable_rect(w.current_screen)
	var room := free.size - (w.get_size_with_decorations() - w.size)
	if room.x <= 0 or room.y <= 0 or (w.size.x <= room.x and w.size.y <= room.y):
		return
	var border := w.position - w.get_position_with_decorations()
	w.size = Vector2i(Vector2(w.size) * minf(float(room.x) / w.size.x, float(room.y) / w.size.y))
	w.position = free.position + (room - w.size) / 2 + border


func set_quality(level: int) -> void:
	if level == quality and Quality.level == level and _resolution_step == 0:
		return
	quality = level
	_apply_quality(level)


## quality é a preferência salva. Quality.level é o nível efetivo neste PC.
func _apply_quality(level: int) -> void:
	Quality.level = level
	Quality.apply_viewport(get_tree().root)
	_reset_resolution()
	Quality.apply_shadow_atlas()
	quality_changed.emit()


func restore_graphics() -> void:
	if Quality.level != quality:
		_apply_quality(quality)
	else:
		_reset_resolution()


func _reset_resolution() -> void:
	_resolution_step = 0
	_sample_time = 0.0
	_sample_frames = 0
	_slow_frames = 0
	_fast_windows = 0
	_apply_resolution()


func _apply_resolution() -> void:
	var window := get_tree().root
	var scale: float = Quality.match_scale(window.size, _resolution_step) if adaptive_graphics else Quality.value("scale")
	if not is_equal_approx(window.scaling_3d_scale, scale):
		window.scaling_3d_scale = scale


## Avalia janelas de dois segundos. Um pico de carregamento isolado não deve
## reduzir a qualidade. Durante a partida só a resolução pode voltar a subir,
## após 12 s de folga, para evitar reativar sombras pesadas a cada lance.
func sample_match_frame(delta: float) -> void:
	if not adaptive_graphics:
		return
	_sample_time += minf(delta, 0.05)
	_sample_frames += 1
	if delta > 0.025:
		_slow_frames += 1
	if _sample_time < 2.0:
		return
	var fps := _sample_frames / _sample_time
	var struggling := fps < 48.0 or _slow_frames >= _sample_frames * 0.10
	_sample_frames = 0
	_sample_time = 0.0
	_slow_frames = 0
	_fast_windows = _fast_windows + 1 if not struggling and fps >= 58.0 else 0
	if struggling and Quality.level > Quality.LOW:
		_apply_quality(Quality.level - 1)
		return
	if struggling and _resolution_step < 2:
		_resolution_step += 1
	elif _fast_windows >= 6 and _resolution_step > 0:
		_resolution_step -= 1
		_fast_windows = 0
	else:
		return
	_apply_resolution()


func _ensure_buses() -> void:
	for bus_name in ["Effects", "Engine", "Music"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			AudioServer.add_bus()
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")
