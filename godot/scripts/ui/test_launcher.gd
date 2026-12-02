extends SceneTree
## Start-menu checks: the cards are hit by a pointing ray, keys and clicks choose a mode, the chosen
## scene opens, and M brings the user back to the menu. Exits nonzero on failure.
##   godot --path godot --script res://scripts/ui/test_launcher.gd

var errors := 0


func check(condition: bool, description: String) -> void:
	if not condition:
		errors += 1
		push_error("FAIL: " + description)


func _initialize() -> void:
	create_timer(60.0).timeout.connect(func() -> void:
		push_error("FAIL: launcher test timed out")
		quit(1))
	_run.call_deferred()


func _frames(count := 3) -> void:
	for _i in range(count):
		await process_frame


func _key(target: Node, keycode: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	if target.has_method("_unhandled_input"):
		target._unhandled_input(event)
	if target.has_method("_unhandled_key_input"):
		target._unhandled_key_input(event)


func _run() -> void:
	for mode: Dictionary in SeeSawLauncher.MODES:
		check(ResourceLoader.exists(mode.scene), "Mode scene exists: " + mode.scene)

	var menu: SeeSawLauncher = load(SeeSawLauncher.PATH).instantiate()
	menu.change_scene = false
	root.add_child(menu)
	await _frames()
	var chosen: Array[String] = []
	menu.selected.connect(func(scene: String) -> void: chosen.append(scene))

	var head: Vector3 = menu._head.global_position
	check(menu.cards.size() == 2, "Two cards")
	for index in range(menu.cards.size()):
		var toward: Vector3 = (menu.cards[index].global_position - head).normalized()
		check(menu.card_at(head, toward) == index, "A ray at card %d hits it" % index)
		check(menu.cards[index].global_basis.z.dot(head - menu.cards[index].global_position) > 0.0, "Card %d faces the user" % index)
	check(menu.card_at(head, Vector3.UP) == -1, "A ray above the cards hits nothing")
	check(menu.card_at(head, Vector3.BACK) == -1, "A ray behind hits nothing")

	_key(menu, KEY_2)
	_key(menu, KEY_1)
	check(chosen == [SeeSawLauncher.MODES[1].scene, SeeSawLauncher.MODES[0].scene], "Keys 2 and 1 choose real world and virtual room: %s" % [chosen])
	menu.queue_free()
	await _frames()

	# Round trip through the real scene switch: menu -> Real world -> M -> menu.
	change_scene_to_file(SeeSawLauncher.PATH)
	await _frames()
	check(current_scene is SeeSawLauncher, "Menu opens as a scene")
	(current_scene as SeeSawLauncher).select(1)
	await _frames(5)
	check(current_scene is SeeSawCameraProbe, "Real world opens the camera probe")
	_key(current_scene, KEY_M)
	await _frames(5)
	check(current_scene is SeeSawLauncher, "M returns to the menu")
	(current_scene as SeeSawLauncher).select(0)
	await _frames(5)
	check(current_scene != null and current_scene.scene_file_path == SeeSawLauncher.MODES[0].scene, "Virtual room opens the UI preview")
	_key(current_scene, KEY_M)
	await _frames(5)
	check(current_scene is SeeSawLauncher, "M returns to the menu from the virtual room")

	print("Launcher checks: %s" % ("PASS" if errors == 0 else "FAIL (%d)" % errors))
	quit(0 if errors == 0 else 1)
