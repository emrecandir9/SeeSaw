extends SceneTree
## Runs the actual MainXR assembly, not a separately wired transport fixture.
## Use a rendered run with -- --desktop --g2-mock (or --g2-real).
var failures := 0

func _initialize() -> void:
	create_timer(180).timeout.connect(func() -> void:
		push_error("G3 acceptance timed out")
		quit(1))
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _run() -> void:
	# Rendered acceptance needs a drawable window, including after a minimized run.
	root.mode = Window.MODE_WINDOWED
	root.show()
	var settings = load("res://scripts/network/runtime_settings.gd")
	check(settings.health_error({"status": "ok", "mode": "mock", "models": ["dino_vits16", "dinov2_vits14"]}, "mock").is_empty(), "Final pair rejected")
	for models in [["dinov2_vits14"], ["dino_vits16", "mock_model_b"], ["dino_vits16", "dino_vits16"], ["dino_vits16", "dinov2_vits14", "other"]]:
		check(not settings.health_error({"status": "ok", "mode": "mock", "models": models}, "mock").is_empty(), "Invalid release model list accepted")
	check(not settings.health_error({"status": "ok", "mode": "mock", "models": ["dino_vits16", "dinov2_vits14"]}, "real").is_empty(), "Mock passed real gate")
	change_scene_to_file(SeeSawLauncher.PATH)
	await frames()
	check(current_scene.get_script() == load("res://scripts/xr/release_launcher.gd"), "Menu release adapter missing")
	current_scene.select(1)
	await frames(8)
	check(current_scene is SeeSawCameraProbe, "Camera mode lost from launcher")
	var menu_key := InputEventKey.new()
	menu_key.keycode = KEY_M
	menu_key.pressed = true
	current_scene._unhandled_input(menu_key)
	await frames(8)
	check(current_scene is SeeSawLauncher, "Camera return menu failed")
	current_scene.select(0)
	await frames(8)
	var main = current_scene
	check(main.scene_file_path == "res://scenes/MainXR.tscn", "Launcher did not open G3")
	if main._g2 == null:
		push_error("Select --g2-mock or --g2-real")
		quit(1)
		return
	var deadline := Time.get_ticks_msec() + 15000
	while not main.demo.depth_provider.calibrated and Time.get_ticks_msec() < deadline:
		await process_frame
	check(main.demo.depth_provider.calibrated, "Depth calibration failed")
	if not main.demo.depth_provider.calibrated:
		push_error("Rendering unavailable: window mode=%s, frames drawn=%d" % [root.mode, Engine.get_frames_drawn()])
		quit(1)
		return
	var bridge = main._g2
	deadline = Time.get_ticks_msec() + 5000
	while not bridge.backend_ready and Time.get_ticks_msec() < deadline:
		await process_frame
	check(bridge.backend_ready, "Backend discovery failed")
	if not bridge.backend_ready:
		quit(1)
		return
	check(main.lens.model_a == "dino_vits16" and main.lens.model_b == "dinov2_vits14", "Final model slots reversed")
	for index in range(10):
		var previous: Dictionary = bridge.client.last_applied.duplicate()
		check(main.rig.request_capture(main.desktop.global_transform), "Capture rejected")
		deadline = Time.get_ticks_msec() + 30000
		var inference_frames := 0
		while (main.rig.busy or bridge.is_busy()) and Time.get_ticks_msec() < deadline:
			if bridge.is_busy():
				inference_frames += 1
			await process_frame
		if "--g2-mock" in OS.get_cmdline_user_args():
			check(inference_frames > 1, "Main loop did not advance during delayed mock inference")
		check(not bridge.is_busy(), "Backend timed out")
		check(not bridge.client.last_applied.is_empty(), "Spatial result was not acknowledged")
		check(bridge.client.last_applied != previous, "Matching history did not advance")
		check(main.last_capture != null and main.last_capture.projection_ready(), "Missing frozen depth")
		print("G3 integrated probe %d complete" % (index + 1))
	check(main.hud.probes_shown == 10, "HUD did not receive every result")
	check(main.hud.status_kind == "applied", "HUD did not show applied state")
	if not main.lens.model_b.is_empty():
		main.lens.set_enabled(true)
		await process_frame
		await capture_and_wait(main)
		check(main.demo.overlay.has_layer(SeeSawOverlay.SLOT_B), "Paired result did not fill B")
		check(bridge.client.last_applied.get(main.lens.model_a) == bridge.client.last_applied.get(main.lens.model_b), "Models did not share one capture/probe")
		var before: Dictionary = bridge.client.last_applied.duplicate()
		check(main.rig.request_capture(main.desktop.global_transform), "Stale-pair capture rejected")
		deadline = Time.get_ticks_msec() + 5000
		while bridge.client.state == "idle" and Time.get_ticks_msec() < deadline:
			await process_frame
		main.lens.set_enabled(false)
		deadline = Time.get_ticks_msec() + 10000
		while bridge.is_busy() and Time.get_ticks_msec() < deadline:
			await process_frame
		check(bridge.client.last_applied == before, "Late lens reply advanced history")
		check(not main.demo.overlay.has_layer(SeeSawOverlay.SLOT_B), "Late reply restored cleared B")
		main.lens.set_enabled(true)
		check(not main.demo.overlay.has_layer(SeeSawOverlay.SLOT_B), "Re-enabled lens reused old B")
		await capture_and_wait(main)
		check(main.demo.overlay.has_layer(SeeSawOverlay.SLOT_B), "Fresh paired retry failed")
	else:
		main.lens.set_enabled(true)
		check(main.lens.requested_models() == [bridge.MODEL_A], "Unavailable real B was requested")
		main.lens.set_enabled(false)
	# A disconnected backend must retain the applied overlay and matching history.
	var endpoint: String = bridge.client.endpoint
	var retained: Dictionary = bridge.client.last_applied.duplicate()
	var layer: Dictionary = main.demo.overlay.layer_info().duplicate()
	bridge.client.endpoint = "http://127.0.0.1:1/probe"
	bridge.client.timeout_seconds = 1.0
	check(main.rig.request_capture(main.desktop.global_transform), "Failure capture rejected")
	deadline = Time.get_ticks_msec() + 3000
	while (main.rig.busy or bridge.is_busy()) and Time.get_ticks_msec() < deadline:
		await process_frame
	# Connection refusal may be immediate; responsiveness is checked during delayed inference above.
	check(not bridge.is_busy(), "Failed request did not return to idle")
	check(bridge.client.last_applied == retained, "Failure changed matching history")
	check(main.demo.overlay.layer_info() == layer, "Failure changed overlay")
	check(main.hud.status_kind == "error", "HUD did not show backend failure")
	bridge.client.endpoint = endpoint
	bridge.client.timeout_seconds = 15.0
	check(main.rig.request_capture(main.desktop.global_transform), "Retry capture rejected")
	deadline = Time.get_ticks_msec() + 30000
	while (main.rig.busy or bridge.is_busy()) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(bridge.client.last_applied != retained, "Retry did not apply a fresh result")
	check(main.hud.status_kind == "applied", "HUD did not recover")
	# A scenario transition during inference must invalidate its old surface context.
	check(main.rig.request_capture(main.desktop.global_transform), "Scene-change capture rejected")
	deadline = Time.get_ticks_msec() + 5000
	while bridge.client.state == "idle" and Time.get_ticks_msec() < deadline:
		await process_frame
	var old_session: String = bridge.client.session_id
	for scenario in ["living_room", "saloon", "street", "test_room"]:
		main.demo.set_scenario(scenario)
		check(bridge.client.last_applied.is_empty(), "Scene transition retained matching history")
		check(main.demo.overlay.layer_info().is_empty(), "Scene transition retained overlay")
		check(not main.lens.enabled and not main.lens.pinned, "Scene transition retained lens state")
		check(main.desktop.position.is_equal_approx(main.demo.start_position), "Wrong scene spawn")
		check(bridge.client.session_id != old_session, "Scene transition reused session")
		old_session = bridge.client.session_id
		await frames()
		await capture_and_wait(main)
		check(bridge.client.last_applied.has(bridge.MODEL_A), "New environment did not apply A")
		check(main.last_capture.projection_ready(), "Environment lost capture depth")
		main.lens.set_enabled(true)
		await capture_and_wait(main)
		check(main.demo.overlay.has_layer(SeeSawOverlay.SLOT_B), "New environment did not apply B")
	# Invalidate a readback started before the geometry changed.
	check(main.rig.request_capture(main.desktop.global_transform), "Readback capture rejected")
	main.demo.set_scenario("living_room")
	await frames(8)
	check(bridge.client.last_applied.is_empty() and not bridge.is_busy(), "Old-world readback submitted")
	check(main.rig.request_capture(main.desktop.global_transform), "Reset readback capture rejected")
	main.reset_session()
	await frames(8)
	check(bridge.client.last_applied.is_empty() and not bridge.is_busy(), "Readback submitted after reset")
	check(bridge.client.last_applied.is_empty(), "Reset retained matching history")
	check(main.demo.overlay.layer_info().is_empty(), "Reset retained overlay")
	main._unhandled_input(menu_key)
	await frames(8)
	check(current_scene is SeeSawLauncher, "G3 did not return to launcher")
	current_scene.select(0)
	await frames(8)
	check(current_scene._g2 != null, "Re-entered virtual mode lost G3")
	print("G3 MainXR integration: %s" % ("PASS" if failures == 0 else "FAIL"))
	current_scene.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)

func frames(count := 4) -> void:
	for index in range(count):
		await process_frame

func capture_and_wait(main: Node3D) -> void:
	var drawn := Engine.get_frames_drawn()
	check(main.rig.request_capture(main.desktop.global_transform), "Capture rejected")
	var deadline := Time.get_ticks_msec() + 30000
	while (main.rig.busy or main._g2.is_busy()) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not main._g2.is_busy(), "Request did not finish")
	check(not main.rig.busy, "Rendered capture stalled; window mode=%s, frames drawn=%d" % [root.mode, Engine.get_frames_drawn() - drawn])
