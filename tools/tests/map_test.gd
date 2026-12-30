extends SceneTree
## Mapas: ids da rede, troca pelo host e componentes específicos de cada cenário, sem
## nada dentro do campo (quem está dentro da arena não pode esbarrar os olhos em cenário).
##   godot --headless --path . --script res://tools/tests/map_test.gd


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# load() e não o nome da classe: com --script os autoloads só existem depois do _initialize
	var maps: GDScript = load("res://scripts/maps.gd")
	var net := root.get_node("Net")
	var fails := []   # lista: a função abaixo só consegue mudar o que recebe por referência
	var check := func(ok: bool, what: String) -> void:
		if not ok:
			fails.append(what)
			print("FALHA: ", what)
	check.call(maps.valid("nao_existe") == maps.FARIAS, "id desconhecido vira o mapa padrão")
	var id: String = maps.FARIAS
	for i in maps.LIST.size():
		id = maps.next(id, 1)
	check.call(id == maps.FARIAS, "a volta completa termina no mesmo mapa")
	var before: String = net.map
	net.host_set_map(maps.CHAMPIONS)
	check.call(net.map == before, "quem não é host não troca o mapa")
	for m in maps.LIST:
		var stadium: Node3D = maps.create_stadium(m)
		root.add_child(stadium)
		if m == maps.DISTRICT:
			check.call(stadium._boards.is_empty() and stadium._crowd_size == 0, "Distrito sem arquibancadas")
			check.call(stadium._fire._count == 16, "16 focos nas fachadas")
			var surface := ShaderMaterial.new()
			maps.apply_arena(m, surface)
			check.call(surface.get_shader_parameter("wear") != null, "asfalto")
			var world := Environment.new()
			maps.apply_sky(m, world)
			check.call(world.sky != null and world.fog_enabled, "céu e névoa")
			var original := Quality.level
			for level in [Quality.LOW, Quality.MEDIUM, Quality.HIGH, original]:
				Quality.level = level
				stadium._apply_quality()
				check.call(stadium._fire._batches.size() == 3, "fumaça, chamas e faíscas")
				stadium.set_board(2, 3, "1:12")
			maps.apply_arena(maps.FARIAS, surface)
			check.call(surface.shader.resource_path.ends_with("/arena.gdshader"), "restaura o gramado")
			for clip in ["contramao", "incendio"]:
				var stream := load("res://assets/maps/district/" + clip + ".ogg") as AudioStreamOggVorbis
				check.call(stream != null and stream.get_length() > 20 and stream.loop, clip)
			stadium.free()
			continue
		check.call(stadium._boards.size() == 2, m + ": dois telões")
		var total := 0
		for section in stadium._sections:
			total += section.instance_count
		check.call(total > 1000 and total == stadium._crowd_size, m + ": torcida")
		var original := Quality.level
		for level in [Quality.LOW, Quality.MEDIUM, Quality.HIGH, original]:
			Quality.level = level
			stadium._apply_quality()
			var count := 0
			for section in stadium._sections:
				count += section.visible_instance_count
			check.call(count == int(total * float(Quality.value("crowd"))), m + ": lugares por qualidade")
		if m == maps.CHAMPIONS:
			# Lugares lidos do arquivo: sem placa de vídeo (--headless) a MultiMesh não os guarda
			var cm: Array = (load("res://assets/maps/champions_crowd.json") as JSON).data
			for i in range(0, cm.size(), 3):
				if absf(cm[i]) < RL.ARENA_HALF_X * 100.0 and absf(cm[i + 2]) < RL.ARENA_HALF_Z * 100.0:
					check.call(false, m + ": torcedor dentro do campo")
					break
			var checked := 0
			for mi in stadium.find_children("*", "MeshInstance3D", true, false):
				for v: Vector3 in (mi as MeshInstance3D).mesh.get_faces():
					checked += 1
					if v.y > 0.0 and ArenaSDF.dist(v) > 0.05:
						check.call(false, "%s: peça %s dentro da arena em %s" % [m, mi.name, v])
						break
			check.call(checked > 100_000, m + ": a malha do estádio não foi lida")
		print(m, ": torcida=", total)
		stadium.free()
	print("map_test: ", "OK" if fails.is_empty() else "%d FALHAS" % fails.size())
	quit(0 if fails.is_empty() else 1)
