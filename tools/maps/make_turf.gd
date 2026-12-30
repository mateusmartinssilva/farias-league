extends SceneTree
# Execute com --headless --script res://tools/maps/make_turf.gd
func _init() -> void:
	const N := 512
	var rng := RandomNumberGenerator.new()
	rng.seed = 25913
	var noise := FastNoiseLite.new()
	noise.seed = 41
	noise.frequency = .037
	noise.fractal_octaves = 5
	var broad := noise.get_seamless_image(N, N, false, false, .2)
	noise.frequency = .12
	noise.seed = 120
	var detail := noise.get_seamless_image(N, N, false, false, .14)
	var img := Image.create(N, N, false, Image.FORMAT_RGB8)
	for y in N:
		for x in N:
			img.set_pixel(x,y, Color(broad.get_pixel(x,y).r, detail.get_pixel(x,y).r, rng.randf_range(.08,.64)))
	for k in 85000:
		var x := rng.randi_range(0, N - 1)
		var y := rng.randi_range(0, N - 1)
		var v := Vector2.from_angle(rng.randf_range(-2.94, .18))
		var value := rng.randf_range(.06,.88)
		for i in rng.randi_range(2, 8):
			var a := (x + roundi(v.x*i)) & (N-1)
			var b := (y + roundi(v.y*i)) & (N-1)
			var c := img.get_pixel(a,b)
			c.b = value + .023*i
			img.set_pixel(a,b,c)
	quit(img.save_png("res://assets/maps/turf.png"))
