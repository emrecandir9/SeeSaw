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


func _until(condition: Callable, frames := 900) -> bool:
	for _i in range(frames):
		if condition.call():
			return true
		await process_frame
	return false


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

	var probe: SeeSawCameraProbe = load("res://scenes/CameraProbe.tscn").instantiate()
	root.add_child(probe)
	check(await _until(func() -> bool: return probe.source_ready), "A source is ready (camera or test image)")
	var board: Node3D = probe._board
	var to_head: Vector3 = probe._head.global_position - board.global_position
	check(board.global_basis.z.dot(to_head) > 0.0, "The panels face the user")
	var camera := probe.source_name != "TEST IMAGE"
	await RenderingServer.frame_post_draw
	check(probe.view == SeeSawCameraProbe.LIVE, "Starts live")
	var views: Array[String] = []
	probe.view_changed.connect(func(value: String) -> void: views.append(value))
	check(await probe.probe(), "Probe is sent")
	check(await _until(func() -> bool: return probe.hud.probes_shown == 1 and probe.client.state == "idle"), "Result arrives")
	check(views.size() >= 2 and views[0] == SeeSawCameraProbe.PROBING and probe.view == SeeSawCameraProbe.RESULT, "Live -> probing -> result: %s" % [views])
	var bars: Array = probe._bars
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
	probe.set_strength(2.0)
	check(is_equal_approx(probe.strength, 1.0), "Paint strength is clamped")
	probe.set_strength(0.6)
	check(probe.hud.status_kind == "applied", "HUD shows it applied: " + probe.hud.status_text)
	check(probe.last_input != null and probe.last_input.get_size() == Vector2i(224, 224) and probe.last_input.get_format() == Image.FORMAT_RGB8, "Probe input is 224 x 224 RGB")
	check(probe.last_groups != null and probe.last_groups.get_size() == Vector2i(224, 224), "Groups image is shown")
	check(probe.client.last_applied.has(SeeSawCameraProbe.MODEL_A), "A shown result advances matching history")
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
	print("CameraProbe checks (%s): %s" % [probe.source_name, "PASS" if errors == 0 else "FAIL (%d)" % errors])
	probe.queue_free()
	await process_frame
	quit(0 if errors == 0 else 1)
