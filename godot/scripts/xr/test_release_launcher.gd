extends SceneTree
## Offline release-routing regression. Does not establish end-to-end backend acceptance.
var errors := 0

func _initialize() -> void:
	create_timer(45).timeout.connect(func() -> void:
		push_error("FAIL: release launcher timed out")
		quit(1))
	_run.call_deferred()

func check(ok: bool, detail: String) -> void:
	if not ok:
		errors += 1
		push_error("FAIL: " + detail)

func frames(count := 5) -> void:
	for index in range(count):
		await process_frame

func _run() -> void:
	var settings = load("res://scripts/network/runtime_settings.gd")
	check(settings.health_error({"status": "ok", "mode": "mock", "models": ["dino_vits16", "dinov2_vits14"]}, "mock").is_empty(), "Final pair rejected")
	for models in [["dinov2_vits14"], ["dino_vits16", "mock_model_b"], ["dino_vits16", "dino_vits16"], ["dino_vits16", "dinov2_vits14", "other"]]:
		check(not settings.health_error({"status": "ok", "mode": "mock", "models": models}, "mock").is_empty(), "Invalid pair accepted")
	check(not settings.health_error({"status": "ok", "mode": "mock", "models": ["dino_vits16", "dinov2_vits14"]}, "real").is_empty(), "Mock passed real gate")
	change_scene_to_file(SeeSawLauncher.PATH)
	await frames()
	check(current_scene.get_script() == load("res://scripts/xr/release_launcher.gd"), "Release menu adapter missing")
	current_scene.select(1)
	await frames()
	check(current_scene is SeeSawCameraProbe, "Camera route lost")
	check(current_scene.client.endpoint == settings.endpoint(), "Camera endpoint differs from release configuration")
	check(current_scene.client.allow_mock == (settings.backend_mode() == "mock"), "Camera mock mode differs")
	var event := InputEventKey.new()
	event.keycode = KEY_M
	event.pressed = true
	current_scene._unhandled_input(event)
	await frames()
	check(current_scene is SeeSawLauncher, "Camera return menu failed")
	current_scene.select(0)
	await frames()
	var main = current_scene
	check(main.scene_file_path == "res://scenes/MainXR.tscn", "Menu opened preview instead of G3")
	if main._g2 == null:
		check(false, "Release assembly did not initialize")
		quit(1)
		return
	check(main.get_node("WorldSlot").get_child_count() == 1, "Duplicate world assembly")
	check(main._g2.client.endpoint == settings.endpoint(), "Virtual endpoint differs")
	for scenario in ["living_room", "saloon", "street", "test_room"]:
		var before: String = main._g2.client.session_id
		main.demo.set_scenario(scenario)
		check(main.desktop.position.is_equal_approx(main.demo.start_position), "Scenario spawn ignored")
		check(main._g2.client.session_id != before, "Scenario session retained")
		await frames()
	check(main.rig.request_capture(main.desktop.global_transform), "Reset race capture rejected")
	main.reset_session()
	await frames(8)
	check(main.last_capture == null and not main._g2.is_busy(), "Reset accepted an old GPU readback")
	main._unhandled_input(event)
	await frames()
	check(current_scene is SeeSawLauncher, "G3 return menu failed")
	current_scene.select(0)
	await frames()
	check(current_scene._g2 != null, "Virtual re-entry failed")
	print("G3 release launcher: %s" % ("PASS" if errors == 0 else "FAIL"))
	quit(0 if errors == 0 else 1)
