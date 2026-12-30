extends SceneTree
## Agrupa as texturas do veículo em uma única imagem. Executado por prepare_bob.py.
func _init() -> void:
	var items := ["Bun","Patty","Lettuce","Cheese","PickleWheels","RedSeat","Headlights","Tomato","Onion","PickleToppings","Flag","DashandBoot","DashGauges","LiscensePlate","Steering","ToothPickAxles","SesameSeeds","SodaCup","Steel","Chrome","Fasteners"]
	var atlas := Image.create(2048,2048,false,Image.FORMAT_RGB8)
	var rects := {}
	for i in items.size():
		var tile := 512 if i < 12 else 256
		var px := tile * (i % 4 if i < 12 else ((i-12)%8))
		var py := tile * (int(i/4) if i < 12 else (6+int((i-12)/8)))
		var tex:=Image.load_from_file(ProjectSettings.globalize_path("res://PattyWagon_"+items[i]+"_BaseColor.png"))
		if tex == null:
			quit(2)
			return
		tex.convert(Image.FORMAT_RGB8)
		tex.resize(tile,tile,Image.INTERPOLATE_LANCZOS)
		atlas.blit_rect(tex,Rect2i(0,0,tile,tile),Vector2i(px,py))
		rects[items[i]]=[px,py,tile]
	atlas.save_jpg(ProjectSettings.globalize_path("res://Wagon.jpg"),0.91)
	FileAccess.open("res://tiles.json",FileAccess.WRITE).store_string(JSON.stringify(rects))
	quit()
