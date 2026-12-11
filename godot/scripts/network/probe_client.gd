extends Node
## G2 transport. The consumer must acknowledge only after applying the whole result.
signal result_ready(probe_id: String, response: Dictionary, capture_context: Dictionary)
signal state_changed(state: String, detail: String)

const LabLog = preload("res://scripts/lab/lab_log.gd")

@export var endpoint := "http://127.0.0.1:8765/probe"
## Tried with the same probe when endpoint cannot be connected to (for example the cable is unplugged and this
## is the PC's Wi-Fi address). Every probe tries endpoint first.
var fallback_endpoint := ""
@export var timeout_seconds := 15.0 # Provisional until cold/warm lab measurements.
@export var allow_mock := false
## How many groups the sidecar makes: 2..8, or "auto" (it picks the count per image). 8 is the API default and
## is not sent, so older sidecars see the same request as before.
var groups: Variant = 8
## How submit_image encodes the capture: PNG (lossless) or JPEG (about 5x smaller, for slow Wi-Fi). The sidecar
## accepts both.
@export_enum("png", "jpeg") var upload_format := "png"
var jpeg_quality := 0.95
## The last validated probe: probe, format, request_bytes, response_bytes, capture_to_submit_ms (from the context's
## captured_usec: readback and resize; -1 without it), encode_ms, client_ms, server_ms.
var last_timing: Dictionary = {}
var _capture_to_submit_ms := -1.0
var state := "idle"
var last_applied: Dictionary = {}
var session_id := Crypto.new().generate_random_bytes(16).hex_encode()
var _serial := 0
var _generation := 0
var _request: HTTPRequest
var _pending: Dictionary = {}
var _deadline_usec := 0
## Lab log (SeeSawLabLog, docs/lab-session.md): the mode or room named on every `seesaw done` line; empty = the
## scene's file name.
var log_label := ""
var _submit_called_usec := 0
var _last_done_usec := 0
var _last_capture_key := ""
var _failures := 0
var _failed_since_usec := 0

func _ready() -> void:
	LabLog.ensure(get_tree())

func submit(rgb_png: PackedByteArray, capture_context: Dictionary, models: Array[String], mock_scenario := "") -> String:
	if not _can_submit(models, mock_scenario):
		return ""
	_submit_called_usec = Time.get_ticks_usec()
	var image := Image.new()
	if image.load_png_from_buffer(rgb_png) != OK or not _valid_capture(image):
		return ""
	_capture_to_submit_ms = (Time.get_ticks_usec() - int(capture_context.captured_usec)) / 1000.0 if capture_context.has("captured_usec") else -1.0
	return _start(rgb_png, "png", 0.0, capture_context, models, mock_scenario)

## The capture as an Image (224 x 224 RGB8/RGBA8), encoded as upload_format. No PNG decode just to check it.
func submit_image(rgb: Image, capture_context: Dictionary, models: Array[String], mock_scenario := "") -> String:
	if rgb == null or not _can_submit(models, mock_scenario) or not _valid_capture(rgb):
		return ""
	var started := Time.get_ticks_usec()
	_submit_called_usec = started
	_capture_to_submit_ms = (started - int(capture_context.captured_usec)) / 1000.0 if capture_context.has("captured_usec") else -1.0
	var bytes := rgb.save_jpg_to_buffer(jpeg_quality) if upload_format == "jpeg" else rgb.save_png_to_buffer()
	if bytes.is_empty():
		return ""
	return _start(bytes, upload_format, (Time.get_ticks_usec() - started) / 1000.0, capture_context, models, mock_scenario)

func _can_submit(models: Array[String], mock_scenario: String) -> bool:
	if state != "idle" or models.is_empty() or models.size() > 2 or timeout_seconds <= 0:
		return false
	var unique := {}
	for model in models:
		if model.is_empty() or unique.has(model):
			return false
		unique[model] = true
	return mock_scenario.is_empty() or allow_mock

func _valid_capture(image: Image) -> bool:
	return image.get_size() == Vector2i(224, 224) and image.get_format() in [Image.FORMAT_RGB8, Image.FORMAT_RGBA8]

func _start(image_bytes: PackedByteArray, format: String, encode_ms: float, capture_context: Dictionary, models: Array[String], mock_scenario: String) -> String:
	_serial += 1
	_generation += 1
	var id := "%s-%d" % [session_id, _serial]
	var matching := {}
	for model in models:
		matching[model] = last_applied.get(model)
	var metadata := {"schema_version": 1, "probe_id": id, "session_id": session_id,
		"models": models, "match_against": matching, "reset_history": false}
	if not (groups is int and groups == 8):
		metadata["groups"] = groups
	# Duplicate values and Resources so moving/reusing the source cannot change a reply's context.
	_pending = {"id": id, "models": models.duplicate(), "matching": matching,
		"context": capture_context.duplicate_deep(Resource.DEEP_DUPLICATE_ALL),
		"started_usec": Time.get_ticks_usec(), "allow_mock": allow_mock, "format": format, "encode_ms": encode_ms,
		"capture_to_submit_ms": _capture_to_submit_ms, "kind": _kind_of(capture_context),
		"submit_called_usec": _submit_called_usec, "head": _head_transform(), "groups": str(groups),
		"address": "primary"}
	_deadline_usec = Time.get_ticks_usec() + int(timeout_seconds * 1000000)
	var boundary := "seesaw-" + Crypto.new().generate_random_bytes(16).hex_encode()
	var body := ("--%s\r\nContent-Disposition: form-data; name=\"metadata\"\r\nContent-Type: application/json\r\n\r\n%s\r\n" % [boundary, JSON.stringify(metadata)]).to_utf8_buffer()
	var extension := "jpg" if format == "jpeg" else "png"
	body.append_array(("--%s\r\nContent-Disposition: form-data; name=\"image\"; filename=\"capture.%s\"\r\nContent-Type: image/%s\r\n\r\n" % [boundary, extension, format]).to_utf8_buffer())
	body.append_array(image_bytes)
	body.append_array(("\r\n--%s--\r\n" % boundary).to_utf8_buffer())
	var headers := PackedStringArray(["Content-Type: multipart/form-data; boundary=" + boundary])
	if not mock_scenario.is_empty():
		headers.append("X-Mock-Scenario: " + mock_scenario)
	_pending["headers"] = headers
	_pending["body"] = body
	_set_state("requesting", id)
	if not _send(endpoint):
		return ""
	return id

func _send(url: String) -> bool:
	_request = HTTPRequest.new()
	_request.use_threads = true
	_request.timeout = timeout_seconds
	_request.body_size_limit = 2 * 1024 * 1024
	_request.max_redirects = 0
	add_child(_request)
	_request.request_completed.connect(_completed.bind(_generation))
	var error := _request.request_raw(url, _pending.headers, HTTPClient.METHOD_POST, _pending.body)
	if error != OK:
		_fail("Could not start request: %s" % error)
		return false
	return true

func _process(_delta: float) -> void:
	if state == "requesting" and Time.get_ticks_usec() >= _deadline_usec:
		_fail("Request timed out; previous result retained")

func _completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray, generation: int) -> void:
	if generation != _generation or state != "requesting":
		LabLog.event("late_discarded", {"result": result, "http": code})
		return
	if result in [HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CONNECTION_ERROR] and not fallback_endpoint.is_empty() and not _pending.has("retried"):
		_pending["retried"] = true
		_pending["address"] = "fallback"
		_generation += 1
		_dispose_request()
		LabLog.event("fallback", {"probe": _pending.id, "to": fallback_endpoint})
		_send(fallback_endpoint)
		return
	if Time.get_ticks_usec() >= _deadline_usec or result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_fail("Request failed or expired (transport %d, HTTP %d)" % [result, code])
		return
	var response: Variant = JSON.parse_string(body.get_string_from_utf8())
	var reason := _validate(response)
	if not reason.is_empty():
		_fail(reason)
		return
	_dispose_request()
	_pending["result_usec"] = Time.get_ticks_usec()
	_pending["response"] = response
	if _failures > 0:
		LabLog.event("recovered", {"probe": _pending.id, "after_ms": (_pending.result_usec - _failed_since_usec) / 1000,
			"failures": _failures})
		_failures = 0
	response["client_total_ms"] = (Time.get_ticks_usec() - int(_pending.started_usec)) / 1000.0
	last_timing = {"probe": _pending.id, "format": _pending.format, "request_bytes": _pending.body.size(),
		"response_bytes": body.size(), "capture_to_submit_ms": _pending.capture_to_submit_ms, "encode_ms": _pending.encode_ms, "client_ms": response.client_total_ms,
		"server_ms": response.server_total_ms}
	print("seesaw probe=%s format=%s request_bytes=%d response_bytes=%d capture_to_submit_ms=%.1f encode_ms=%.1f client_ms=%.1f server_ms=%.1f" % [
		last_timing.probe, last_timing.format, last_timing.request_bytes, last_timing.response_bytes,
		last_timing.capture_to_submit_ms, last_timing.encode_ms, last_timing.client_ms, float(last_timing.server_ms)])
	_set_state("awaiting_apply", _pending.id)
	result_ready.emit(_pending.id, response, _pending.context)

func acknowledge(probe_id: String, applied: bool) -> bool:
	if state != "awaiting_apply" or _pending.id != probe_id:
		return false
	if applied:
		for model in _pending.models:
			last_applied[model] = probe_id
	_log_done(applied)
	_pending = {}
	_set_state("idle", "Applied" if applied else "Discarded; history unchanged")
	return true

func reset_session() -> void:
	_generation += 1
	_dispose_request()
	_pending = {}
	last_applied.clear()
	session_id = Crypto.new().generate_random_bytes(16).hex_encode()
	_set_state("idle", "Scene/session reset; consumer must clear its overlay")

func _fail(reason: String) -> void:
	if not _pending.is_empty():
		if _failures == 0:
			_failed_since_usec = Time.get_ticks_usec()
		_failures += 1
		LabLog.event("probe_failed", {"probe": _pending.id, "kind": _pending.get("kind", "-"),
			"address": _pending.get("address", "-"), "reason": reason})
	_generation += 1
	_dispose_request()
	_pending = {}
	_set_state("idle", reason)

func _dispose_request() -> void:
	if is_instance_valid(_request):
		_request.cancel_request()
		_request.queue_free()
	_request = null

func _exit_tree() -> void:
	_generation += 1
	_dispose_request()

func _set_state(value: String, detail: String) -> void:
	state = value
	state_changed.emit(state, detail)

func _validate(value: Variant) -> String:
	if not value is Dictionary:
		return "Invalid JSON object"
	if typeof(value.get("schema_version")) not in [TYPE_FLOAT, TYPE_INT] or value.get("schema_version") != 1 or value.get("status") != "ok" or value.get("probe_id") != _pending.id:
		return "Wrong schema, status or probe ID"
	if value.get("mode") not in ["real", "mock"] or (value.get("mode") == "mock" and not _pending.allow_mock):
		return "Unexpected backend mode"
	if not _number(value.get("server_total_ms")):
		return "Invalid server timing"
	var results: Variant = value.get("results")
	if not results is Array or results.size() != _pending.models.size():
		return "Wrong result count"
	for index in range(results.size()):
		var item: Variant = results[index]
		if not item is Dictionary:
			return "Invalid model result"
		var model: String = _pending.models[index]
		if item.get("model_id") != model or item.get("width") != 224 or item.get("height") != 224:
			return "Wrong model or dimensions"
		if not item.has("matched_to") or (item.matched_to != null and item.matched_to != _pending.matching[model]):
			return "Unexpected matching reference"
		if item.get("upsampler") not in ["nearest", "featup_jbu"]:
			return "Unknown upsampler"
		for field in ["attention", "attention_norm"]:
			var values: Variant = item.get(field)
			if not values is Array or values.size() != 8:
				return "Wrong attention shape"
			for number in values:
				if not _number(number) or number > 1.0:
					return "Invalid attention value"
		var timings: Variant = item.get("timings_ms")
		if not timings is Dictionary:
			return "Missing model timings"
		for stage in ["encode", "cluster", "featup", "assign", "match"]:
			if not timings.has(stage) or (timings[stage] != null and not _number(timings[stage])):
				return "Invalid model timing"
		var encoded: Variant = item.get("cluster_map_png_base64")
		if not encoded is String or encoded.length() > 1000000:
			return "Invalid label payload"
		var bytes := Marshalls.base64_to_raw(encoded)
		# Check IHDR before decoding to bound allocations and require 8-bit grayscale PNG.
		if bytes.size() < 33 or bytes.slice(0, 8) != PackedByteArray([137, 80, 78, 71, 13, 10, 26, 10]) or bytes.slice(12, 16).get_string_from_ascii() != "IHDR":
			return "Invalid label PNG"
		if bytes.slice(16, 24) != PackedByteArray([0, 0, 0, 224, 0, 0, 0, 224]) or bytes[24] != 8 or bytes[25] != 0:
			return "Labels must be 224 x 224 grayscale8"
		var labels := Image.new()
		if labels.load_png_from_buffer(bytes) != OK or labels.get_format() != Image.FORMAT_L8:
			return "Cannot decode label PNG"
		for label in labels.get_data():
			if label > 7:
				return "Label outside 0..7"
		item["labels"] = labels
	return ""

func _number(value: Variant) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value)) and float(value) >= 0.0


## A trigger the consumer ignored, for the lab log (the consumer checks state itself before submitting).
func note_ignored(why: String) -> void:
	LabLog.event("trigger_ignored", {"why": why, "state": state})

## "fill": the same capture sent again (the lens asking model B for the picture on screen), else "probe".
func _kind_of(capture_context: Dictionary) -> String:
	if capture_context.get("fill", false):
		return "fill"
	var key := str(capture_context.get("capture_id", capture_context.get("captured_usec", "")))
	if key.is_empty():
		return "probe"
	var again := key == _last_capture_key
	_last_capture_key = key
	return "fill" if again else "probe"

## Where the viewer's eyes are now (XR camera or desktop head), walking included.
func _head_transform() -> Variant:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	return camera.global_transform if camera != null else null

func _log_done(applied: bool) -> void:
	var now := Time.get_ticks_usec()
	var response: Dictionary = _pending.get("response", {})
	var fields := {"probe": _pending.id, "kind": _pending.get("kind", "probe"), "mode": _mode_label(), "backend": response.get("mode", "-"),
		"outcome": "applied" if applied else "discarded", "models": ",".join(_pending.models), "groups_req": _pending.get("groups", "-"),
		"address": _pending.get("address", "-")}
	fields["matched"] = ",".join(response.get("results", []).map(func(item: Dictionary) -> String:
		return "%s:%s" % [item.get("model_id", "?"), "y" if item.get("matched_to") != null else "n"]))
	fields["stages"] = stage_text(response.get("results", []))
	if _pending.has("result_usec"):
		fields["apply_ms"] = "%.1f" % ((now - int(_pending.result_usec)) / 1000.0)
	var captured := int(_pending.context.get("captured_usec", -1))
	fields["capture_to_painted_ms"] = "%.1f" % ((now - captured) / 1000.0) if captured > 0 and fields.kind == "probe" else "-"
	var moved := head_delta(_pending.get("head"), _head_transform())
	fields["head_move_cm"] = "%.1f" % moved.x if moved.x >= 0.0 else "-"
	fields["head_turn_deg"] = "%.1f" % moved.y if moved.y >= 0.0 else "-"
	var lab = LabLog.get_instance()
	fields["refresh_hz"] = "%.0f" % lab.refresh_hz if lab != null and lab.refresh_hz > 0.0 else "-"
	_add_frames(fields, "", LabLog.frame_stats(int(_pending.get("submit_called_usec", now)), now))
	_add_frames(fields, "idle_", LabLog.frame_stats(_last_done_usec, int(_pending.get("submit_called_usec", now))) if _last_done_usec > 0 else {})
	_last_done_usec = now
	print("seesaw done" + LabLog.format_fields(fields))

func _mode_label() -> String:
	if not log_label.is_empty():
		return log_label
	var scene := get_tree().current_scene if is_inside_tree() else null
	return scene.scene_file_path.get_file().get_basename() if scene != null and not scene.scene_file_path.is_empty() else "-"

static func _add_frames(fields: Dictionary, prefix: String, stats: Dictionary) -> void:
	fields[prefix + "fps"] = "%.1f" % stats.fps if not stats.is_empty() else "-"
	fields[prefix + "worst_frame_ms"] = "%.1f" % stats.worst_frame_ms if not stats.is_empty() else "-"
	fields[prefix + "slow_frames"] = str(stats.slow_frames) if not stats.is_empty() else "-"

## "dino_vits16:3.4/13.8/24.8/2.9/1.5;dinov2_vits14:…" (encode/cluster/featup/assign/match ms, - = not run).
static func stage_text(results: Array) -> String:
	var parts := PackedStringArray()
	for item in results:
		var timings: Dictionary = item.get("timings_ms", {})
		var stages := PackedStringArray()
		for stage in ["encode", "cluster", "featup", "assign", "match"]:
			var value: Variant = timings.get(stage)
			stages.append("-" if value == null else "%.1f" % float(value))
		parts.append("%s:%s" % [item.get("model_id", "?"), "/".join(stages)])
	return ";".join(parts) if not parts.is_empty() else "-"

## How far the head moved (cm, x) and turned (degrees, y) between two transforms; (-1, -1) without both.
static func head_delta(before: Variant, after: Variant) -> Vector2:
	if not before is Transform3D or not after is Transform3D:
		return Vector2(-1, -1)
	var moved: float = before.origin.distance_to(after.origin) * 100.0
	var turned := rad_to_deg(before.basis.get_rotation_quaternion().angle_to(after.basis.get_rotation_quaternion()))
	return Vector2(moved, turned)
