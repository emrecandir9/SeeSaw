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
	bridge.client.endpoint = endpoint
	bridge.client.timeout_seconds = 15.0
	check(main.rig.request_capture(main.desktop.global_transform), "Retry capture rejected")
	deadline = Time.get_ticks_msec() + 30000
	while (main.rig.busy or bridge.is_busy()) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(bridge.client.last_applied != retained, "Retry did not apply a fresh result")
	bridge.reset_session()
	check(bridge.client.last_applied.is_empty(), "Reset retained matching history")
	check(main.demo.overlay.layer_info().is_empty(), "Reset retained overlay")
	print("G3 MainXR integration: %s" % ("PASS" if failures == 0 else "FAIL"))
	main.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)
