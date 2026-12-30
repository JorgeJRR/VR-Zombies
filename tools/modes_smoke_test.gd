extends SceneTree
## Loads the main scene, runs survival and fortress defense for a few seconds each and exits.
## Run from the project folder:
##   godot --headless --path . -s res://tools/modes_smoke_test.gd -- --pc


func _initialize() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	_run.call_deferred()


func _run() -> void:
	await _frames(60)
	var survival := get_first_node_in_group("survival")
	survival.call("enter_from_pad")
	await _frames(10)
	survival.call("start_level")
	await _frames(300)
	print("SMOKE survival enemies alive: ", survival.call("_enemies_alive"))
	survival.call("exit_to_sandbox")
	await _frames(30)

	var fortress := get_first_node_in_group("fortress_defense")
	fortress.call("enter_from_pad")
	await _frames(10)
	print("SMOKE fortress wave started: ", fortress.call("start_next_wave"))
	await _frames(900)
	print("SMOKE fortress zombies: ", get_nodes_in_group("fortress_zombie").size())
	fortress.call("exit_mode")
	await _frames(30)
	print("SMOKE done")
	quit()


func _frames(count: int) -> void:
	for i in count:
		await physics_frame
