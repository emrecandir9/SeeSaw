extends SceneTree
const Client = preload("res://scripts/network/probe_client.gd")
var errors := 0
var delivered := 0
var reply: Dictionary
var saved: Dictionary
var client: Node
var png: PackedByteArray
var models: Array[String] = ["dino_vits16"]

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		errors += 1
		push_error(message)

func settle() -> void:
	var end := Time.get_ticks_msec() + 10000
	while client.state == "requesting" and Time.get_ticks_msec() < end:
		await process_frame
	check(client.state != "requesting", "Request never settled")

func _run() -> void:
	client = Client.new()
	root.add_child(client)
	client.endpoint = OS.get_environment("SEESAW_TEST_ENDPOINT")
	client.allow_mock = true
	client.result_ready.connect(func(_id: String, response: Dictionary, context: Dictionary):
		delivered += 1
		reply = response
		saved = context)
	var image := Image.create(224, 224, false, Image.FORMAT_RGB8)
	image.fill(Color.RED)
	png = image.save_png_to_buffer()
	var depth := Image.create(224, 224, false, Image.FORMAT_RF)
	depth.fill(Color(3, 0, 0))
	var context := {"view": Transform3D.IDENTITY, "depth": depth, "nested": {"marker": 7}}
	var first: String = client.submit(png, context, models)
	check(not first.is_empty(), "Valid submission refused")
	check(client.submit(png, context, models).is_empty(), "Busy request accepted")
	context.nested.marker = 8
	depth.fill(Color(9, 0, 0))
	await settle()
	check(delivered == 1 and client.state == "awaiting_apply", "No valid response")
	if delivered == 0:
		quit(1)
		return
	check(saved.nested.marker == 7 and saved.depth.get_pixel(0, 0).r == 3.0, "Capture context was not frozen")
	check(client.last_applied.is_empty(), "History advanced before application")
	check(reply.results[0].labels.get_pixel(0, 0).r == 0.0, "Top-left fixture marker missing")
	check(reply.results[0].labels.get_pixel(150, 0).r > 0.0, "Fixture orientation incorrect")
	check(reply.client_total_ms >= 0, "Client timing missing")
	check(not client.acknowledge("wrong", true), "Wrong acknowledgment accepted")
	check(client.submit(png, {}, models).is_empty(), "New request accepted while awaiting apply")
	check(client.acknowledge(first, true), "Apply acknowledgment rejected")
	check(client.last_applied.dino_vits16 == first, "Applied history missing")
	var second: String = client.submit(png, {}, models)
	await settle()
	check(reply.results[0].matched_to == first, "Request did not match last applied result")
	client.acknowledge(second, false)
	check(client.last_applied.dino_vits16 == first, "Discard advanced history")
	for scenario in ["wrong_id", "invalid_labels", "failure", "unavailable"]:
		var before := delivered
		client.submit(png, {}, models, scenario)
		await settle()
		check(delivered == before and client.state == "idle", "Invalid response delivered: " + scenario)
		check(client.last_applied.dino_vits16 == first, "Failure changed applied history")
	var paired: Array[String] = ["dino_vits16", "dinov2_vits14"]
	var pair_id: String = client.submit(png, {}, paired)
	await settle()
	check(reply.results.size() == 2 and reply.results[0].matched_to == first and reply.results[1].matched_to == null, "Per-model history broken")
	client.acknowledge(pair_id, true)
	var stale_id: String = client.submit(png, {}, models, "stale")
	await settle()
	check(reply.probe_id == stale_id and reply.results[0].matched_to == null, "Server history reset should be accepted")
	client.acknowledge(stale_id, false)
	# Validation is all-or-nothing even for malformed second-model payloads.
	client.submit(png, {}, paired)
	var valid: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://paired_valid.json"))
	valid.probe_id = client._pending.id
	check(client._validate(valid).is_empty(), "Contract fixture rejected")
	var bad := valid.duplicate(true)
	bad.results[1].attention_norm[0] = 2.0
	check(not client._validate(bad).is_empty(), "Invalid second model accepted")
	bad = valid.duplicate(true)
	bad.results[0].matched_to = "not-applied"
	check(not client._validate(bad).is_empty(), "Unrelated matching reference accepted")
	bad = valid.duplicate(true)
	bad.schema_version = true
	check(not client._validate(bad).is_empty(), "Boolean schema accepted")
	var old_generation: int = client._generation
	var old_body := JSON.stringify(valid).to_utf8_buffer()
	var before_reset := delivered
	client.reset_session()
	client._completed(HTTPRequest.RESULT_SUCCESS, 200, [], old_body, old_generation)
	check(delivered == before_reset and client.last_applied.is_empty(), "Late response survived scene reset")
	# Real asynchronous delay: main loop must advance while waiting; timeout must unlock retry.
	var normal_endpoint: String = client.endpoint
	client.endpoint = OS.get_environment("SEESAW_SLOW_ENDPOINT")
	client.timeout_seconds = 0.15
	client.submit(png, {}, models)
	var frames := 0
	while client.state == "requesting":
		frames += 1
		await process_frame
	check(frames > 1 and delivered == before_reset, "Slow request blocked loop or escaped timeout")
	client.endpoint = normal_endpoint
	client.timeout_seconds = 5.0
	var retry_id: String = client.submit(png, {}, models)
	await settle()
	check(reply.probe_id == retry_id and reply.results[0].matched_to == null, "Retry/session reset failed")
	client.acknowledge(retry_id, true)
	client.allow_mock = false
	var before_mode := delivered
	client.submit(png, {}, models)
	await settle()
	check(delivered == before_mode and client.state == "idle", "Mock accepted in real mode")
	client.allow_mock = true
	client.endpoint = OS.get_environment("SEESAW_OFFLINE_ENDPOINT")
	client.submit(png, {}, models)
	await settle()
	check(client.state == "idle" and delivered == before_mode, "Disconnect did not recover")
	client.endpoint = normal_endpoint
	var reconnect: String = client.submit(png, {}, models)
	await settle()
	check(reply.probe_id == reconnect, "Reconnect failed")
	client.acknowledge(reconnect, false)
	await _test_image_upload()
	await _test_lab_log()
	client.queue_free()
	await process_frame
	print("G2 lifecycle checks: %s" % ("PASS" if errors == 0 else "FAIL (%d)" % errors))
	quit(0 if errors == 0 else 1)


# submit_image: the capture as an Image, sent as PNG or JPEG, with one timing record per probe.
func _test_image_upload() -> void:
	var rgb := Image.create(224, 224, false, Image.FORMAT_RGB8)
	rgb.fill(Color(0.2, 0.5, 0.8))
	var small := Image.create(100, 100, false, Image.FORMAT_RGB8)
	check(client.submit_image(small, {}, models).is_empty(), "A 100 x 100 image is refused")
	client.upload_format = "jpeg"
	var id: String = client.submit_image(rgb, {"marker": 1, "captured_usec": Time.get_ticks_usec() - 50000}, models)
	check(not id.is_empty(), "submit_image refused a valid image")
	var body: PackedByteArray = client._pending.get("body", PackedByteArray())
	var text := body.get_string_from_ascii()
	var start := text.find("Content-Type: image/jpeg\r\n\r\n")
	check(start >= 0, "The image part is sent as image/jpeg")
	var at := start + "Content-Type: image/jpeg\r\n\r\n".length()
	check(start >= 0 and body[at] == 0xFF and body[at + 1] == 0xD8, "The image part is a JPEG (starts with FF D8)")
	await settle()
	check(reply.get("probe_id") == id and saved.get("marker") == 1, "The mock accepts the JPEG probe")
	var timing: Dictionary = client.last_timing
	for field in ["probe", "format", "request_bytes", "response_bytes", "capture_to_submit_ms", "encode_ms", "client_ms", "server_ms"]:
		check(timing.has(field), "Timing record has %s: %s" % [field, timing])
	check(timing.get("probe") == id and timing.get("format") == "jpeg" and int(timing.get("request_bytes", 0)) == body.size(), "Timing record describes this probe: %s" % timing)
	check(float(timing.get("capture_to_submit_ms", -1.0)) >= 50.0, "Capture to submit counts from the capture (readback, resize): %s" % timing.get("capture_to_submit_ms"))
	client.acknowledge(id, false)
	client.upload_format = "png"
	var png_id: String = client.submit_image(rgb, {}, models)
	check(client._pending.get("body", PackedByteArray()).get_string_from_ascii().contains("Content-Type: image/png"), "PNG stays the default format")
	await settle()
	check(client.last_timing.get("format") == "png" and reply.get("probe_id") == png_id, "PNG upload still works")
	client.acknowledge(png_id, false)


## Lab session log (docs/lab-session.md): kinds, stage text, head movement, frame windows.
func _test_lab_log() -> void:
	var rgb := Image.create(224, 224, false, Image.FORMAT_RGB8)
	check(client._kind_of({"capture_id": "c1"}) == "probe", "A new capture is a probe")
	check(client._kind_of({"capture_id": "c1"}) == "fill", "The same capture again is a lens fill")
	check(client._kind_of({"capture_id": "c2"}) == "probe", "Another capture is a probe again")
	check(client._kind_of({"source": "camera", "fill": true}) == "fill", "An explicit fill is a fill")
	check(client._kind_of({}) == "probe", "No capture key: a probe")

	var stages := Client.stage_text([{"model_id": "a", "timings_ms": {"encode": 3.44, "cluster": 13.8, "featup": 24.8, "assign": 2.9, "match": null}}, {"model_id": "b", "timings_ms": {}}])
	check(stages == "a:3.4/13.8/24.8/2.9/-;b:-/-/-/-/-", "Stage text per model: %s" % stages)
	check(Client.stage_text([]) == "-", "No results: -")

	var before := Transform3D(Basis(), Vector3(0, 1.6, 0))
	var after := Transform3D(Basis(Vector3.UP, deg_to_rad(30.0)), Vector3(0.1, 1.6, 0))
	var moved := Client.head_delta(before, after)
	check(absf(moved.x - 10.0) < 0.01 and absf(moved.y - 30.0) < 0.01, "Head moved 10 cm and turned 30 degrees: %s" % moved)
	check(Client.head_delta(null, after) == Vector2(-1, -1), "No saved head: unknown")

	check(Client.LabLog.get_instance() != null, "The client adds the lab log under the root")
	client.log_label = "test_room"
	var id: String = client.submit_image(rgb, {"capture_id": "lab-1", "captured_usec": Time.get_ticks_usec()}, models)
	check(not id.is_empty(), "Lab probe submitted")
	await settle()
	for i in range(3):
		await process_frame
	check(client._pending.get("kind") == "probe" and client._pending.has("result_usec"), "The pending probe keeps its kind and result time")
	client.acknowledge(id, true)
	check(client._last_done_usec > 0, "Acknowledging writes the done line")
