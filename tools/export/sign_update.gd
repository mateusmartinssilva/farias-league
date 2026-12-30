extends SceneTree
## Assina o .pck exportado e grava o "atualizacao.json" que vai ao lado do executável. Sem esse
## arquivo o jogo funciona, mas não oferece a própria versão para os outros na rede.
##
## godot --headless --path . --script res://tools/export/sign_update.gd -- <arquivo.pck> <chave.key> <atualizacao.json>

const BootScript := preload("res://scripts/boot.gd")


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3:
		_fail("Uso: sign_update.gd -- <arquivo.pck> <chave.key> <atualizacao.json>")
		return
	var key := CryptoKey.new()
	if key.load(args[1]) != OK or key.is_public_only():
		_fail("Não consegui ler a chave privada: " + args[1])
		return
	var skins := []
	var dir := ProjectSettings.globalize_path("res://skins")
	for f in DirAccess.get_files_at(dir):
		if f.get_extension().to_lower() in ["glb", "gltf", "cfg", "bin", "png", "jpg", "jpeg", "webp"]:
			skins.append(_entry(dir.path_join(f), f))
	# Versão e base saem de dentro do próprio .pck, para nunca divergir do que foi exportado.
	if not ProjectSettings.load_resource_pack(args[0], true) or not FileAccess.file_exists("res://scripts/boot.gdc"):
		_fail("Não consegui abrir o .pck: " + args[0])
		return
	var payload := JSON.stringify({
		"version": BootScript.read_version(),
		"engine": BootScript.engine_id(),
		"base": BootScript.base_id(),
		"pck": _entry(args[0]),
		"skins": skins,
	})
	var signature := Crypto.new().sign(HashingContext.HASH_SHA256, payload.sha256_buffer(), key)
	var text := JSON.stringify({"payload": payload, "signature": Marshalls.raw_to_base64(signature)})
	if BootScript.parse_manifest(text).is_empty():
		_fail("A assinatura não confere com a PUBLIC_KEY de scripts/boot.gd. Essa é a chave certa?")
		return
	var out := FileAccess.open(args[2], FileAccess.WRITE)
	if out == null or not out.store_string(text):
		_fail("Não consegui gravar " + args[2])
		return
	out.close()
	print("Assinado: versão ", BootScript.read_version())
	quit()


func _entry(path: String, file_name := "") -> Dictionary:
	var e := {"size": FileAccess.get_size(path), "sha256": FileAccess.get_sha256(path)}
	if file_name != "":
		e["name"] = file_name
	return e


func _fail(text: String) -> void:
	printerr(text)
	quit(1)
