extends SceneTree
## Runs the actual MainXR assembly, not a separately wired transport fixture.
## Use a rendered run with -- --desktop --g2-mock (or --g2-real).
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _run() -> void:
	var main = load("res://scenes/MainXR.tscn").instantiate()
	root.add_child(main)
	if main._g2 == null:
		push_error("Select --g2-mock or --g2-real")
		quit(1)
		return
	var deadline := Time.get_ticks_msec() + 15000
	while not main.demo.depth_provider.calibrated and Time.get_ticks_msec() < deadline:
		await process_frame
	check(main.demo.depth_provider.calibrated, "Depth calibration failed")
	var bridge = main._g2
	deadline = Time.get_ticks_msec() + 5000
	while not bridge.backend_ready and Time.get_ticks_msec() < deadline:
		await process_frame
	check(bridge.backend_ready, "Backend discovery failed")
	if not bridge.backend_ready:
		quit(1)
		return
	for index in range(10):
		var previous: Dictionary = bridge.client.last_applied.duplicate()
		check(main.rig.request_capture(main.desktop.global_transform), "Capture rejected")
		deadline = Time.get_ticks_msec() + 30000
		while (main.rig.busy or bridge.is_busy()) and Time.get_ticks_msec() < deadline:
			await process_frame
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
	var frames := 0
	while (main.rig.busy or bridge.is_busy()) and Time.get_ticks_msec() < deadline:
		frames += 1
		await process_frame
	check(frames > 1, "Rendering did not continue during request")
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
	bridge.reset_session()
	check(bridge.client.last_applied.is_empty(), "Reset retained matching history")
	check(main.demo.overlay.layer_info().is_empty(), "Reset retained overlay")
	print("G3 MainXR integration: %s" % ("PASS" if failures == 0 else "FAIL"))
	main.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)

func capture_and_wait(main: Node3D) -> void:
	var drawn := Engine.get_frames_drawn()
	check(main.rig.request_capture(main.desktop.global_transform), "Capture rejected")
	var deadline := Time.get_ticks_msec() + 30000
	while (main.rig.busy or main._g2.is_busy()) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not main._g2.is_busy(), "Request did not finish")
	check(not main.rig.busy, "Rendered capture stalled; window mode=%s, frames drawn=%d" % [root.mode, Engine.get_frames_drawn() - drawn])
