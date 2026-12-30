extends SceneTree
## Telas do menu em janelas de vários tamanhos: todo botão, campo e texto visível tem que caber
## na janela, e os painéis não podem passar da borda. Precisa de tela (no Linux: xvfb-run).
##   godot --path . --script res://tools/tests/menu_size_test.gd [-- <pasta para as fotos>]

const SIZES := [Vector2i(960, 540), Vector2i(1024, 768), Vector2i(1280, 720), Vector2i(1366, 705),
	Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1080), Vector2i(900, 1000)]

var _fails := 0
var _shots := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	_shots = args[0] if args.size() > 0 else ""
	var net := root.get_node("Net")
	for size in SIZES:
		root.size = size
		await _wait(0.2)
		var menu: Control = load("res://scenes/menu.tscn").instantiate()
		root.add_child(menu)
		await _wait(0.8)
		for page in ["", "join", "garage", "update"]:
			menu._show_page(page)
			await _wait(0.4)
			_check(menu, size, "menu_" + (page if page != "" else "inicio"))
		menu._show_page("")
		menu._open_match("bots")
		await _wait(.15)
		_check(menu, size, "modos")
		menu._match_setup._pick_mode(4)
		await _wait(.15)
		_check(menu, size, "circuitos")
		menu._match_setup._pick_map("lider")
		await _wait(.15)
		_check(menu, size, "bots")
		menu._close_match()
		menu._open_local()
		menu._match_setup._pick_mode(4)
		menu._match_setup._pick_map("lider")
		await _wait(.15)
		_check(menu, size, "local")
		menu._local_setup._dismiss()
		menu._close_match()
		await _wait(.15)
		var settings: Control = load("res://scripts/settings_panel.gd").new()
		menu.add_child(settings)
		var tabs: TabContainer = settings.find_children("*", "TabContainer", true, false)[0]
		for i in tabs.get_tab_count():
			tabs.current_tab = i
			await _wait(0.1)
			_check(settings, size, "config_%d" % i)
		menu.free()
		net.host()
		var lobby: Control = load("res://scenes/lobby.tscn").instantiate()
		root.add_child(lobby)
		await _wait(0.4)
		_check(lobby, size, "lobby")
		lobby.garage_btn.pressed.emit()
		await _wait(.4)
		_check(lobby, size, "garagem_lobby")
		lobby.garage.done.emit()
		lobby.free()
		net.leave()
	print("menu_size_test: ", "OK" if _fails == 0 else "%d FALHAS" % _fails)
	quit(0 if _fails == 0 else 1)


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _check(screen: Control, size: Vector2i, name: String) -> void:
	var view := root.get_visible_rect().grow(1.0)
	for c: Control in screen.find_children("*", "Control", true, false):
		if not c.is_visible_in_tree() or not (c is BaseButton or c is LineEdit or c is Label or c is PanelContainer or c is Slider):
			continue
		if c is Label and (c as Label).text == "":
			continue
		var r := c.get_global_rect()
		if not view.encloses(r):
			_fails += 1
			var text: String = c.get("text") if c.get("text") != null else c.get_class()
			print("FALHA: %dx%d %s: \"%s\" fora da janela (%s)" % [size.x, size.y, name, text.left(40), r])
	if _shots != "":
		root.get_texture().get_image().save_png(_shots.path_join("%s_%dx%d.png" % [name, size.x, size.y]))
