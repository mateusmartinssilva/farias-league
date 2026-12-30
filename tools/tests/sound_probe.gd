extends SceneTree
## Mede duração, pico e volume médio (RMS) de cada som em assets/sounds, tocando-o num
## barramento com AudioEffectCapture. Uso: godot --path . --script res://tools/tests/sound_probe.gd

func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	AudioServer.add_bus()
	var bus := AudioServer.bus_count - 1
	AudioServer.set_bus_name(bus, "Probe")
	var cap := AudioEffectCapture.new()
	cap.buffer_length = 10.0
	AudioServer.add_bus_effect(bus, cap)
	AudioServer.set_bus_mute(bus, false)
	var d := DirAccess.open("res://assets/sounds")
	for f in d.get_files():
		if f.ends_with(".import"):
			continue
		var s: AudioStream = load("res://assets/sounds/" + f)
		if s is AudioStreamWAV:
			print(f, " fmt=", s.format, " rate=", s.mix_rate, " stereo=", s.stereo, " loop=", s.loop_mode)
		var length := s.get_length()
		var p := AudioStreamPlayer.new()
		p.stream = s
		p.bus = "Probe"
		root.add_child(p)
		cap.clear_buffer()
		p.play()
		var t := 0.0
		var peak := 0.0
		var sum := 0.0
		var n := 0
		var env := []   # RMS a cada 0.25 s
		var win_sum := 0.0
		var win_n := 0
		var play_time := minf(length, 6.0)
		if OS.get_cmdline_user_args().size() > 0 and not f.begins_with(OS.get_cmdline_user_args()[0]):
			p.queue_free()
			continue
		var t0 := Time.get_ticks_msec()
		while t < play_time + 0.2:
			await process_frame
			OS.delay_msec(5)
			t = (Time.get_ticks_msec() - t0) / 1000.0
			var frames := cap.get_frames_available()
			if frames > 0:
				var buf := cap.get_buffer(frames)
				for v in buf:
					var a := maxf(absf(v.x), absf(v.y))
					peak = maxf(peak, a)
					sum += a * a
					n += 1
					win_sum += a * a
					win_n += 1
					if win_n >= int(AudioServer.get_mix_rate() * 0.1):
						env.append(snappedf(sqrt(win_sum / win_n), 0.001))
						win_sum = 0.0
						win_n = 0
		p.stop()
		p.queue_free()
		var rms := sqrt(sum / maxf(n, 1))
		print("%s len=%.2fs peak=%.3f (%.1f dB) rms=%.3f (%.1f dB) frames=%d mix=%d env=%s" % [f, length, peak, linear_to_db(peak), rms, linear_to_db(rms), n, AudioServer.get_mix_rate(), str(env)])
	quit()
