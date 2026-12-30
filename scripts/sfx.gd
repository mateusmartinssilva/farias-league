class_name Sfx
## Sons do jogo, sintetizados por código na primeira vez que são usados (não precisa de
## arquivos de áudio). Se quiser trocar por sons de verdade, coloque um .wav ou .ogg com o
## mesmo nome em assets/sounds/ (ex.: assets/sounds/ball_hit.wav) que ele é usado no lugar.
## Os sons do Mateus (pasta Repositorio farias league) estão lá: ball_hit, bounce, boost, brake,
## countdown, crowd, engine, explosion, what_a_save. Volumes medidos com tools/tests/sound_probe.gd.

const RATE := 22050

static var _cache := {}


## Resolva os arquivos e a síntese durante a montagem da partida. A primeira
## batida, o primeiro pulo e o primeiro gol usam o mesmo cache dos seguintes.
static func prepare_match() -> void:
	for sound in ["jump", "dodge", "bump", "ball_hit", "bounce", "pad_big", "pad_small",
			"explosion", "whistle", "goal_horn", "what_a_save", "countdown"]:
		get_stream(sound)


static func get_stream(sound: String) -> AudioStream:
	if _cache.has(sound):
		return _cache[sound]
	var s: AudioStream = null
	for ext in ["ogg", "wav", "mp3"]:
		var p := "res://assets/sounds/%s.%s" % [sound, ext]
		if ResourceLoader.exists(p):
			s = load(p)
			break
	if s == null:
		s = _synth(sound)
	elif sound in ["engine", "crowd"]:
		# Sons de fundo tocam em loop
		s = s.duplicate()
		if s is AudioStreamWAV:
			var w := s as AudioStreamWAV
			w.loop_mode = AudioStreamWAV.LOOP_FORWARD
			w.loop_begin = 0
			w.loop_end = int(w.get_length() * w.mix_rate)
		elif "loop" in s:
			s.set("loop", true)
	_cache[sound] = s
	return s


## Toca um som 3D na posição (some sozinho quando termina).
static func play_at(parent: Node, sound: String, pos: Vector3, volume_db := 0.0, pitch := 1.0, from := 0.0) -> AudioStreamPlayer3D:
	if parent == null or not parent.is_inside_tree():
		return null
	var p := AudioStreamPlayer3D.new()
	p.stream = get_stream(sound)
	p.bus = "Effects"
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.unit_size = 12.0
	p.max_db = 3.0
	p.attenuation_filter_cutoff_hz = 12000.0
	parent.add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play(from)
	return p


## Toca um som sem posição (interface, contagem, gol).
static func play_ui(parent: Node, sound: String, volume_db := 0.0, pitch := 1.0, from := 0.0) -> AudioStreamPlayer:
	if parent == null or not parent.is_inside_tree():
		return null
	var p := AudioStreamPlayer.new()
	p.stream = get_stream(sound)
	p.bus = "Effects"
	p.volume_db = volume_db
	p.pitch_scale = pitch
	parent.add_child(p)
	p.finished.connect(p.queue_free)
	p.play(from)
	return p


# ---------------------------------------------------------------- Síntese
static func _synth(sound: String) -> AudioStreamWAV:
	var data := PackedFloat32Array()
	var loop := false
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(sound)
	match sound:
		"gunfire", "bazooka":
			# Sons curtos de arcade, gerados uma vez por partida com armas.
			var heavy := sound == "bazooka"
			var n := int(RATE * (.32 if heavy else .083))
			data.resize(n)
			var low := 0.0
			for i in n:
				var t := float(i) / RATE
				var white := rng.randf_range(-1, 1)
				low += (white - low) * (.14 if heavy else .46)
				var thud := sin(TAU * (67.0 if heavy else 167.0) * t + 5.0 * (1.0 - exp(-140*t)))
				var hit := .8 * white * exp(-t * 350) + thud * .84 + low * 1.45
				data[i] = tanh(hit) * exp(-t * (14.0 if heavy else 56.0)) * .89
		"engine":
			# Motor: zumbido com harmônicos, 0.5 s em loop (frequências múltiplas de 2 Hz)
			loop = true
			var n := RATE / 2
			data.resize(n)
			for i in n:
				var t := float(i) / RATE
				var v := 0.0
				for h in [[56.0, 1.0], [112.0, 0.6], [168.0, 0.35], [224.0, 0.25], [338.0, 0.12]]:
					v += sin(TAU * h[0] * t) * h[1]
				v += sin(TAU * 28.0 * t) * 0.5
				data[i] = tanh(v * 0.9) * 0.45
		"boost":
			# Boost: chiado grave (ruído filtrado) + ronco, 1 s em loop
			loop = true
			var n := RATE
			data.resize(n)
			var lp := 0.0
			var lp2 := 0.0
			for i in n:
				var t := float(i) / RATE
				var w := rng.randf_range(-1, 1)
				lp += (w - lp) * 0.25
				lp2 += (lp - lp2) * 0.3
				data[i] = (lp2 * 1.6 + (w - lp) * 0.12 + sin(TAU * 40.0 * t) * 0.15) * 0.7
			_crossfade_loop(data, 1500)
		"jump":
			data = _whoosh(rng, 0.28, 0.08, 0.35, 0.55)
		"dodge":
			data = _whoosh(rng, 0.35, 0.05, 0.25, 0.7)
		"ball_hit":
			var n := int(RATE * 0.35)
			data.resize(n)
			for i in n:
				var t := float(i) / RATE
				var f := 95.0 + 140.0 * exp(-t * 40.0)
				var body := sin(TAU * f * t) * exp(-t * 14.0)
				var click := rng.randf_range(-1, 1) * exp(-t * 90.0)
				data[i] = tanh((body * 1.2 + click * 0.6) * 1.3) * 0.9
		"bounce":
			var n := int(RATE * 0.3)
			data.resize(n)
			var lp := 0.0
			for i in n:
				var t := float(i) / RATE
				lp += (rng.randf_range(-1, 1) - lp) * 0.2
				data[i] = (sin(TAU * 70.0 * t) * 0.8 + lp * 0.8) * exp(-t * 18.0)
		"bump":
			# Batida de carro: pancada grave e seca (lataria/plástico), sem ficar tinindo
			var n := int(RATE * 0.32)
			data.resize(n)
			var lp := 0.0
			var lp2 := 0.0
			for i in n:
				var t := float(i) / RATE
				var f := 52.0 + 70.0 * exp(-t * 30.0)
				var thud := sin(TAU * f * t) * exp(-t * 16.0)
				var w := rng.randf_range(-1, 1)
				lp += (w - lp) * 0.22
				lp2 += (lp - lp2) * 0.22
				var crunch := lp2 * 2.2 * exp(-t * 28.0)
				var clunk := sin(TAU * 210.0 * t) * exp(-t * 55.0) * 0.35
				var attack := minf(t * 900.0, 1.0)
				data[i] = tanh((thud * 1.1 + crunch + clunk) * 1.4) * attack * 0.85
		"explosion":
			data = _explosion(rng, 1.6, 1.0)
		"demo":
			data = _explosion(rng, 1.0, 0.8)
		"goal_horn":
			var n := int(RATE * 1.6)
			data.resize(n)
			for i in n:
				var t := float(i) / RATE
				var env := minf(t * 20.0, 1.0) * clampf((1.6 - t) * 2.0, 0.0, 1.0)
				var v := 0.0
				for f in [220.0, 277.2, 329.6, 440.0]:
					v += _saw(f * t) + _saw(f * 1.003 * t)
				data[i] = tanh(v * 0.18) * env * 0.6
		"pad_small":
			data = _blip(rng, [880.0, 1320.0], 0.12, 0.35)
		"pad_big":
			data = _blip(rng, [660.0, 880.0, 1100.0, 1320.0], 0.07, 0.5)
		"ui_hover":
			data = _tone(1900.0, 0.035)
		"ui_click":
			data = _blip(rng, [700.0, 1050.0], 0.04, 0.4)
		"beep":
			data = _tone(660.0, 0.16)
		"beep_go":
			data = _tone(990.0, 0.45)
		"whistle":
			var n := int(RATE * 1.2)
			data.resize(n)
			for i in n:
				var t := float(i) / RATE
				var f := 2400.0 + sin(TAU * 28.0 * t) * 120.0
				var env := minf(t * 30.0, 1.0) * clampf((1.2 - t) * 6.0, 0.0, 1.0)
				data[i] = (sin(TAU * f * t) * 0.5 + rng.randf_range(-1, 1) * 0.08) * env * 0.5
		_:
			data = _tone(440.0, 0.1)
	return _to_wav(data, loop)


static func _whoosh(rng: RandomNumberGenerator, length: float, attack: float, start_cut: float, end_cut: float) -> PackedFloat32Array:
	var n := int(RATE * length)
	var d := PackedFloat32Array()
	d.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var u := t / length
		var cut := lerpf(start_cut, end_cut, u)
		lp += (rng.randf_range(-1, 1) - lp) * cut
		var env := minf(t / attack, 1.0) * pow(1.0 - u, 1.5)
		d[i] = lp * env * 1.4
	return d


static func _explosion(rng: RandomNumberGenerator, length: float, gain: float) -> PackedFloat32Array:
	var n := int(RATE * length)
	var d := PackedFloat32Array()
	d.resize(n)
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / RATE
		var w := rng.randf_range(-1, 1)
		var cut := 0.04 + 0.5 * exp(-t * 6.0)
		lp += (w - lp) * cut
		lp2 += (lp - lp2) * cut
		var boom := sin(TAU * (45.0 + 60.0 * exp(-t * 8.0)) * t) * exp(-t * 4.0)
		d[i] = tanh((lp2 * 3.0 + boom * 1.2) * exp(-t * 2.2 / length) * 1.5) * gain * 0.9
	return d


static func _blip(_rng: RandomNumberGenerator, freqs: Array, step: float, gain: float) -> PackedFloat32Array:
	var length := step * freqs.size() + 0.12
	var n := int(RATE * length)
	var d := PackedFloat32Array()
	d.resize(n)
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		for k in freqs.size():
			var t0: float = t - k * step
			if t0 >= 0.0:
				v += sin(TAU * freqs[k] * t0) * exp(-t0 * 18.0)
		d[i] = v * gain
	return d


static func _tone(f: float, length: float) -> PackedFloat32Array:
	var n := int(RATE * length)
	var d := PackedFloat32Array()
	d.resize(n)
	for i in n:
		var t := float(i) / RATE
		var env := minf(t * 200.0, 1.0) * clampf((length - t) * 30.0, 0.0, 1.0)
		d[i] = (sin(TAU * f * t) * 0.7 + sin(TAU * f * 2.0 * t) * 0.15) * env * 0.5
	return d


static func _saw(phase: float) -> float:
	return 2.0 * (phase - floor(phase + 0.5))


static func _crossfade_loop(d: PackedFloat32Array, fade: int) -> void:
	var n := d.size()
	for i in fade:
		var a := float(i) / fade
		d[n - fade + i] = d[n - fade + i] * (1.0 - a) + d[i] * a


static func _to_wav(d: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(d.size() * 2)
	for i in d.size():
		bytes.encode_s16(i * 2, int(clampf(d[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = d.size()
	return w
