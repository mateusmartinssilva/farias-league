extends SceneTree
## Sorteio dos times do lobby: sempre equilibrado, sempre diferente do atual, e todo jogador
## pode cair nos dois times.
##   godot --headless --path . --script res://tools/tests/shuffle_test.gd


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var net := root.get_node("Net")
	var fails := 0
	for n in range(1, 5):
		for start in 1 << n:
			var current := {}
			for i in n:
				current[i + 1] = {"team": (start >> i) & 1}
			var seen := {}
			for k in 200:
				var teams: Dictionary = net.draw_teams(current)
				var orange := 0
				var same := true
				for id in teams:
					orange += teams[id]
					same = same and teams[id] == current[id]["team"]
					seen["%d:%d" % [id, teams[id]]] = true
				if teams.size() != n or absi(n - 2 * orange) > 1 or (same and n > 1):
					fails += 1
			# Com 2 jogadores já separados só existe uma troca possível
			if n > 2 and seen.size() != 2 * n:
				fails += 1
	print("shuffle_test: ", "OK" if fails == 0 else "%d FALHAS" % fails)
	quit(1 if fails > 0 else 0)
