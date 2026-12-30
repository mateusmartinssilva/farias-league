extends RefCounted
## Bocas medidas em metros no espaço local do carro, antes de ajustar largura e altura.
## +Z aponta para trás e +Y para cima. O mesmo perfil alimenta fogo e fumaça.

class Outlet:
	var position: Vector3
	var axis: Vector3
	var radius: float
	var length: float

	func _init(pos: Vector3, direction: Vector3, r: float, size: float) -> void:
		position = pos
		axis = direction.normalized()
		radius = r
		length = size


static func ports(file: String, skin: Node3D) -> Array[Outlet]:
	var name := file.to_lower()
	if name in ["john_wick.glb", "buzz_rc.glb", "woody_rex.glb"]:
		# Os dois bocais já incluem o encaixe da skin e a inclinação das costas.
		var jets: Array[Outlet] = []
		var prefix := "WickJet" if name == "john_wick.glb" else "ToyJet"
		for marker_name in [prefix + "Left", prefix + "Right"]:
			var nozzle := skin.find_child(marker_name, true, false) as Node3D
			if nozzle == null:
				continue
			# Transformação local do carro, mesmo antes de entrar na árvore.
			var xf := nozzle.transform
			var parent := nozzle.get_parent_node_3d()
			while parent != null and parent != skin:
				xf = parent.transform * xf
				parent = parent.get_parent_node_3d()
			var opening := .021 if name == "john_wick.glb" else (.025 if name == "woody_rex.glb" else .023)
			var radius := opening * sqrt(xf.basis.x.length() * xf.basis.y.length())
			var length := .45 if name == "john_wick.glb" else .60
			jets.append(Outlet.new(xf.origin, xf.basis.z, radius, length * xf.basis.z.length()))
		if jets.size() == 2:
			return jets
	var outlets := _profile(file, skin)
	if skin != null and skin.has_meta("skin_fit"):
		var fit: Transform3D = skin.get_meta("skin_fit")
		for port in outlets:
			port.position = fit * port.position
			port.axis = (fit.basis * port.axis).normalized()
			port.radius *= sqrt(fit.basis.x.length() * fit.basis.y.length())
	return outlets


static func _profile(file: String, skin: Node3D) -> Array[Outlet]:
	match file.to_lower():
		"shrek_vespa.glb":
			return [Outlet.new(Vector3(-.2065, -.0832, .4445), Vector3.BACK, .032, .60)]
		"goku_nuvem.glb":
			return [Outlet.new(Vector3(.055, .034, .450), Vector3.BACK, .036, .66)]
		"cj_tronco.glb":
			return _pair(.1675, -.0513, .3787)
		"knuckles_kart.glb":
			return _pair(.10541, .02881, .46024)
		"leon_banana.glb":
			return [
				Outlet.new(Vector3(-.2435, .142, .447), Vector3(-.045, .57, .82), .020, .53),
				Outlet.new(Vector3(.2447, .142, .447), Vector3(.045, .57, .82), .020, .53),
			]
		"flintstones.glb":
			# Pontas dos troncos, acima do eixo do rolo traseiro.
			return _pair(.410, .038, .441)
		"toyota_supra.glb":
			return [Outlet.new(Vector3(-.15262, -.0700, .50297), Vector3.BACK, .0144, .57)]
		"mazda_rx7.glb":
			return [Outlet.new(Vector3(.15715, -.0592, .47201), Vector3(0, .023, 1), .015, .56)]
		"bmw_m3_gtr.glb":
			var side := Vector3(1, .045, .39)
			return [
				Outlet.new(Vector3(.24938, -.10916, -.06950), side, .0095, .35),
				Outlet.new(Vector3(.24927, -.10929, -.04356), side, .0095, .35),
			]
		"golf_gti.glb":
			return [
				Outlet.new(Vector3(-.1356, -.114, .4820), Vector3(-.14, .055, 1), .0105, .42),
				Outlet.new(Vector3(-.1110, -.114, .4865), Vector3(-.032, .045, 1), .0105, .46),
				Outlet.new(Vector3(.1110, -.114, .4865), Vector3(.032, .045, 1), .0105, .46),
				Outlet.new(Vector3(.1356, -.114, .4820), Vector3(.14, .055, 1), .0105, .42),
			]
		"crash_kart.glb":
			# Cornetas superiores e ponteiras centrais menores.
			return [
				Outlet.new(Vector3(-.22150, .32013, .40499), Vector3(-.24569, .7192, .64991), .055, .64),
				Outlet.new(Vector3(.22508, .32013, .40499), Vector3(.24569, .7192, .64991), .055, .64),
				Outlet.new(Vector3(-.03405, -.02886, .42711), Vector3.BACK, .017, .32),
				Outlet.new(Vector3(.03453, -.02886, .42711), Vector3.BACK, .017, .32),
			]
		"mario_kart.glb":
			var axis := Vector3(0, .4145, .9101)
			return [
				Outlet.new(Vector3(-.17675, .27120, .45028), axis, .031, .60),
				Outlet.new(Vector3(.17566, .27120, .45028), axis, .031, .60),
			]
		"relampago_mcqueen.glb":
			# Dois tubos de cada lado, com o fluxo desviado para trás.
			var left := Vector3(-.56, .06, .83)
			var right := Vector3(.56, .06, .83)
			return [
				Outlet.new(Vector3(-.399, -.1085, -.0157), left, .014, .39),
				Outlet.new(Vector3(-.398, -.1085, .034), left, .014, .39),
				Outlet.new(Vector3(.396, -.1085, -.0157), right, .014, .39),
				Outlet.new(Vector3(.395, -.1085, .034), right, .014, .39),
			]
		"octane.glb":
			return [
				Outlet.new(Vector3(-.12638, .08449, .36953), Vector3.BACK, .018, .60),
				Outlet.new(Vector3(.12602, .08449, .36953), Vector3.BACK, .018, .60),
			]
		"bob_esponja.glb":
			return [Outlet.new(Vector3(.00521, .0252, .4638), Vector3.BACK, .04, .58)]
		"mate.glb":
			return [Outlet.new(Vector3(.1485, -.0605, .3135), Vector3(.14, 0, .99), .010, .55)]
		"c4.glb":
			return [Outlet.new(Vector3(-.26501, -.09135, .466), Vector3(-.041, 0, .999), .013, .55)]
		"fox.glb":
			return [Outlet.new(Vector3(-.16556, -.09508, .45481), Vector3.BACK, .012, .55)]
		# Sem ponteiras visíveis, o propulsor fica sob o para-choque.
		"corsa_wind.glb":
			return [Outlet.new(Vector3(-.21, -.061, .412), Vector3.BACK, .025, .55)]
		"byd_dolphin_mini.glb":
			return _pair(.21, -.076, .441)
		"maquina_misterio.glb":
			return _pair(.179, -.082, .413)
	# Skins externas recebem dois propulsores conforme a largura e a traseira reais.
	var bounds := SkinLoader._model_aabb(skin, Transform3D.IDENTITY)
	return _pair(bounds.size.x * .25, bounds.position.y + .12, bounds.end.z)


static func _pair(x: float, y: float, z: float) -> Array[Outlet]:
	return [
		Outlet.new(Vector3(-x, y, z), Vector3.BACK, .025, .55),
		Outlet.new(Vector3(x, y, z), Vector3.BACK, .025, .55),
	]
