class_name SkinLoader
## Carrega skins (.glb) da pasta "skins" em tempo de execução e encaixa na hitbox Octane.
##
## No editor a pasta é res://skins. No jogo exportado é a pasta "skins" ao lado do .exe.
## Convenção esperada do modelo: frente para -Z, cima para +Y (padrão glTF exportado do Blender
## com o carro de frente para +Y no Blender). O encaixe escala pelo comprimento da hitbox,
## centraliza na largura e apoia a parte de baixo no chão.

const DEFAULT_SKIN := "octane.glb"
const Wick := preload("res://scripts/wick_motion.gd")


static func skins_dir() -> String:
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://skins")
	return OS.get_executable_path().get_base_dir().path_join("skins")


## Skins oficiais que chegaram numa atualização pela rede ficam em outra pasta e têm preferência,
## porque a pasta do jogo pode ser só de leitura (no Linux ele é instalado em /opt).
static func skin_path(file_name: String) -> String:
	var updated := Boot.SKINS_DIR.path_join(file_name)
	return updated if FileAccess.file_exists(updated) else skins_dir().path_join(file_name)


static func list_skins() -> PackedStringArray:
	var out := PackedStringArray()
	for dir in [skins_dir(), Boot.SKINS_DIR]:
		if not DirAccess.dir_exists_absolute(dir):
			continue
		for f in DirAccess.get_files_at(dir):
			var lower := f.to_lower()
			if (lower.ends_with(".glb") or lower.ends_with(".gltf")) and not out.has(f):
				out.append(f)
	out.sort()
	return out


## Nome para mostrar na tela: "corsa_wind.glb" vira "Corsa Wind", "c4.glb" vira "C4".
static func display_name(file_name: String) -> String:
	match file_name.to_lower():
		"buzz_rc.glb": return "Buzz no RC"
		"woody_rex.glb": return "Woody no Rex"
		"john_wick.glb": return "John Wick"
		"shrek_vespa.glb": return "Shrek na Vespa"
		"goku_nuvem.glb": return "Goku na Nuvem"
		"knuckles_kart.glb": return "Knuckles Kart"
		"cj_tronco.glb": return "CJ no Tronco"
		"leon_banana.glb": return "Leon na Banana"
	var words := PackedStringArray()
	for wd in file_name.get_basename().replace("-", "_").split("_", false):
		words.append(wd.substr(0, 1).to_upper() + wd.substr(1))
	return " ".join(words)


## Devolve um Node3D já escalado/alinhado com a hitbox (origem = centro de massa do carro).
static func load_skin(file_name: String, team_color: Color) -> Node3D:
	var path := skin_path(file_name)
	var model := _load_model(path)
	if model == null:
		return null
	var pivot := Wick.new() if file_name.to_lower() == "john_wick.glb" else Node3D.new()
	pivot.name = "Skin"
	var holder := Node3D.new()   # recebe rotação, escala e posição de encaixe
	holder.add_child(model)
	pivot.add_child(holder)
	_apply_options(holder, model, path)
	_fit(pivot, holder, file_name)
	apply_team_color(model, team_color)
	if pivot is Wick:
		(pivot as Wick).setup()
	var anim := find_animation(pivot)
	if anim != null and anim.has_animation("Idle"):
		anim.play("Idle")
	return pivot


## Lê o .glb uma vez só e guarda (carros iguais dividem a mesma malha e textura na memória).
## Se o arquivo mudar, lê de novo.
static var _cache := {}   # caminho -> {"time": int, "size": int, "scene": PackedScene}


static func _load_model(path: String) -> Node3D:
	var time := FileAccess.get_modified_time(path)
	var size := FileAccess.get_size(path)
	if _cache.has(path) and _cache[path]["time"] == time and _cache[path]["size"] == size:
		return (_cache[path]["scene"] as PackedScene).instantiate() as Node3D
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(path, state)
	if err != OK:
		push_warning("Não consegui carregar a skin %s (erro %d)" % [path, err])
		return null
	var model := doc.generate_scene(state) as Node3D
	if model == null:
		return null
	_add_lods(model, _lod_key(path, state))
	var anim := find_animation(model)
	if anim != null:
		for clip in ["Idle", "Drive"]:
			if anim.has_animation(clip):
				anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	var scene := PackedScene.new()
	if scene.pack(model) == OK:
		_cache[path] = {"time": time, "size": size, "scene": scene}
	return model


## Cria versões simplificadas das malhas. A Godot escolhe a versão pelo tamanho do carro na
## tela, e a qualidade gráfica diz quanto pode simplificar (Quality "lod"). Os modelos da pasta
## assets já ganham isso na importação; os .glb carregados com o jogo aberto, não.
const CUSTOM_FORMAT_MASK := 0xFFF << Mesh.ARRAY_FORMAT_CUSTOM_BASE   # formato dos canais extras do .glb


## Só guardamos limiares e índices de triângulos calculados neste PC. O GLB
## continua fornecendo vértices, materiais, rodas e animações a cada abertura.
## Nunca carregue cenas, recursos ou scripts vindos do cache.
const LOD_DIR := "user://skin_lods"
const LOD_FORMAT := "v1:60:25"
const LOD_MAX_FILE := 16 * 1024 * 1024
const LOD_MAX_TOTAL := 64 * 1024 * 1024
const LOD_MAX_ENTRIES := 48


static func _lod_key(path: String, state: GLTFState) -> String:
	if path.get_extension().to_lower() != "glb":
		return ""
	for buffer in state.json.get("buffers", []):
		if buffer.has("uri"):   # outra fonte de geometria fora do GLB
			return ""
	var sha := FileAccess.get_sha256(path)
	var engine := Engine.get_version_info()
	return (LOD_FORMAT + engine.string + engine.hash + sha).sha256_text() if not sha.is_empty() else ""


static func _add_lods(model: Node3D, key: String) -> void:
	var parts: Array[MeshInstance3D] = []
	var nodes := model.find_children("*", "MeshInstance3D", true, false)
	if model is MeshInstance3D:
		nodes.push_front(model)
	for node in nodes:
		var part := node as MeshInstance3D
		if part.mesh is ArrayMesh and part.mesh.get_blend_shape_count() == 0 and part.skin == null:
			parts.append(part)
	if parts.is_empty():
		return
	var cached := _read_lods(key, parts)
	var data := StreamPeerBuffer.new()
	var surface := 0
	for part in parts:
		var src := part.mesh as ArrayMesh
		var im := ImporterMesh.new()
		for i in src.get_surface_count():
			var levels: Dictionary = {} if cached.is_empty() else cached[surface]
			im.add_surface(src.surface_get_primitive_type(i), src.surface_get_arrays(i), [], levels,
				src.surface_get_material(i), src.surface_get_name(i), src.surface_get_format(i) & CUSTOM_FORMAT_MASK)
			surface += 1
		if cached.is_empty():
			im.generate_lods(60.0, 25.0, [])
			if not key.is_empty() and not _encode_lods(im, data):
				key = ""
		var out := im.get_mesh()
		if out != null and out.get_surface_count() == src.get_surface_count():
			out.resource_name = src.resource_name
			part.mesh = out
	if cached.is_empty() and not key.is_empty() and data.get_size() > surface * 4:
		_write_lods(key, data.data_array)


static func _encode_lods(mesh: ImporterMesh, data: StreamPeerBuffer) -> bool:
	for i in mesh.get_surface_count():
		data.put_u32(mesh.get_surface_lod_count(i))
		for j in mesh.get_surface_lod_count(i):
			var indices := mesh.get_surface_lod_indices(i, j)
			if data.get_size() + 8 + indices.size() * 4 > LOD_MAX_FILE - 32:
				return false
			data.put_float(mesh.get_surface_lod_size(i, j))
			data.put_u32(indices.size())
			data.put_data(indices.to_byte_array())
	return true


static func _checksum(key: String, data: PackedByteArray) -> PackedByteArray:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(key.to_ascii_buffer())
	hash.update(data)
	return hash.finish()


## Uma entrada inválida descarta o conjunto inteiro antes de alterar qualquer malha.
static func _read_lods(key: String, parts: Array[MeshInstance3D]) -> Array[Dictionary]:
	if key.is_empty():
		return []
	var file := FileAccess.open(LOD_DIR.path_join(key + ".lod"), FileAccess.READ)
	if file == null or file.get_length() <= 32 or file.get_length() > LOD_MAX_FILE:
		return []
	var checksum := file.get_buffer(32)
	var data := file.get_buffer(file.get_length() - 32)
	if _checksum(key, data) != checksum:
		return []
	var cursor := 0
	var result: Array[Dictionary] = []
	for part in parts:
		var mesh := part.mesh as ArrayMesh
		for i in mesh.get_surface_count():
			if cursor + 4 > data.size():
				return []
			var count := data.decode_u32(cursor)
			cursor += 4
			var levels := {}
			var vertices := mesh.surface_get_array_len(i)
			if count > 32:
				return []
			for j in count:
				if cursor + 8 > data.size():
					return []
				var limit := data.decode_float(cursor)
				var n := data.decode_u32(cursor + 4)
				cursor += 8
				if not is_finite(limit) or limit <= 0.0 or levels.has(limit) or n == 0 or n % 3 != 0 or cursor + n * 4 > data.size():
					return []
				var indices := data.slice(cursor, cursor + n * 4).to_int32_array()
				for index in indices:
					if index < 0 or index >= vertices:
						return []
				levels[limit] = indices
				cursor += n * 4
			result.append(levels)
	return result if cursor == data.size() else []


static func _write_lods(key: String, data: PackedByteArray) -> void:
	var size := data.size() + 32
	if size > LOD_MAX_FILE or DirAccess.make_dir_recursive_absolute(LOD_DIR) != OK:
		return
	var dir := DirAccess.open(LOD_DIR)
	if dir == null:
		return
	var files := []
	var name := key + ".lod"
	for f in dir.get_files():
		if f == name or not f.ends_with(".lod") or f.length() != 68 or not f.get_basename().is_valid_hex_number():
			continue
		var path := LOD_DIR.path_join(f)
		size += FileAccess.get_size(path)
		files.append([FileAccess.get_modified_time(path), f])
	files.sort_custom(func(a, b): return a[0] < b[0])
	var remaining := files.size()
	for old in files:
		if size <= LOD_MAX_TOTAL and remaining < LOD_MAX_ENTRIES:
			break
		var bytes := FileAccess.get_size(LOD_DIR.path_join(old[1]))
		if dir.remove(old[1]) != OK:
			return
		size -= bytes
		remaining -= 1
	var tmp := name + ".%d.tmp" % OS.get_process_id()
	var file := FileAccess.open(LOD_DIR.path_join(tmp), FileAccess.WRITE)
	if file == null:
		return
	var ok := file.store_buffer(_checksum(key, data)) and file.store_buffer(data)
	file.close()
	if not ok or dir.rename(tmp, name) != OK:
		dir.remove(tmp)


## Ajustes opcionais num arquivo com o mesmo nome e extensão .cfg ao lado do .glb, ex.:
##   [skin]
##   girar = 180        ; graus em volta do eixo vertical (se o carro aparecer de ré ou de lado)
##   escala = 1.0       ; multiplica o tamanho encaixado
##   altura = 0.0       ; sobe/desce o modelo (em uu)
## Sem arquivo: se o modelo for mais largo do que comprido, gira 90° sozinho.
static func _apply_options(holder: Node3D, model: Node3D, path: String) -> void:
	var cfg := ConfigFile.new()
	var cfg_path := path.get_basename() + ".cfg"
	if cfg.load(cfg_path) == OK:
		holder.rotation_degrees.y = float(cfg.get_value("skin", "girar", 0.0))
		holder.set_meta("extra_scale", float(cfg.get_value("skin", "escala", 1.0)))
		holder.set_meta("extra_height", float(cfg.get_value("skin", "altura", 0.0)) * RL.UU)
		return
	var aabb := _model_aabb(model, Transform3D.IDENTITY)
	if aabb.size.x > aabb.size.z * 1.2:
		holder.rotation_degrees.y = 90.0


const ROOF_MIN := 0.52   # m: altura mínima do teto (o Octane tem 0.535)


static func _fit(pivot: Node3D, model: Node3D, file: String) -> void:
	# "model" aqui é o holder: a caixa já inclui a rotação de ajuste dele
	var aabb := _model_aabb(model, Transform3D.IDENTITY)
	if aabb.size.z <= 0.0001:
		return
	# Escala pelo comprimento da hitbox; se o modelo for muito largo, limita pela largura.
	var s := RL.HITBOX_SIZE.z / aabb.size.z
	var s_w := RL.HITBOX_SIZE.x * 1.15 / maxf(aabb.size.x, 0.0001)
	s = minf(s, s_w) * float(model.get_meta("extra_scale", 1.0))
	# Carros reais são mais baixos que o Octane: dentro da mesma hitbox pareciam rebaixados.
	# Se o teto ficar abaixo de ROOF_MIN, cresce um pouco por igual e o resto só na altura.
	var u := 1.0
	var ky := 1.0
	var h := aabb.size.y * s
	if h > 0.0001 and h < ROOF_MIN:
		var need := ROOF_MIN / h
		u = minf(pow(need, 0.4), 1.08)
		ky = minf(need / u, 1.15)
	model.scale = Vector3(s * u, s * u * ky, s * u)
	var center := aabb.get_center() * s * u
	var bottom := aabb.position.y * s * u * ky
	# Centro X = 0, centro Z = centro da hitbox, parte de baixo no chão (origem fica 17 uu acima)
	model.position = Vector3(-center.x, -RL.CAR_SPAWN_REST_Z - bottom + float(model.get_meta("extra_height", 0.0)), RL.HITBOX_OFFSET.z - center.z)
	# A posição das ponteiras foi medida no encaixe acima. Ajuste largura e
	# altura em torno do chão, sem alterar o comprimento nem o arquivo .glb.
	if model.has_meta("extra_scale") or aabb.size.x <= 0.0001 or aabb.size.y <= 0.0001:
		return
	var size := aabb.size * model.scale
	var target := size
	var sports := false
	match file.to_lower():
		"bmw_m3_gtr.glb", "toyota_supra.glb", "mazda_rx7.glb", "golf_gti.glb":
			# Perto da altura do Octane, com um pouco mais de largura que ele.
			target.x = 0.67
			target.y = 0.525
			sports = true
		"flintstones.glb":
			target.x = 0.87
			target.y = 0.82
		"crash_kart.glb", "c4.glb", "fox.glb", "bob_esponja.glb", "relampago_mcqueen.glb":
			target.x = 0.87
		_:
			return
	var ratio := target / size
	var correction := Transform3D(Basis.from_scale(ratio), Vector3.UP * RL.CAR_SPAWN_REST_Z * (ratio.y - 1.0))
	pivot.set_meta("skin_fit", correction)
	model.transform = correction * model.transform
	if sports:
		_fit_sports_wheels(model, aabb)


## Nos esportivos a carroceria e as quatro rodas são malhas irmãs. Aplique
## a escala por peça para não deformar os pneus quando giram ou esterçam.
static func _fit_sports_wheels(holder: Node3D, bounds: AABB) -> void:
	var model := holder.get_child(0)
	if not model.has_node("WheelFL"):
		return
	var stretch := holder.scale / holder.scale.z
	var anchor := Vector3(bounds.get_center().x, bounds.position.y, 0.0)
	holder.scale = Vector3.ONE * holder.scale.z
	holder.position.x = -anchor.x * holder.scale.x
	holder.position.y = -RL.CAR_SPAWN_REST_Z - anchor.y * holder.scale.y
	# Média geométrica da escala vertical e longitudinal para o diâmetro.
	var diameter := sqrt(stretch.y)
	for part in model.get_children():
		if part is MeshInstance3D:
			var factor := Vector3(stretch.x, diameter, diameter) if part.name.begins_with("Wheel") else stretch
			part.position.x = anchor.x + (part.position.x - anchor.x) * factor.x
			part.position.y = anchor.y + (part.position.y - anchor.y) * factor.y
			part.basis = part.basis.scaled(factor)


static func _model_aabb(node: Node, xf: Transform3D) -> AABB:
	var result := AABB()
	var has := false
	var my_xf := xf
	if node is Node3D:
		my_xf = xf * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var a := my_xf * (node as MeshInstance3D).mesh.get_aabb()
		result = a
		has = true
	for child in node.get_children():
		var ca := _model_aabb(child, my_xf)
		if ca.size != Vector3.ZERO:
			result = ca if not has else result.merge(ca)
			has = true
	return result


## Cada time compartilha um material, inclusive entre carros de modelos diferentes.
static var _team_materials := {}


static func apply_team_color(node: Node, color: Color) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			for si in mi.mesh.get_surface_count():
				var mat := mi.mesh.surface_get_material(si)
				if mat != null and mat.resource_name.to_lower().contains("paint"):
					if not _team_materials.has(color):
						var paint := StandardMaterial3D.new()
						paint.albedo_color = color
						paint.metallic = 0.4
						paint.roughness = 0.35
						_team_materials[color] = paint
					mi.set_surface_override_material(si, _team_materials[color])
	for child in node.get_children():
		apply_team_color(child, color)


## Animações do modelo (.glb com "Idle", "Drive" e "Jump"), ou null se ele não tiver.
static func find_animation(skin: Node) -> AnimationPlayer:
	var found := skin.find_children("*", "AnimationPlayer", true, false)
	return found[0] as AnimationPlayer if not found.is_empty() else null


## Roda que é um osso do esqueleto, e não um nó separado. Gira por cima da animação.
class WheelBone:
	var _skeleton: Skeleton3D
	var _bone: int
	var _parent: Basis      # do osso pai para os eixos do carro
	var _rest: Basis

	func _init(skeleton: Skeleton3D, bone: int, to_car: Basis) -> void:
		_skeleton = skeleton
		_bone = bone
		var parent := skeleton.get_bone_parent(bone)
		_parent = to_car.orthonormalized()
		if parent >= 0:
			_parent = _parent * skeleton.get_bone_global_rest(parent).basis.orthonormalized()
		_rest = skeleton.get_bone_rest(bone).basis.orthonormalized()

	func turn(rotation: Basis) -> void:
		_skeleton.set_bone_pose_rotation(_bone, (_parent.inverse() * rotation * _parent * _rest).get_rotation_quaternion())


## Procura as rodas (WheelFL, WheelFR, WheelBL, WheelBR) se o modelo tiver: nós (Node3D) ou
## ossos (WheelBone).
static func find_wheels(skin: Node3D) -> Array:
	# Os rolos de pedra atravessam o carro inteiro. Os dois usam só o giro
	# das rodas traseiras para permanecerem alinhados com os eixos nas curvas.
	var front := skin.find_child("RollerFront", true, false) as Node3D
	if front != null:
		var rear := skin.find_child("RollerRear", true, false) as Node3D
		if rear != null:
			return [null, null, front, rear]
	var names := ["WheelFL", "WheelFR", "WheelBL", "WheelBR"]
	var out := [null, null, null, null]
	var skeletons := skin.find_children("*", "Skeleton3D", true, false)
	for i in 4:
		out[i] = skin.find_child(names[i], true, false) as Node3D
		if out[i] != null or skeletons.is_empty():
			continue
		var sk := skeletons[0] as Skeleton3D
		var bone := sk.find_bone(names[i])
		if bone < 0:
			continue
		var to_car := Basis.IDENTITY
		var n: Node = sk
		while n != skin and n is Node3D:
			to_car = (n as Node3D).basis * to_car
			n = n.get_parent()
		out[i] = WheelBone.new(sk, bone, to_car)
	return out
