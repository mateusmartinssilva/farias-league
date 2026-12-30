extends SceneTree
## godot --headless --path . --script res://tools/tests/skin_cache_test.gd
## Compara os índices lidos com a simplificação original, sem abrir uma janela.

var levels := 0
var failures := 0


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FALHA: ", label)


func _init() -> void:
	for file in SkinLoader.list_skins():
		if file.get_extension().to_lower() != "glb":
			continue
		var path := SkinLoader.skin_path(file)
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		if doc.append_from_file(path, state) != OK:
			_check(false, file)
			continue
		var model := doc.generate_scene(state) as Node3D
		var key := SkinLoader._lod_key(path, state)
		var skin := SkinLoader.load_skin(file, Color.BLUE)
		_check(skin != null, file)
		if file == "mate.glb":
			var player := SkinLoader.find_animation(skin)
			_check(player != null and player.has_animation("Idle") and player.has_animation("Drive")
					and player.has_animation("Jump"), "animações do Mate")
		else:
			var parts: Array[MeshInstance3D] = []
			for part in model.find_children("*", "MeshInstance3D", true, false):
				if part.skin == null and part.mesh is ArrayMesh and part.mesh.get_blend_shape_count() == 0:
					parts.append(part)
			if not parts.is_empty() and not key.is_empty():
				_compare(parts, key, file)
			if file == "maquina_misterio.glb":
				_corruption(model, parts)
		skin.free()
		model.free()
	_check(levels > 0, "nenhum nível conferido")
	print("skin_cache_test: %d níveis, %d falhas" % [levels, failures])
	quit(0 if failures == 0 else 1)


func _compare(parts: Array[MeshInstance3D], key: String, file: String) -> void:
	var cached := SkinLoader._read_lods(key, parts)
	var surface := 0
	for part in parts:
		var mesh := part.mesh as ArrayMesh
		var original := ImporterMesh.new()
		var restored := ImporterMesh.new()
		for i in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(i)
			var mode := mesh.surface_get_primitive_type(i)
			var flags := mesh.surface_get_format(i) & SkinLoader.CUSTOM_FORMAT_MASK
			original.add_surface(mode, arrays, [], {}, null, "", flags)
			restored.add_surface(mode, arrays, [], {} if cached.is_empty() else cached[surface], null, "", flags)
			surface += 1
		original.generate_lods(60.0, 25.0, [])
		for i in original.get_surface_count():
			var count := original.get_surface_lod_count(i)
			if count != restored.get_surface_lod_count(i):
				_check(false, "quantidade de níveis de " + file)
				continue
			for j in count:
				levels += 1
				_check(original.get_surface_lod_indices(i, j) == restored.get_surface_lod_indices(i, j)
						and original.get_surface_lod_size(i, j) == restored.get_surface_lod_size(i, j), file)


func _corruption(model: Node3D, parts: Array[MeshInstance3D]) -> void:
	# Crie uma entrada descartável para não alterar o cache real da skin.
	var key := ("teste-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]).sha256_text()
	var path := SkinLoader.LOD_DIR.path_join(key + ".lod")
	var damaged := FileAccess.open(path, FileAccess.WRITE)
	if damaged == null:
		_check(false, "não foi possível criar a entrada de teste")
		return
	damaged.store_buffer("conteúdo inválido para testar a recuperação".to_utf8_buffer())
	damaged.close()
	_check(SkinLoader._read_lods(key, parts).is_empty(), "recusa cache adulterado")
	SkinLoader._add_lods(model, key)
	_check(not SkinLoader._read_lods(key, parts).is_empty(), "reconstrói cache adulterado")
	DirAccess.remove_absolute(path)
