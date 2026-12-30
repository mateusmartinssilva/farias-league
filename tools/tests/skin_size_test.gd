extends SceneTree
## Mede cada skin já encaixada no carro: altura do teto, comprimento e largura,
## comparando com a hitbox (para ver se o carro parece "rebaixado").
## godot --headless --path . --script res://tools/tests/skin_size_test.gd

func _init() -> void:
	var hb_top := RL.HITBOX_OFFSET.y + RL.HITBOX_SIZE.y * 0.5
	print("hitbox: comprimento %.3f largura %.3f altura %.3f, topo %.3f m acima do chão, fundo %.3f" % [
		RL.HITBOX_SIZE.z, RL.HITBOX_SIZE.x, RL.HITBOX_SIZE.y, hb_top + RL.CAR_SPAWN_REST_Z,
		RL.HITBOX_OFFSET.y - RL.HITBOX_SIZE.y * 0.5 + RL.CAR_SPAWN_REST_Z])
	for f in SkinLoader.list_skins():
		var pivot := SkinLoader.load_skin(f, Color.BLUE)
		if pivot == null:
			continue
		root.add_child(pivot)
		var a := SkinLoader._model_aabb(pivot, Transform3D.IDENTITY)
		print("%-16s comprimento %.3f largura %.3f altura %.3f  teto %.3f m acima do chão" % [
			f, a.size.z, a.size.x, a.size.y, a.end.y + RL.CAR_SPAWN_REST_Z])
	quit()
