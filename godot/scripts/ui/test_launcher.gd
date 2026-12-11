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


# Spec L: refined dark cards, one purple accent shown as an outline plus a 1 cm lift; honest copy; backend pill.
func _test_look_and_copy(menu: SeeSawLauncher) -> void:
	var texts := []
	for label in menu.find_children("*", "Label3D", true, false):
		texts.append((label as Label3D).text)
	check(texts.has("SeeSaw"), "The title is SeeSaw: %s" % [texts])
	check(texts.has("See how vision transformers group a scene"), "The subtitle says what the app does")
	check(str(SeeSawLauncher.MODES[1].detail).contains("window over the camera view"), "The real-world card says the groups are on a window, not on the room")
	_check_spelling(menu, "home")
	# Hover: an accent outline and a 1 cm lift toward the user; the fill keeps its color.
	var material := menu.cards[0].material_override as ShaderMaterial
	var fill: Color = material.get_shader_parameter("fill")
	var rest_z: float = menu.cards[0].position.z
	menu._set_hovered(0)
	check(material.get_shader_parameter("outline") == true, "The hovered card shows its outline")
	check((menu.cards[1].material_override as ShaderMaterial).get_shader_parameter("outline") == false, "Other cards show no outline")
	check(material.get_shader_parameter("fill") == fill, "Hover leaves the fill color unchanged")
	await create_timer(0.3).timeout
	check(is_equal_approx(menu.cards[0].position.z, rest_z + 0.01), "The hovered card moves 1 cm toward the user: %f" % (menu.cards[0].position.z - rest_z))
	await _shot("launcher_hover.png")
	var toward: Vector3 = (menu.cards[0].global_position - menu._head.global_position).normalized()
	check(menu.card_at(menu._head.global_position, toward) == 0, "A lifted card is still hit by the ray")
	menu._set_hovered(-1)
	await create_timer(0.3).timeout
	check(material.get_shader_parameter("outline") == false and is_equal_approx(menu.cards[0].position.z, rest_z), "Leaving the card drops it back")
	# Backend pill under the subtitle.
	menu.show_backend(true, {"mode": "real", "device": "cuda", "models": ["dino_vits16", "dinov2_vits14"]}, "http://127.0.0.1:8765/probe")
	check(menu.backend_label.text == "Backend ready · cuda · DINO v1, DINOv2", "The pill names device and models: %s" % menu.backend_label.text)
	menu.show_backend(false, {}, "")
	check(menu.backend_label.text.begins_with("Backend not reachable"), "The pill names the failure: %s" % menu.backend_label.text)


func _check_spelling(menu: SeeSawLauncher, page_name: String) -> void:
	var strings: Array = []
	for label in menu.find_children("*", "Label3D", true, false):
		strings.append((label as Label3D).text)
	for info: Dictionary in SeeSawLauncher.MODES + SeeSawLauncher.ROOMS:
		strings.append(info.detail)
	menu.xr_active = true
	strings.append(menu._hint())
	menu.xr_active = false
	for text: String in strings:
		check(not text.to_lower().contains("colour") and not text.to_lower().contains("recentre"), "US spelling on the %s page: %s" % [page_name, text])


## With SEESAW_SHOTS set (and a rendering driver, not --headless), saves the window to that folder.
func _shot(file_name: String) -> void:
	var folder := OS.get_environment("SEESAW_SHOTS")
	if folder.is_empty() or DisplayServer.get_name() == "headless":
		return
	await create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(folder.path_join(file_name))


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


# The controller ray stops at the card it points at, with a dot where it meets it; away from the cards it is
# a full-length line without a dot. The line hangs from the hand, so it stays on the controller.
func _test_pointer(menu: SeeSawLauncher, head: Vector3) -> void:
	var hand := Node3D.new()
	menu.add_child(hand)
	hand.global_position = head + Vector3(0.15, -0.3, 0)
	menu.attach_pointer(hand)
	var target: Vector3 = menu.cards[1].global_position + menu.cards[1].global_basis.x * 0.05
	hand.global_transform = Transform3D(Basis.looking_at(target - hand.global_position, Vector3.UP), hand.global_position)
	menu.point_with(hand.global_position, -hand.global_basis.z)
	var beam := menu.pointer_beam()
	var dot := menu.pointer_dot()
	var distance := hand.global_position.distance_to(target)
	check(menu.hovered == 1, "The ray hovers the card it points at")
	check(beam.get_parent() == hand and absf(beam.scale.z * SeeSawLauncher.BEAM_LENGTH - distance) < 0.002, "The line stops at the card: %.3f m for %.3f m" % [beam.scale.z * SeeSawLauncher.BEAM_LENGTH, distance])
	check(dot.visible and dot.global_position.distance_to(target) < 0.006, "A dot where the ray meets the card: %s vs %s" % [dot.global_position, target])
	menu.point_with(hand.global_position, Vector3.UP)
	check(menu.hovered == -1 and is_equal_approx(beam.scale.z, 1.0) and not dot.visible, "Away from the cards: the full line, no dot")
	hand.queue_free()


func _run() -> void:
	for mode: Dictionary in SeeSawLauncher.MODES:
		check(ResourceLoader.exists(mode.scene), "Mode scene exists: " + mode.scene)
	# Upload format: the third line of the backend file (tools/quest.sh backend <url> [fallback] [png|jpeg]).
	check(SeeSawLauncher.upload_format_from("http://a/probe\nhttp://b/probe\njpeg\n") == "jpeg", "Third line jpeg picks JPEG")
	check(SeeSawLauncher.upload_format_from("http://a/probe\n\npng") == "png", "Third line png picks PNG")
	check(SeeSawLauncher.upload_format_from("http://a/probe\nhttp://b/probe") == "jpeg", "No third line: JPEG, the default (faster, groups unchanged within jitter)")
	check(SeeSawLauncher.upload_format_from("http://a/probe\nhttp://b/probe\nwebp") == "jpeg", "Unknown formats: the JPEG default")
	check(SeeSawLauncher.upload_format_from("") == "jpeg", "No backend file text: the JPEG default")

	var menu: SeeSawLauncher = load(SeeSawLauncher.PATH).instantiate()
	menu.change_scene = false
	root.add_child(menu)
	await _frames()
	var chosen: Array[String] = []
	menu.selected.connect(func(scene: String) -> void: chosen.append(scene))

	var head: Vector3 = menu._head.global_position
	check(menu.cards.size() == 2, "Two cards")
	await _shot("launcher_home.png")
	await _test_look_and_copy(menu)
	for index in range(menu.cards.size()):
		var toward: Vector3 = (menu.cards[index].global_position - head).normalized()
		check(menu.card_at(head, toward) == index, "A ray at card %d hits it" % index)
		check(menu.cards[index].global_basis.z.dot(head - menu.cards[index].global_position) > 0.0, "Card %d faces the user" % index)
	check(menu.card_at(head, Vector3.UP) == -1, "A ray above the cards hits nothing")
	check(menu.card_at(head, Vector3.BACK) == -1, "A ray behind hits nothing")
	_test_pointer(menu, head)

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
		var material := (node as MeshInstance3D).material_override as ShaderMaterial
		if material != null and material.get_shader_parameter("picture") != null:
			pictures += 1
	check(pictures == SeeSawLauncher.ROOMS.size(), "Every room shows its preview picture (%d)" % pictures)
	_check_spelling(menu, "room picker")
	await _shot("launcher_rooms.png")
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
