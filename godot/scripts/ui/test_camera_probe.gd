extends SceneTree
## Y5 checks for scenes/CameraProbe.tscn against a running sidecar (SEESAW_ENDPOINT). Without a camera
## (desktop, CI) the scene uses its labeled TEST IMAGE, so this checks the crop, the probe, the result
## panel and the HUD; the camera path itself needs the headset (docs/camera-probe.md). Run through
## `python tools/test_ui_loop.py --test camera`. Needs a rendering driver. SEESAW_SHOTS saves a screenshot.

const TEST_IMAGE := "../sidecar/fixtures/images/image1.png"

var errors := 0


func check(condition: bool, description: String) -> void:
	if not condition:
		errors += 1
		push_error("FAIL: " + description)


func _initialize() -> void:
	create_timer(90.0).timeout.connect(func() -> void:
		push_error("FAIL: camera probe test timed out")
		quit(1))
	_run.call_deferred()


## Waits by time, not frames: an uncapped frame rate ends a frame budget before the 3 s camera fallback.
func _until(condition: Callable, seconds := 15.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await process_frame
	return condition.call()


func _run() -> void:
	# Pure helpers: centre square of a 4:3 frame, format choice, group colors and brightness.
	check(SeeSawCameraProbe.centre_crop(1280, 960).is_equal_approx(Vector4(0.125, 0, 0.75, 1)), "4:3 frame crops its centre square")
	check(SeeSawCameraProbe.centre_crop(480, 640).is_equal_approx(Vector4(0, 0.125, 1, 0.75)), "Portrait frame crops its centre square")
	check(SeeSawCameraProbe._pick_format([{"width": 320, "height": 240}, {"width": 1280, "height": 960}, {"width": 2560, "height": 1920}]) == 1,
		"Largest format up to 1280 wide is chosen")
	var labels := Image.create(2, 1, false, Image.FORMAT_L8)
	labels.set_pixel(1, 0, Color8(3, 0, 0))
	var colored := SeeSawCameraProbe.colorize(labels, [1.0, 0, 0, 0.0, 0, 0, 0, 0])
	check(colored.get_pixel(0, 0).is_equal_approx(Color(Color(SeeSawOverlay.PALETTE[0]).to_rgba32())), "Group 0 at full attention keeps its palette color")
	var dim: Color = SeeSawOverlay.PALETTE[3] * SeeSawCameraProbe.MIN_BRIGHTNESS
	check(absf(colored.get_pixel(1, 0).r - dim.r) < 0.01 and absf(colored.get_pixel(1, 0).g - dim.g) < 0.01, "Group 3 at zero attention is dimmed")

	# B's colors follow the A group each B group was matched to (the window's disagreement mode: test_window_lines.gd).
	var matched_colors := SeeSawCameraProbe.group_colors([1.0, 1.0, 0, 0, 0, 0, 0, 0], PackedInt32Array([0, 2, -1, -1, -1, -1, -1, -1]))
	check(matched_colors[1].is_equal_approx(SeeSawOverlay.PALETTE[2]) and matched_colors[0].is_equal_approx(SeeSawOverlay.PALETTE[0]), "B group 1 matched to A group 2 takes A's color")

	# D: the start menu's /health answer is reused at once, no check during scene load.
	SeeSawSession.reset()
	SeeSawSession.window_lens_radius = 0.9 # stored too large: clamped to this mode's range
	SeeSawSession.groups = 5               # chosen in a virtual room: the real world starts with it
	SeeSawSession.remember_health({"status": "ok", "mode": "mock", "device": "cpu", "models": ["dino_vits16", "dinov2_vits14"]}, "http://127.0.0.1:8765/probe")
	var probe: SeeSawCameraProbe = load("res://scenes/CameraProbe.tscn").instantiate()
	root.add_child(probe)
	check(probe.backend_ok and probe.card.backend.text.begins_with("Backend: MOCK"), "Cached health shows the backend at once: " + probe.card.backend.text)
	check(not probe.lens_enabled, "Real-world lens starts off")
	check(probe.entry_hint.visible and probe.entry_hint.text() == SeeSawEntryHint.DESKTOP_TEXT, "First entry shows the help hint (desktop: the H key)")
	check(probe.requested_models() == [SeeSawCameraProbe.MODEL_A], "Lens off: only model A is asked for")
	check(is_equal_approx(probe.lens_radius, 0.45), "Stored lens size is clamped to the real world's range: %s" % probe.lens_radius)
	check(probe.groups == 5 and probe.client.groups == 5, "Groups carried from the last mode: %s" % [probe.groups])
	probe.groups = "auto"
	probe.client.groups = "auto"
	var answered: Array = []
	probe.client.result_ready.connect(func(_id: String, response: Dictionary, _context: Dictionary) -> void:
		answered.append(response.results.map(func(item: Dictionary) -> String: return item.model_id)))
	check(await _until(func() -> bool: return probe.source_ready), "A source is ready (camera or test image)")
	var window: MeshInstance3D = probe._window
	var to_head: Vector3 = probe._head.global_position - window.global_position
	check(window.get_parent() == probe._head, "The window follows the head")
	check(window.global_basis.z.dot(to_head) > 0.0 and to_head.length() > 1.0, "The window faces the user, in front of the camera")
	var placement := SeeSawCameraProbe.window_in_camera("left", Vector2i(1280, 1280), Vector4(0, 0, 1, 1), 1.5)
	check(absf(placement.size.x - 1.5 * 1728.0 / 1157.836) < 0.01, "A full 1280 x 1280 frame spans the sensor's field of view: %s" % placement.size)
	check(SeeSawCameraProbe._pick_format([{"width": 1280, "height": 960}, {"width": 1280, "height": 1280}, {"width": 1728, "height": 1728}]) == 1,
		"The square whole-sensor format is preferred")
	var forward := -(SeeSawCameraProbe.camera_in_head("left").basis.z)
	check(forward.z < -0.95, "The passthrough camera looks forward: %s" % forward)
	# Android LENS_POSE_ROTATION rotates device (head) axes into camera axes (x right, y down, z forward): p' = R p.
	for side: String in ["left", "right"]:
		var q: Array = SeeSawCameraProbe.CALIBRATION[side].rotation
		var optical_axis := Basis(Quaternion(q[0], q[1], q[2], q[3]).normalized()) * -(SeeSawCameraProbe.camera_in_head(side).basis.z)
		check(optical_axis.distance_to(Vector3(0, 0, 1)) < 0.001, "The %s camera's pose follows LENS_POSE_ROTATION (device -> camera): %s" % [side, optical_axis])
	var camera := probe.source_name != "TEST IMAGE"
	await RenderingServer.frame_post_draw
	check(probe.view == SeeSawCameraProbe.LIVE, "Starts live")
	var views: Array[String] = []
	probe.view_changed.connect(func(value: String) -> void: views.append(value))
	check(await probe.probe(), "Probe is sent")
	check(await _until(func() -> bool: return probe.hud.probes_shown == 1 and probe.client.state == "idle"), "Result arrives")
	check(float(probe.client.last_timing.get("capture_to_submit_ms", 0.0)) >= 0.5, "Capture to submit counts the frame readback: %s" % probe.client.last_timing.get("capture_to_submit_ms"))
	check(views.size() >= 2 and views[0] == SeeSawCameraProbe.PROBING and probe.view == SeeSawCameraProbe.RESULT, "Live -> probing -> result: %s" % [views])
	check(probe._result_window.visible and probe._result_window.get_parent() == probe, "The result is pinned where it was captured")
	check(answered == [["dino_vits16"]] and probe.last_groups_b == null, "Lens off: model A only: %s" % [answered])
	check(not probe.window_lens_label.visible, "No lens label while the lens is off")
	# A: the lens on fills B for the picture on screen (same image, B only).
	var input_before: Image = probe.last_input
	probe.toggle_lens()
	check(probe.requested_models() == [SeeSawCameraProbe.MODEL_A, SeeSawCameraProbe.MODEL_B], "Lens on: A and B for the next probe")
	check(await _until(func() -> bool: return probe.last_groups_b != null and probe.client.state == "idle"), "Lens on: B arrives")
	check(answered.size() == 2 and answered[1] == ["dinov2_vits14"], "One B-only fill: %s" % [answered])
	check(probe.last_input == input_before and probe.view == SeeSawCameraProbe.RESULT, "The fill reuses the picture on screen and keeps the result view")
	check(probe.card.lens_label.visible, "Model B fills the lens")
	check(probe.window_lens_label.visible and probe.window_lens_label.text.begins_with("Inside: DINOv2"), "Lens label on the window: " + probe.window_lens_label.text)
	check(probe.window_lens_label.layers == 2, "Lens label only on layer 2")
	# Off and on again: B is kept, nothing fetched.
	probe.toggle_lens()
	check(not probe.window_lens_label.visible, "Lens off hides its label")
	probe.toggle_lens()
	for _i in range(20):
		await process_frame
	check(answered.size() == 2 and probe.last_groups_b != null, "Lens off and on again reuses B: %s" % [answered])
	check(probe.last_group_count >= 2 and probe.last_group_count <= 8, "Auto made 2..8 groups: %d" % probe.last_group_count)
	check(probe.card.bars.filter(func(bar: MeshInstance3D) -> bool: return bar.visible).size() == probe.last_group_count, "One bar per group used")
	probe.cycle_groups(1)
	check(probe.groups == 2 and probe.client.groups == 2, "Groups step from auto to 2")
	probe.cycle_groups(-1)
	probe.cycle_groups(-1)
	check(probe.groups == 8, "And back past auto to 8")
	probe.cycle_groups(1)
	var used_map := Image.create(3, 1, false, Image.FORMAT_L8)
	used_map.set_pixel(1, 0, Color8(5, 0, 0))
	check(SeeSawCameraProbe.used_groups(used_map) == PackedInt32Array([0, 5]), "Used groups are read from the label map")
	probe.toggle_follow()
	check(probe._result_window.get_parent() == probe._head, "The result can follow the head")
	probe.toggle_follow()
	var bars: Array = probe.card.bars
	var tallest := 0
	for group in range(8):
		if bars[group].scale.y > bars[tallest].scale.y:
			tallest = group
	check(bars.all(func(bar: MeshInstance3D) -> bool: return bar.visible), "Attention bars are shown with the result")
	check(is_equal_approx(float(probe.last_attention[tallest]), 1.0), "The tallest bar is the group with the most attention")
	probe.toggle_view()
	check(probe.view == SeeSawCameraProbe.LIVE and not bars[0].visible, "Toggle goes back to live")
	probe.toggle_view()
	check(probe.view == SeeSawCameraProbe.RESULT, "Toggle shows the last result again")
	# The lens works as in the virtual room: pin, disagreement mode, size.
	probe.toggle_lens_pin()
	check(probe.lens_pinned, "The lens can be pinned")
	probe.toggle_lens_pin()
	probe.toggle_disagreement()
	check(probe.disagreement and "differ" in probe.card.lens_label.text, "Disagreement mode is shown on the card: " + probe.card.lens_label.text)
	check(probe._result_material.get_shader_parameter("b_to_a") == probe.last_alignment.b_to_a, "The window has the B-to-A matching for the disagreement outline")
	probe.toggle_disagreement()
	probe.set_lens_radius(9.0)
	check(is_equal_approx(probe.lens_radius, 0.45), "Lens size is clamped")
	probe.set_lens_radius(0.15)
	check(probe.card.backend.text.begins_with("Backend:") and probe.card.backend_detail.text.begins_with("Last probe"), "The card shows the backend and the last probe: %s | %s" % [probe.card.backend.text, probe.card.backend_detail.text])
	probe.set_strength(2.0)
	check(is_equal_approx(probe.strength, 1.0), "Paint strength is clamped")
	probe.set_strength(0.0)
	check(is_equal_approx(probe.strength, 0.1) and is_equal_approx(SeeSawSession.paint_strength, 0.1), "Paint never goes fully off (10 %%): %s" % probe.strength)
	check(is_equal_approx(float(RenderingServer.shader_get_parameter_default(probe._result_material.shader.get_rid(), "agree_tint")), 0.10), "Agreeing lens parts get a faint tint")
	probe.set_strength(0.6)
	check(probe.hud.status_kind == "applied", "HUD shows it applied: " + probe.hud.status_text)
	check(probe.last_input != null and probe.last_input.get_size() == Vector2i(224, 224) and probe.last_input.get_format() == Image.FORMAT_RGB8, "Probe input is 224 x 224 RGB")
	check(probe.last_groups != null and probe.last_groups.get_size() == Vector2i(224, 224), "Groups image is shown")
	check(probe.client.last_applied.has(SeeSawCameraProbe.MODEL_A), "A shown result advances matching history")
	# Lens on during a probe's flight: the probe asks A and B (lens on), so no fill follows.
	var flight_before := answered.size()
	probe.toggle_lens()
	check(await probe.probe(), "Probe with the lens off")
	probe.toggle_lens()
	check(await _until(func() -> bool: return answered.size() >= flight_before + 2 and probe.client.state == "idle"), "A, then one fill, arrive")
	check(answered.slice(flight_before) == [["dino_vits16"], ["dinov2_vits14"]], "A-only, then one B-only fill: %s" % [answered.slice(flight_before)])
	# A newer A-only result drops the old B.
	probe.toggle_lens()
	check(await probe.probe(), "Probe with the lens off again")
	check(await _until(func() -> bool: return probe.client.state == "idle" and probe.view == SeeSawCameraProbe.RESULT), "Its result arrives")
	check(probe.last_groups_b == null, "A newer A-only result drops the old B")
	probe.toggle_lens()
	check(await _until(func() -> bool: return probe.last_groups_b != null and probe.client.state == "idle"), "And the lens fills again")
	# E: the settings line names a pending group count, ends with help, and has no unlabelled time.
	check(SeeSawInfoCard.groups_chip(5, 8) == "groups 5 (next probe)", "Pending group count")
	check(SeeSawInfoCard.groups_chip("auto", "auto") == "groups auto", "Group count in use")
	check(SeeSawInfoCard.help_chip(true) == "☰ help" and SeeSawInfoCard.help_chip(false) == "H: help", "Help chip")
	var chip_text: String = probe.card.chips.text
	check(chip_text.ends_with("H: help"), "The settings line ends with help: " + chip_text)
	check(RegEx.create_from_string("\\d\\.\\d\\d s").search(chip_text) == null, "No unlabelled time on the settings line: " + chip_text)
	probe.cycle_groups(1)
	check(chip_text.contains("groups") and "next probe" in probe.card.chips.text, "The card shows the pending count: " + probe.card.chips.text)
	probe.cycle_groups(-1)
	# B: timings on their own toggle (left stick click / T), shown above the card.
	check(not probe.card.hud.visible, "Timings start hidden")
	var t_key := InputEventKey.new()
	t_key.keycode = KEY_T
	t_key.pressed = true
	probe._unhandled_input(t_key)
	await process_frame
	check(probe.card.hud.visible, "T shows the timings")
	for _i in range(5):
		await process_frame
	check(probe.card.hud.position.y > SeeSawInfoCard.PAD, "Timings sit above the card's top edge: %s" % probe.card.hud.position)
	probe._unhandled_input(t_key)
	check(not probe.card.hud.visible, "T hides them again")

	# B: ☰ opens help; while it is open the trigger does not probe, grip still changes groups.
	probe._on_button("menu_button", "left")
	check(probe.help.is_open and probe.help.mode == "real", "☰ opens the real world's help")
	check(not probe.entry_hint.visible or probe.entry_hint._tween != null, "☰ dismisses the hint")
	var shown_count: int = probe.hud.probes_shown
	probe._on_button("trigger_click", "right")
	for _i in range(30):
		await process_frame
	check(probe.hud.probes_shown == shown_count and probe.client.state == "idle", "No probe while help is open")
	var groups_now: Variant = probe.groups
	probe._on_button("grip_click", "right")
	check(str(probe.groups) != str(groups_now), "Grip still works with help open")
	probe.cycle_groups(-1)
	probe._on_button("menu_button", "left")
	check(not probe.help.is_open, "☰ closes help")

	# C: the right trigger on a card tab presses it and does not probe.
	probe.navigate = false
	var tabs_pressed: Array[String] = []
	probe.card.tab_pressed.connect(func(name: String) -> void: tabs_pressed.append(name))
	probe.card.set_tabs(["Menu"])
	probe.card.set_hovered_tab("Menu")
	var probes_at_tab: int = probe.hud.probes_shown
	probe._on_button("trigger_click", "right")
	for _i in range(30):
		await process_frame
	check(tabs_pressed == ["Menu"] and probe.last_tab == "Menu", "The trigger presses the pointed tab: %s" % [tabs_pressed])
	check(probe.hud.probes_shown == probes_at_tab and probe.client.state == "idle", "And does not probe")
	probe.card.set_hovered_tab("")

	# D: a failed check is cleared by the next successful probe.
	probe._on_backend_checked(false, {}, probe.client.endpoint)
	check(not probe.backend_ok and "not reachable" in probe.card.backend.text and "cable" in probe.card.backend.text, "Failure names the addresses: " + probe.card.backend.text)
	var shown_before: int = probe.hud.probes_shown
	check(await probe.probe(), "Probe is sent while the backend looked down")
	check(await _until(func() -> bool: return probe.hud.probes_shown == shown_before + 1 and probe.client.state == "idle"), "Its result arrives")
	check(await _until(func() -> bool: return probe.backend_ok and not "not reachable" in probe.card.backend.text), "Late success clears the error: " + probe.card.backend.text)
	if not camera:
		# The sent pixels are the test image itself (224 x 224, so the crop is the whole image).
		var reference := Image.load_from_file(ProjectSettings.globalize_path("res://").path_join(TEST_IMAGE))
		reference.convert(Image.FORMAT_RGB8)
		var worst := 0.0
		for point: Vector2i in [Vector2i(10, 10), Vector2i(112, 112), Vector2i(200, 30), Vector2i(30, 200)]:
			var a := reference.get_pixelv(point)
			var b := probe.last_input.get_pixelv(point)
			worst = maxf(worst, maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b))))
		check(worst < 0.03, "Sent pixels match the test image, not flipped (worst difference %.3f)" % worst)
	var folder := OS.get_environment("SEESAW_SHOTS")
	if not folder.is_empty():
		for _i in range(5):
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(folder.path_join("camera_probe.png"))

	# Reserve capture before the first await: a fill and another trigger cannot steal it.
	probe.lens_enabled = false
	probe.last_groups_b = null
	probe.probe() # deliberately not awaited; now suspended at frame_post_draw
	check(probe._capturing, "Readback reserves the client immediately")
	check(not await probe.probe(), "Second trigger during readback is rejected")
	probe.toggle_lens()
	check(probe.client.state == "idle" and probe._fill_after_flight, "Lens fill waits for reserved capture")
	check(await _until(func() -> bool: return not probe._capturing and probe.client.state == "idle" and probe.last_groups_b != null), "Capture and lens finish without a refused probe")
	print("CameraProbe checks (%s): %s" % [probe.source_name, "PASS" if errors == 0 else "FAIL (%d)" % errors])
	probe.queue_free()
	await process_frame
	quit(0 if errors == 0 else 1)
