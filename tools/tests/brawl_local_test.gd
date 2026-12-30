extends SceneTree
## Sala, seis dispositivos, comandos reais do Input e revanche. Sem abrir janelas.
var checks := 0
var failures := 0
func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		print("FALHA ",what)
		failures += 1

func _run() -> void:
	Input.use_accumulated_input = false
	var net = root.get_node("Net")
	var maps = load("res://scripts/maps.gd")
	var roster := []
	for i in 6:
		roster.append({"name":"P%d"%(i+1),"skin":"octane.glb","team":0,"device":i-1,"boost":0})
	for stage in maps.BRAWL_LIST:
		_check(net.start_local(roster,stage,net.Rules.BRAWL),"sala")
		var game=load(net.match_scene()).instantiate()
		root.add_child(game)
		game.set_physics_process(false)
		await process_frame
		_check(game.picker and game.ids.size()==6 and not game.view,"seleção de seis")
		var key := InputEventKey.new()
		key.keycode=KEY_D
		key.pressed=true
		game._input(key)
		_check(game.ids[0]==1,"escolher pelo teclado")
		game.picker.picked.emit(0)
		game.picker.confirmed_local.emit()
		for k in 5:
			_check(game.view==null,"aguardar cada controle")
			var btn:=InputEventJoypadButton.new()
			btn.device=k
			btn.button_index=JOY_BUTTON_A
			btn.pressed=true
			game._input(btn)
		_check(game.view!=null and game.picker==null and game.sim.fighters.size()==6,"início da luta")
		_check(game.view.temple==(stage==maps.TEMPLE) and game.sim.temple==game.view.temple,"palco")
		game.countdown=0.
		var rb:=InputEventJoypadButton.new()
		rb.device=2
		rb.button_index=JOY_BUTTON_RIGHT_SHOULDER
		var jump:=InputEventJoypadButton.new()
		jump.device=1
		jump.button_index=JOY_BUTTON_A
		key.keycode=KEY_K
		key.physical_keycode=KEY_K
		for down in [true,false]:
			for ev in [key,rb,jump]:
				ev.pressed=down
				Input.parse_input_event(ev.duplicate())
			Input.flush_buffered_events()
			_check(game._read(-1)==(64 if down else 0),"teclado independente")
			_check(game._read(2)==(256 if down else 0) and game._read(0)==0,"RB independente")
			_check(game._read(1)==(16 if down else 0) and game._read(4)==0,"pulo independente")
			game._physics_process(1./120.)
		_check(game.sim.fighters[0].action=="special","especial pelo teclado")
		_check(game.sim.fighters[2].vel.y>0 and game.sim.fighters[3].action=="grab","comandos simultâneos")
		_check(game.sim.fighters[1].action=="idle","sem interferência")
		game._menu(false)
		var before: float = game.sim.remaining
		game._physics_process(1./120.)
		_check(game.sim.remaining==before,"pausa")
		game._close()
		game._rematch()
		_check(not game.confirmed.has(true),"revanche")
		game.queue_free()
		await process_frame
	net.leave()
	root.get_node("Settings").stop_menu_music()
	await create_timer(.45).timeout
	print("brawl_local_test: ",checks-failures,"/",checks)
	quit(int(failures>0))
