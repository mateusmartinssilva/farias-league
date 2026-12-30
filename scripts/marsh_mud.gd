extends RefCounted
## Mesma máscara para o piso, as folhas e cada um dos pneus. A simetria permite
## jogar em ambos os lados nas mesmas condições, sem sortear zonas pela rede.
const PATCHES := [Vector4(23, 13, 6.9, 4.8), Vector4(12, 29, 4.4, 3.6), Vector4(32, 32, 4.2, 6.0)]
static var _map: ImageTexture


static func amount(point: Vector3) -> float:
	if absf(point.y) > .075:
		return 0.
	var x := absf(point.x)
	var z := absf(point.z)
	if x < 6. or z < 6. or z > 40.:
		return 0.
	for patch: Vector4 in PATCHES:
		var dx := (x-patch.x)/patch.z
		var dz := (z-patch.y)/patch.w
		var r := dx*dx+dz*dz
		if r < 1.55:
			var rim := .91 + .14*sin(x*1.36 + z*.5) + .09*cos(z*2.1-x*.85) + .055*sin(z*3.9+x*2.4)
			return smoothstep(-.03,.19,rim-r)
	return 0.


static func texture() -> ImageTexture:
	if not _map:
		# Só um quadrante, em cache para prévia, lobby e partida.
		var image := Image.create(420,540,false,Image.FORMAT_L8)
		for patch: Vector4 in PATCHES:
			for y in range(int((patch.y-1.26*patch.w)*10),ceili((patch.y+1.26*patch.w)*10)):
				for x in range(int((patch.x-1.26*patch.z)*10),ceili((patch.x+1.26*patch.z)*10)):
					image.set_pixel(x,y,Color(amount(Vector3((x+.5)*.1,0,(y+.5)*.1)),0,0))
		image.generate_mipmaps()
		_map = ImageTexture.create_from_image(image)
	return _map
