extends SceneTree
## Mede quanto tempo cada som demora para "começar" (silêncio no início do arquivo) e o
## envelope em passos de 50 ms. Compara com um clique gerado que começa no 0 para descontar
## a latência do mixer. Uso: godot --path . --script res://tools/tests/onset_probe.gd -- [prefixo]

const THR := 0.03

var cap: AudioEffectCapture


func _init() -> void:
	_run.call_deferred()


func _measure(s: AudioStream, secs: float) -> Array:
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.bus = "Probe"
	root.add_child(p)
	await process_frame
	cap.clear_buffer()
	p.play()
	var onset := -1
	var n := 0
	var env := []
	var win := 0.0
	var win_n := 0
	var t0 := Time.get_ticks_msec()
	while (Time.get_ticks_msec() - t0) / 1000.0 < secs:
		await process_frame
		OS.delay_msec(3)
		var frames := cap.get_frames_available()
		if frames > 0:
			for v in cap.get_buffer(frames):
				var a := maxf(absf(v.x), absf(v.y))
				if onset < 0 and a > THR:
					onset = n
				n += 1
				win = maxf(win, a)
				win_n += 1
				if win_n >= int(AudioServer.get_mix_rate() * 0.05):
					env.append(snappedf(win, 0.01))
					win = 0.0
					win_n = 0
	p.stop()
	p.queue_free()
	return [onset / AudioServer.get_mix_rate(), env]


func _run() -> void:
	AudioServer.add_bus()
	var bus := AudioServer.bus_count - 1
	AudioServer.set_bus_name(bus, "Probe")
	cap = AudioEffectCapture.new()
	cap.buffer_length = 30.0
	AudioServer.add_bus_effect(bus, cap)
	# Referência: clique que começa no primeiro sample
	var ref := AudioStreamWAV.new()
	ref.format = AudioStreamWAV.FORMAT_16_BITS
	ref.mix_rate = 44100
	var data := PackedByteArray()
	data.resize(4410 * 2)
	for i in 4410:
		data.encode_s16(i * 2, 16000)
	ref.data = data
	var r = await _measure(ref, 0.5)
	var lat: float = r[0]
	print("latência do mixer: %.3f s" % lat)
	var filt := OS.get_cmdline_user_args()
	var d := DirAccess.open("res://assets/sounds")
	for f in d.get_files():
		if f.ends_with(".import"):
			continue
		if filt.size() > 0 and not f.begins_with(filt[0]):
			continue
		var s: AudioStream = load("res://assets/sounds/" + f)
		var secs := minf(s.get_length(), 12.0) + 0.3
		r = await _measure(s, secs)
		print("%s len=%.2fs começa em %.3f s  env50ms=%s" % [f, s.get_length(), r[0] - lat, str(r[1])])
	quit()
