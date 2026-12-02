extends SceneTree
## B1/B2 end-to-end test against the MOCK sidecar: capture with real depth (rig + DemoWorld) ->
## Gloria's real ProbeClient over HTTP -> SeeSawOverlay. Run through tools/test_overlay_loop.py, which
## starts the mock server and sets SEESAW_ENDPOINT. Needs a rendering driver (not --headless).
## Mock output only proves the plumbing; it is never evidence of real model behaviour (A3).

const ProbeClient = preload("res://scripts/network/probe_client.gd")
const MODEL_A := "dinov2_vits14"
const MODEL_B := "mock_model_b"
var errors := 0
var client
var results: Array = []
var states: Array[String] = []


func check(condition: bool, description: String) -> void:
	if not condition:
		errors += 1
		push_error("FAIL: " + description)


func _initialize() -> void:
	# A stalled step must fail the test, not hang it.
	create_timer(120.0).timeout.connect(func() -> void:
		push_error("FAIL: client loop test timed out")
		quit(1))
	_run.call_deferred()


func _run() -> void:
	var endpoint := OS.get_environment("SEESAW_ENDPOINT")
	check(not endpoint.is_empty(), "SEESAW_ENDPOINT must point at the mock sidecar")
	var main: Node3D = load("res://scenes/MainXR.tscn").instantiate()
	main.calibration_enabled = false
	root.add_child(main)
	var demo: SeeSawDemoWorld = load("res://scenes/DemoWorld.tscn").instantiate()
	main.get_node("WorldSlot").add_child(demo)
	await physics_frame
	await physics_frame
	var rig: SeeSawCaptureRig = main.get_node("CaptureRig")
	demo.attach_capture_rig(rig)
	for _i in range(60):
		if demo.depth_provider.calibrated:
			break
		await process_frame
	check(demo.depth_provider.calibrated, "Depth provider must calibrate")
	client = ProbeClient.new()
	client.allow_mock = true
	client.endpoint = endpoint
	root.add_child(client)
	client.result_ready.connect(func(probe_id: String, response: Dictionary, context: Dictionary) -> void: results.append([probe_id, response, context]))
	client.state_changed.connect(func(state: String, _detail: String) -> void: states.append(state))

	var head: Camera3D = main.get_node("DesktopHead")
	# 1. Model A only: capture, send, apply, acknowledge.
	var snapshot := await _capture(rig, head.global_transform)
	check(snapshot != null and snapshot.projection_ready(), "Capture must carry real depth")
	if snapshot == null:
		quit(1)
		return
	var first := await _round_trip(snapshot, [MODEL_A])
	check(not first.is_empty(), "First probe must return a result")
	if first.is_empty():
		quit(1)
		return
	var reason := demo.overlay.apply_response(first[1], first[2])
	check(reason == "", "Mock response must apply: " + reason)
	check(client.acknowledge(first[0], reason.is_empty()), "Acknowledge must be accepted")
	check(client.last_applied.get(MODEL_A) == first[0], "Applied history must advance to the applied probe")
	check(demo.overlay.layer_info(&"a").get("capture_id") == snapshot.probe_id, "The layer must bind to the capture, not to the transport ID")

	# 2. The user moves before the next result: the overlay still uses the saved capture of that probe.
	head.global_position += Vector3(1.5, 0, 0.5)
	var moved := await _capture(rig, head.global_transform)
	var second := await _round_trip(moved, [MODEL_A])
	head.global_position += Vector3(-2.0, 0, 0.0)
	check(not second.is_empty() and demo.overlay.apply_response(second[1], second[2]) == "", "Second result must apply")
	check(demo.overlay.layer_info(&"a").get("capture_id") == moved.probe_id, "Second layer must use the second capture")
	check(client.acknowledge(second[0], true), "Second acknowledge")

	# 3. Paired probe with the lens: both models in one response.
	demo.overlay.set_model_ids(MODEL_A, MODEL_B)
	demo.overlay.set_lens(head.global_position + Vector3(0, 0, -1.5), Vector3(0, 0, 1), 0.5, true)
	var paired_capture := await _capture(rig, head.global_transform)
	var paired := await _round_trip(paired_capture, [MODEL_A, MODEL_B])
	check(not paired.is_empty(), "Paired probe must return")
	if not paired.is_empty():
		check(demo.overlay.apply_response(paired[1], paired[2]) == "", "Paired response must apply")
		check(demo.overlay.has_layer(&"a") and demo.overlay.has_layer(&"b"), "Both slots must be filled")
		check(demo.overlay.layer_info(&"b").get("model_id") == MODEL_B, "Slot B must show the second model")
		check(client.acknowledge(paired[0], true), "Paired acknowledge")
		check(client.last_applied.get(MODEL_B) == paired[0], "History must advance for both models")
	var before := demo.overlay.layer_info(&"a")

	# 4. A failing probe (mock HTTP 500) must leave the overlay untouched and allow a retry.
	var failing := await _capture(rig, head.global_transform)
	var both: Array[String] = [MODEL_A, MODEL_B]
	var failed_id: String = client.submit(failing.rgb_png, _context_of(failing), both, "failure")
	check(not failed_id.is_empty(), "Failing probe must be submitted")
	await _wait_for_state("idle")
	check(demo.overlay.layer_info(&"a") == before, "A failed probe must keep the previous overlay")
	check(client.state == "idle", "Client must be ready for a retry")

	# 5. The response is refused if the overlay cannot show it, and history must not advance.
	demo.overlay.set_model_ids(MODEL_A, "")
	var retry := await _round_trip(await _capture(rig, head.global_transform), both)
	if not retry.is_empty():
		var refused := demo.overlay.apply_response(retry[1], retry[2])
		check(refused != "", "A model without a slot must be refused")
		var history_before: Dictionary = client.last_applied.duplicate()
		check(client.acknowledge(retry[0], refused.is_empty()), "Discard acknowledge")
		check(client.last_applied == history_before, "A refused response must not advance the matching history")

	print("B1/B2 client loop checks: %s" % ("PASS" if errors == 0 else "FAIL (%d)" % errors))
	main.queue_free()
	await process_frame
	quit(0 if errors == 0 else 1)


func _capture(rig: SeeSawCaptureRig, pose: Transform3D) -> CaptureSnapshot:
	var received: Array[CaptureSnapshot] = []
	var on_done := func(value: CaptureSnapshot) -> void: received.append(value)
	rig.capture_completed.connect(on_done)
	if not rig.request_capture(pose):
		rig.capture_completed.disconnect(on_done)
		return null
	await RenderingServer.frame_post_draw
	await process_frame
	rig.capture_completed.disconnect(on_done)
	return received[0] if received.size() == 1 else null


func _context_of(snapshot: CaptureSnapshot) -> Dictionary:
	return {
		"capture_id": snapshot.probe_id, "captured_usec": snapshot.captured_usec,
		"camera_transform": snapshot.camera_transform, "view": snapshot.view, "projection": snapshot.projection,
		"depth": snapshot.depth, "depth_available": snapshot.projection_ready(), "aim_hit": snapshot.aim_hit,
	}


func _round_trip(snapshot: CaptureSnapshot, models: Array[String]) -> Array:
	results.clear()
	var transport_id: String = client.submit(snapshot.rgb_png, _context_of(snapshot), models)
	if transport_id.is_empty():
		return []
	for _i in range(600):
		if not results.is_empty():
			return results[0]
		await process_frame
		if client.state == "idle":
			break
	return results[0] if not results.is_empty() else []


func _wait_for_state(wanted: String) -> void:
	for _i in range(600):
		if client.state == wanted:
			return
		await process_frame
