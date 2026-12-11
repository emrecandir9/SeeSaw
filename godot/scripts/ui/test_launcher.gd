extends SceneTree
## Start-menu checks: the cards are hit by a pointing ray, keys and clicks choose a mode, the virtual room opens
## the room picker (4 rooms with previews and a Back card), the chosen room opens, and Backspace / M bring the
## user back to the picker / the menu. Exits nonzero on failure.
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
	# Upload format: the third line of the backend file (tools/quest.sh backend <url> [fallback] [png|jpeg]).
	check(SeeSawLauncher.upload_format_from("http://a/probe\nhttp://b/probe\njpeg\n") == "jpeg", "Third line jpeg picks JPEG")
	check(SeeSawLauncher.upload_format_from("http://a/probe\n\npng") == "png", "Third line png picks PNG")
	check(SeeSawLauncher.upload_format_from("http://a/probe\nhttp://b/probe") == "png", "No third line keeps PNG")
	check(SeeSawLauncher.upload_format_from("http://a/probe\nhttp://b/probe\nwebp") == "png", "Unknown formats keep PNG")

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
	check(chosen == [SeeSawLauncher.MODES[1].scene], "Key 2 chooses the real world: %s" % [chosen])
	_key(menu, KEY_1)
	await _frames()
	check(menu.page == "rooms" and chosen.size() == 1, "Key 1 opens the room picker, not a scene yet")
	check(menu.cards.size() == SeeSawLauncher.ROOMS.size() + 1, "One card per room and a Back card")
	for index in range(menu.cards.size()):
		var toward: Vector3 = (menu.cards[index].global_position - head).normalized()
		check(menu.card_at(head, toward) == index, "A ray at room card %d hits it" % index)
	var pictures := 0
	for node in menu.find_children("*", "MeshInstance3D", true, false):
		var material := (node as MeshInstance3D).material_override as StandardMaterial3D
		if material != null and material.albedo_texture != null:
			pictures += 1
	check(pictures == SeeSawLauncher.ROOMS.size(), "Every room shows its preview picture (%d)" % pictures)
	for info: Dictionary in SeeSawLauncher.ROOMS:
		check(SeeSawSceneBuilder.NAMES.has(info.scenario), "Room %s is a DemoWorld scenario" % info.scenario)
	menu.select(SeeSawLauncher.ROOMS.size())
	await _frames()
	check(menu.page == "home" and menu.cards.size() == 2, "The Back card returns to the first page")
	menu.show_page("rooms")
	_key(menu, KEY_BACKSPACE)
	check(menu.page == "home", "Backspace returns to the first page")
	menu.show_page("rooms")
	_key(menu, KEY_3)
	check(chosen.back() == SeeSawLauncher.ROOM_SCENE and SeeSawLauncher.room == "saloon", "Key 3 opens the saloon: %s" % SeeSawLauncher.room)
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
	await _frames(2)
	check((current_scene as SeeSawLauncher).page == "rooms", "Virtual room opens the room picker")
	(current_scene as SeeSawLauncher).select(1)
	await _frames(5)
	check(current_scene != null and current_scene.scene_file_path == SeeSawLauncher.ROOM_SCENE, "A room opens the UI preview")
	check(current_scene.get("demo") != null and current_scene.demo.scenario == "living_room", "The chosen room is loaded")
	check(current_scene.find_child("NavigationButtons", true, false) != null, "The room has on-screen back buttons")
	_key(current_scene, KEY_BACKSPACE)
	await _frames(5)
	check(current_scene is SeeSawLauncher and (current_scene as SeeSawLauncher).page == "rooms", "Backspace returns to the room picker")
	(current_scene as SeeSawLauncher).select(0)
	await _frames(5)
	_key(current_scene, KEY_M)
	await _frames(5)
	check(current_scene is SeeSawLauncher and (current_scene as SeeSawLauncher).page == "home", "M returns to the first page from a room")

	print("Launcher checks: %s" % ("PASS" if errors == 0 else "FAIL (%d)" % errors))
	quit(0 if errors == 0 else 1)
