extends Node
## Autoload "Boot": tem que ser o PRIMEIRO da lista. Roda antes de qualquer outro script do jogo
## e, se houver uma atualização baixada pela rede (ver updater.gd), carrega o .pck dela por cima
## do jogo instalado. O jogo instalado nunca é alterado: se a atualização estiver corrompida ou
## não abrir, o jogo volta sozinho para a versão instalada.
##
## Regras para mexer aqui:
## - Não use nenhuma outra classe do projeto neste arquivo. Ela ficaria carregada na versão antiga.
## - Este arquivo e o project.godot formam a "base", que a atualização pela rede não consegue trocar.
##   Se um dos dois mudar, a versão nova precisa ser instalada de novo (zip ou .deb), e o jogo
##   avisa isso para quem procurar atualizações.

const DIR := "user://updates"
const STATE_PATH := DIR + "/current.json"
const SKINS_DIR := DIR + "/skins"
const PCK_NAME := "game.pck"
const MANIFEST_NAME := "atualizacao.json"
const MAX_TRIES := 3   # vezes que a atualização pode abrir sem chegar ao menu antes de ser descartada

## Só vale atualização assinada com a chave privada que faz par com esta.
const PUBLIC_KEY := "-----BEGIN PUBLIC KEY-----
MIIBojANBgkqhkiG9w0BAQEFAAOCAY8AMIIBigKCAYEAlAomaEAXdQ/lTL4BY2S5
EMQyRaFfgYDPoPcAlxbyl0U26tgwZ8CBatoLN7TncvCRgRNMWpdgS0lJrFYkgScU
9D8UjkTpieUGk9e4BrA0KX6Klm7IRp7VTMOGScQF/9t+7z01fbcxs9FFy9EqmrKf
Nt2+NZAQyAooleN4Ny3zdwhI+u3gakwpRG50Bv4SiQByH+UanSjkP4Wd/fYEEthO
hymo6WHrQRB7zoeQJVnp2TWJmVRXjImjU25DWuXN5Of99S5i2g8L2Ckm4b8fzYm8
ohltNDP1xjJKApUduzxhbyfd/bg+wYKRY+t6ylfhva6lRVNHeYfdJ1k8zKuSCv9K
qLl29NwcypJay/NoGk3iK1zERMKHGk1woOGHMJ5bOFS8dmk+FxsnN+rreTFo4i80
6QLiUbSnpTcIH+8rCtKhO5xxq0jOrN9EV3R94bTla57aFJOYBOCEHkPY9Q0VS46M
fbbjsyly6ExA9OhBq8107EJz9yT8rQylHbNSy3X+UIKHAgMBAAE=
-----END PUBLIC KEY-----"

var installed_version := ""   # a que veio no zip ou no .deb
var version := ""             # a que está rodando
var base := ""                # identifica project.godot + boot.gd do jogo instalado
var pck_path := ""            # .pck que está rodando
var manifest_path := ""       # manifesto assinado desse .pck
var notice := ""              # aviso para o menu mostrar


func _init() -> void:
	installed_version = read_version()
	version = installed_version
	if OS.has_feature("editor"):
		return
	base = base_id()
	var exe := OS.get_executable_path()
	pck_path = exe.get_basename() + ".pck"
	manifest_path = exe.get_base_dir().path_join(MANIFEST_NAME)
	_mount_update()


func _mount_update() -> void:
	var state := read_json(STATE_PATH)
	if state.is_empty():
		return
	var wanted := str(state.get("version", ""))
	if not is_version(wanted) or compare(wanted, installed_version) <= 0:
		discard_update()   # instalaram uma versão igual ou mais nova por cima
		return
	var dir := DIR.path_join(wanted)
	var tries := int(state.get("tries", 0))
	if tries >= MAX_TRIES:
		_give_up("A atualização %s não abriu direito, então voltei para a versão %s." % [wanted, installed_version])
		return
	var info := read_manifest(dir.path_join(MANIFEST_NAME))
	var pck := dir.path_join(PCK_NAME)
	if info.is_empty() or info["version"] != wanted or info["base"] != base \
			or info["engine"] != engine_id() or FileAccess.get_sha256(pck) != info["pck"]["sha256"]:
		_give_up("A atualização %s estava com defeito, então voltei para a versão %s." % [wanted, installed_version])
		return
	# Sem conseguir contar as tentativas não haveria como desistir de uma versão que trava.
	if not write_json(STATE_PATH, {"version": wanted, "tries": tries + 1}):
		return
	if not ProjectSettings.load_resource_pack(pck, true):
		_give_up("Não consegui abrir a atualização %s, então voltei para a versão %s." % [wanted, installed_version])
		return
	version = wanted
	pck_path = pck
	manifest_path = dir.path_join(MANIFEST_NAME)
	_remove_old_versions(wanted)


func _give_up(message: String) -> void:
	notice = message
	push_warning(message)
	discard_update()


## O menu chama quando abriu direito: a atualização está aprovada neste PC.
func confirm_update() -> void:
	var state := read_json(STATE_PATH)
	if version != installed_version and state.get("version", "") == version and int(state.get("tries", 0)) != 0:
		write_json(STATE_PATH, {"version": version, "tries": 0})


# ---------------------------------------------------------------- Versão e assinatura
static func read_version() -> String:
	return str(read_json("res://version.json").get("version", "0.0.0"))


static func base_id() -> String:
	return (FileAccess.get_sha256("res://project.binary") + FileAccess.get_sha256("res://scripts/boot.gdc")).sha256_text()


static func engine_id() -> String:
	return str(Engine.get_version_info()["string"])


## "1.10.2" -> true. Também garante que a versão pode virar nome de pasta sem risco.
static func is_version(text: String) -> bool:
	var parts := text.split(".")
	if parts.size() != 3:
		return false
	for p in parts:
		if p.is_empty() or p.length() > 5:
			return false
		for c in p:
			if c < "0" or c > "9":
				return false
	return true


## Maior que zero se "a" for mais nova que "b".
static func compare(a: String, b: String) -> int:
	var pa := a.split(".")
	var pb := b.split(".")
	for i in 3:
		var d := int(pa[i] if i < pa.size() else "0") - int(pb[i] if i < pb.size() else "0")
		if d != 0:
			return d
	return 0


static func read_manifest(path: String) -> Dictionary:
	return parse_manifest(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}


## Confere a assinatura e o formato. Devolve {} se qualquer coisa estiver errada.
## Conteúdo: {"version", "engine", "base", "pck": {"size", "sha256"}, "skins": [{"name", "size", "sha256"}]}
static func parse_manifest(text: String) -> Dictionary:
	var envelope := parse_dict(text)
	var payload = envelope.get("payload")
	var signature = envelope.get("signature")
	if not (payload is String and signature is String):
		return {}
	var key := CryptoKey.new()
	if key.load_from_string(PUBLIC_KEY, true) != OK:
		return {}
	var raw := Marshalls.base64_to_raw(signature)
	if raw.is_empty() or not Crypto.new().verify(HashingContext.HASH_SHA256, (payload as String).sha256_buffer(), raw, key):
		return {}
	var info := parse_dict(payload)
	if not is_version(str(info.get("version", ""))) or not info.has_all(["engine", "base", "skins"]) \
			or not _is_file_entry(info.get("pck")) or not info["skins"] is Array:
		return {}
	for s in info["skins"]:
		if not _is_file_entry(s) or not str(s.get("name", "")).is_valid_filename():
			return {}
	return info


static func _is_file_entry(e: Variant) -> bool:
	return e is Dictionary and e.get("size") is float and e["size"] > 0 and e.get("sha256") is String


# ---------------------------------------------------------------- Arquivos
static func parse_dict(text: String) -> Dictionary:
	var json := JSON.new()
	return json.data if json.parse(text) == OK and json.data is Dictionary else {}


static func read_json(path: String) -> Dictionary:
	return parse_dict(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}


## Grava num arquivo temporário e troca de uma vez: faltar luz no meio não deixa arquivo pela metade.
static func write_json(path: String, data: Dictionary) -> bool:
	var f := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if f == null:
		return false
	var ok := f.store_string(JSON.stringify(data))
	f.close()
	return ok and DirAccess.rename_absolute(path + ".tmp", path) == OK


static func discard_update() -> void:
	DirAccess.remove_absolute(STATE_PATH)
	_remove_old_versions("")
	_remove_dir(SKINS_DIR)


static func _remove_old_versions(keep: String) -> void:
	for d in DirAccess.get_directories_at(DIR):
		if d != keep and is_version(d):
			_remove_dir(DIR.path_join(d))


static func _remove_dir(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for f in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(f))
	DirAccess.remove_absolute(path)
