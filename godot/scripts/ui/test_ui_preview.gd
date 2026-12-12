extends SceneTree
## Y1/Y2 end-to-end check of scenes/UIPreview.tscn against a running sidecar (SEESAW_ENDPOINT): the
## backend's models reach the lens, a capture is painted and timed on the HUD, the lens adds model B to
## the next probe and both layers are painted (and can be aligned for the disagreement mode), reset clears
## everything. Run through tools/test_ui_loop.py, which starts the mock sidecar. Needs a rendering driver
## (not --headless). Set SEESAW_SHOTS to a folder to save screenshots.

var errors := 0
var preview: Node3D


func check(condition: bool, description: String) -> void:
	if not condition:
		errors += 1
		push_error("FAIL: " + description)


func _initialize() -> void:
	create_timer(120.0).timeout.connect(func() -> void:
		push_error("FAIL: UI preview test timed out")
		quit(1))
	_run.call_deferred()


func _until(condition: Callable, frames := 600) -> bool:
	for _i in range(frames):
		if condition.call():
			return true
		await process_frame
	return false


func _probe() -> bool:
	var head: Camera3D = preview.main.get_node("DesktopHead")
	var shown: int = preview.hud.probes_shown
	if not preview.main.get_node("CaptureRig").request_capture(head.global_transform, preview.main.aim_hit):
		return false
	return await _until(func() -> bool: return preview.hud.probes_shown > shown and preview.client.state == "idle")


func _shot(name: String) -> void:
	var folder := OS.get_environment("SEESAW_SHOTS")
	if folder.is_empty():
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(folder.path_join(name))


func _run() -> void:
	# D: the start menu's /health answer is reused at once, no check during scene load.
	SeeSawSession.reset()
	SeeSawSession.remember_health({"status": "ok", "mode": "mock", "device": "cpu", "models": ["dino_vits16", "dinov2_vits14"]}, "http://127.0.0.1:8765/probe")
	preview = load("res://scenes/UIPreview.tscn").instantiate()
	root.add_child(preview)
	check(not preview.backend_models.is_empty() and preview.card.backend.text.begins_with("Backend: MOCK"), "Cached health shows the backend at once: " + preview.card.backend.text)
	check(preview.entry_hint.visible and preview.entry_hint.text() == SeeSawEntryHint.DESKTOP_TEXT, "First entry shows the help hint (desktop: the H key)")
	check(await _until(func() -> bool: return preview.demo.depth_provider.calibrated and not preview.backend_models.is_empty()),
		"Depth calibrated and backend models fetched")
	var answered: Array = [] # model IDs of each result, in order
	preview.client.result_ready.connect(func(_id: String, response: Dictionary, _context: Dictionary) -> void:
		answered.append(response.results.map(func(item: Dictionary) -> String: return item.model_id)))
	var has_b: bool = "dinov2_vits14" in preview.backend_models
	check(preview.lens.model_b == ("dinov2_vits14" if has_b else ""), "Model B comes from the backend: '%s'" % preview.lens.model_b)
	await _shot("preview_ready.png")

	check(await _probe(), "First probe completes")
	check(preview.demo.overlay.has_layer(&"a") and not preview.demo.overlay.has_layer(&"b"), "Lens off: model A painted, no B")
	check(preview.hud.status_kind == "applied" and preview.hud.probes_shown == 1, "HUD shows the applied probe: " + preview.hud.status_text)
	check(preview.client.last_applied.has("dino_vits16"), "Applied result advances model A's matching history")
	await _shot("preview_probe_a.png")

	check(answered.back() == ["dino_vits16"], "Lens off: only model A is asked for: %s" % [answered])
	if has_b:
		# A: turning the lens on fills it with B for the picture already on screen, nothing else.
		var before := answered.size()
		preview.lens.toggle()
		check(preview.card.help.text.contains("Filling the lens"), "The card says the lens is filling: " + preview.card.help.text)
		check(not preview.card.title.text.begins_with("Looking"), "The title does not switch to Looking for a fill: " + preview.card.title.text)
		check(await _until(func() -> bool: return preview.demo.overlay.has_layer(&"b") and preview.client.state == "idle"), "Lens on: B arrives")
		check(answered.size() == before + 1 and answered.back() == ["dinov2_vits14"], "One B-only request: %s" % [answered.slice(before)])
		check(preview.demo.overlay.layer_info(&"b").capture_id == preview.demo.overlay.layer_info(&"a").capture_id, "B is for A's capture")
		check(preview.demo.overlay.has_layer(&"a") and preview.demo.overlay.has_layer(&"b"), "Lens on: both models painted")
		var timings: Label3D = preview.hud.get_node("Panel/Timings")
		check(timings.text.contains("B dinov2_vits14") or timings.text.contains("B · DINOv2"), "HUD lists model B as B")
		await _shot("preview_lens.png")
		# Optional disagreement mode: A and B of this probe share a capture, so they can be aligned.
		preview.lens.set_disagreement(true)
		var alignment: Dictionary = preview.demo.overlay.alignment()
		check(alignment.ready and alignment.agreement > 0.0 and alignment.agreement <= 1.0, "Lens on: A and B of one probe are aligned: %s" % [alignment])
		print("A/B agreement on this capture: %.1f %%, b_to_a %s" % [alignment.agreement * 100.0, alignment.b_to_a])
		await _shot("preview_disagreement.png")
		preview.lens.set_disagreement(false)
		# Off and on again: B is kept for this capture, nothing is fetched.
		before = answered.size()
		preview.lens.toggle()
		preview.lens.toggle()
		for _i in range(30):
			await process_frame
		check(answered.size() == before and preview.demo.overlay.has_layer(&"b"), "Lens off and on again reuses B: %s" % [answered.slice(before)])
		# Lens on during a probe's flight: one B-only fill after the A result, never two requests at once.
		preview.lens.toggle()
		before = answered.size()
		var head: Camera3D = preview.main.get_node("DesktopHead")
		check(preview.main.get_node("CaptureRig").request_capture(head.global_transform, preview.main.aim_hit), "Capture for the flight test")
		check(await _until(func() -> bool: return preview.client.state == "requesting"), "The A probe is in flight")
		preview.lens.toggle()
		check(await _until(func() -> bool: return answered.size() >= before + 2 and preview.client.state == "idle"), "A, then the fill, arrive")
		check(answered.slice(before) == [["dino_vits16"], ["dinov2_vits14"]], "A-only, then one B-only fill: %s" % [answered.slice(before)])
		check(preview.demo.overlay.layer_info(&"b").capture_id == preview.demo.overlay.layer_info(&"a").capture_id, "The fill is for the new capture")
		# A new A-only probe drops B: it belonged to an older capture.
		preview.lens.toggle()
		check(await _probe(), "Probe with the lens off")
		check(not preview.demo.overlay.has_layer(&"b"), "A newer A-only result drops the old B")

	# E: the settings line names a pending group count, ends with help, and has no unlabelled time.
	check(SeeSawInfoCard.groups_chip(5, 8) == "groups 5 (next probe)", "Pending group count")
	check(SeeSawInfoCard.groups_chip("auto", "auto") == "groups auto", "Group count in use")
	check(SeeSawInfoCard.help_chip(true) == "☰ help" and SeeSawInfoCard.help_chip(false) == "H: help", "Help chip")
	var chip_text: String = preview.card.chips.text
	check(chip_text.ends_with("H: help"), "The settings line ends with help: " + chip_text)
	check(RegEx.create_from_string("\\d\\.\\d\\d s").search(chip_text) == null, "No unlabelled time on the settings line: " + chip_text)
	preview.cycle_groups(1)
	check(chip_text.contains("groups") and "next probe" in preview.card.chips.text, "The card shows the pending count: " + preview.card.chips.text)
	preview.cycle_groups(-1)
	# B: timings on their own toggle (left stick click / T), shown above the card.
	check(not preview.card.hud.visible, "Timings start hidden")
	var t_key := InputEventKey.new()
	t_key.keycode = KEY_T
	t_key.pressed = true
	preview._unhandled_key_input(t_key)
	await process_frame
	check(preview.card.hud.visible, "T shows the timings")
	for _i in range(5):
		await process_frame
	check(preview.card.hud.position.y > SeeSawInfoCard.PAD, "Timings sit above the card's top edge: %s" % preview.card.hud.position)
	preview._unhandled_key_input(t_key)
	check(not preview.card.hud.visible, "T hides them again")
	await _shot("preview_card_tabs.png")

	# B: ☰ opens help; while it is open the trigger does not probe, grip still changes groups.
	preview._on_left_button("menu_button")
	check(preview.help.is_open and preview.help.mode == "virtual", "☰ opens the virtual room's help")
	await _shot("preview_help.png")
	var probes_before: int = preview.hud.probes_shown
	var head_node: Camera3D = preview.main.get_node("DesktopHead")
	preview.main.get_node("CaptureRig").request_capture(head_node.global_transform, preview.main.aim_hit)
	for _i in range(60):
		await process_frame
	check(preview.hud.probes_shown == probes_before and preview.client.state == "idle", "No probe while help is open")
	var groups_before: Variant = preview.groups
	preview.cycle_groups(1)
	check(str(preview.groups) != str(groups_before), "Grip still works with help open")
	preview.cycle_groups(-1)
	preview._on_left_button("menu_button")
	check(not preview.help.is_open, "☰ closes help")
	var h_key := InputEventKey.new()
	h_key.keycode = KEY_H
	h_key.pressed = true
	preview._unhandled_key_input(h_key)
	check(preview.help.is_open, "H opens help on the desktop")
	preview._unhandled_key_input(h_key)
	check(not preview.help.is_open, "H closes it")

	# C: the right trigger on a card tab presses it and does not probe.
	preview.navigate = false
	var tabs_pressed: Array[String] = []
	preview.card.tab_pressed.connect(func(name: String) -> void: tabs_pressed.append(name))
	preview.card.set_tabs(["Rooms", "Menu"])
	preview.card.set_hovered_tab("Menu")
	var probes_at_tab: int = preview.hud.probes_shown
	preview._on_right_button("trigger_click")
	preview.main.get_node("CaptureRig").request_capture(head_node.global_transform, preview.main.aim_hit) # MainXR's capture for the same press
	for _i in range(60):
		await process_frame
	check(tabs_pressed == ["Menu"] and preview.last_tab == "Menu", "The trigger presses the pointed tab: %s" % [tabs_pressed])
	check(preview.hud.probes_shown == probes_at_tab and preview.client.state == "idle", "And does not probe")
	preview.card.set_hovered_tab("")
	check(await _probe(), "Away from the tabs the trigger probes again")
	# In the rooms the right hand also draws the orange aiming beam, which runs on to the room behind the card.
	# Over a card tab it hides, so only the short line to the tab shows, as in the real world.
	var tab_centre: Vector3 = preview.card.tab_position("Menu")
	var in_front: Vector3 = tab_centre + preview.card.global_basis.z * 0.4
	preview.point_with(in_front, (tab_centre - in_front).normalized())
	check(preview.card.hovered_tab == "Menu" and preview.main.aim_beam_hidden, "Pointing at a tab hides the room's aiming beam")
	var card_size: Vector2 = preview.card.card_size()
	var card_body: Vector3 = preview.card.global_transform * Vector3(card_size.x * 0.5 - SeeSawInfoCard.PAD, -card_size.y * 0.5 + SeeSawInfoCard.PAD, 0)
	preview.point_with(in_front, (card_body - in_front).normalized(), 1.0)
	check(preview.card.hovered_tab == "" and preview.main.aim_beam_hidden, "Pointing at the card body also hides the beam (the pointer shows instead)")
	preview.point_with(in_front, Vector3.UP, 1.0)
	check(preview.card.hovered_tab == "" and not preview.main.aim_beam_hidden, "Pointing away shows the beam again")
	# The room's aiming beam ends in a dot on the surface it hits (attached to the hand, like the beam); with
	# nothing hit it runs 3 m without a dot.
	if preview.main.get("_aim_beam") == null:
		preview.main._add_xr_markers()
	preview.main._aim_beam.visible = true # tracked, as on the headset
	preview.main.place_aim_beam(1.5, true)
	var aim_dot: MeshInstance3D = preview.main.aim_dot()
	check(aim_dot.get_parent() == preview.main.right and aim_dot.position.is_equal_approx(Vector3(0, 0, -1.5)) and aim_dot.visible, "The room beam ends in a dot on the surface: %s" % aim_dot.position)
	preview.main.place_aim_beam(3.0, false)
	check(not aim_dot.visible, "With nothing hit, no dot")
	preview._on_left_button("menu_button")
	check(preview.help.is_open, "☰ opens help, it does not navigate")
	preview._on_left_button("menu_button")

	# D0: a re-check fails after an earlier success (models known): the next successful probe clears the error.
	preview._on_backend_checked(false, {}, preview.client.endpoint)
	check(not preview.backend_models.is_empty() and "not reachable" in preview.card.backend.text, "Failed re-check with models still known")
	check(await _probe(), "The probe goes through while the card shows the failure")
	check(preview.main.last_capture.rgb != null and preview.main.last_capture._png.is_empty(), "The capture path no longer encodes a PNG per probe (the client encodes the upload)")
	# A mock reply always rewrites the line as MOCK, so check what a real reply relies on: the card has its
	# health back (a real reply only rewrites the line from it).
	var cleared := false
	for _i in range(300):
		await process_frame
		if not preview.card._health.is_empty():
			cleared = true
			break
	check(cleared, "A successful probe re-checks the backend, so the stale error clears in real mode too")

	# D: a trigger press while the backend is unknown is queued, sent once the check answers, and clears the error.
	preview.backend_models = []
	preview._on_backend_checked(false, {}, preview.client.endpoint)
	check("not reachable" in preview.card.backend.text and "cable" in preview.card.backend.text, "Failure names the addresses: " + preview.card.backend.text)
	var shown_before: int = preview.hud.probes_shown
	check(await _probe(), "A probe while the backend is unknown is queued and sent")
	check(preview.hud.probes_shown == shown_before + 1, "Exactly one probe was sent: %d" % (preview.hud.probes_shown - shown_before))
	check(not preview.backend_models.is_empty() and not "not reachable" in preview.card.backend.text, "Late success clears the error: " + preview.card.backend.text)

	var key := InputEventKey.new()
	key.keycode = KEY_R
	key.pressed = true
	preview._unhandled_key_input(key)
	await process_frame
	check(not preview.demo.overlay.has_layer(&"a") and not preview.demo.overlay.has_layer(&"b"), "R clears the overlay")
	check(preview.hud.status_kind == "reset", "HUD shows the reset")
	check(preview._last_capture.is_empty() and preview._sent_capture.is_empty() and not preview._filling and not preview._fill_after_flight, "Reset clears capture and fill state")
	preview.lens.set_enabled(false)
	var after_reset := answered.size()
	preview.lens.set_enabled(true)
	for _i in range(10):
		await process_frame
	check(answered.size() == after_reset and not preview.demo.overlay.has_layer(&"b"), "Reset then lens cannot resurrect an old capture")
	preview._on_capture(preview.main.last_capture)
	check(preview.client.state == "idle", "Capture predating reset is rejected")


	# H: settings carry into the next room; the lens always starts off.
	preview.cycle_groups(1)
	var chosen_groups: Variant = preview.groups
	preview.lens.set_radius(0.2)
	preview.lens.set_disagreement(true)
	preview.lens.set_enabled(true)
	preview.queue_free()
	await process_frame
	preview = load("res://scenes/UIPreview.tscn").instantiate()
	root.add_child(preview)
	await process_frame
	check(preview.groups == chosen_groups and preview.client.groups == chosen_groups, "Groups carried: %s" % [preview.groups])
	check(is_equal_approx(preview.lens.radius, 0.2) and preview.lens.disagreement, "Lens size and disagreement carried")
	check(not preview.lens.enabled, "The lens starts off in the next room")
	check(not preview.entry_hint.visible, "The help hint shows only the first time")
	print("UIPreview checks (%s): %s" % ["models A and B" if has_b else "model A only", "PASS" if errors == 0 else "FAIL (%d)" % errors])
	preview.queue_free()
	await process_frame
	quit(0 if errors == 0 else 1)
