extends SceneTree
## Y1 checks: the HUD follows a ProbeClient's signals through ready, busy, applied, discarded, error and
## reset, shows every completed probe's stage, server and client times in ms with model identity, and
## labels mock results as mock. Runs headless. Exits nonzero on failure.
##   godot --headless --path godot --script res://scripts/ui/test_latency_hud.gd

const FIXTURE := "../sidecar/fixtures/contract/paired_valid.json"

## Stands in for ProbeClient: same two signals, no network.
class FakeClient extends Node:
	signal result_ready(probe_id: String, response: Dictionary, capture_context: Dictionary)
	signal state_changed(state: String, detail: String)

var errors := 0


func check(condition: bool, description: String) -> void:
	if not condition:
		errors += 1
		push_error("FAIL: " + description)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var hud: SeeSawLatencyHUD = load("res://scenes/LatencyHUD.tscn").instantiate()
	root.add_child(hud)
	var client := FakeClient.new()
	root.add_child(client)
	hud.bind_client(client)
	hud.set_model_ids("dino_vits16", "dinov2_vits14")
	var timings: Label3D = hud.get_node("Panel/Timings")
	var mode: Label3D = hud.get_node("Panel/Mode")
	check(hud.status_kind == "ready", "Starts ready")
	for node: Node in hud.find_children("*", "VisualInstance3D", true, false):
		check((node as VisualInstance3D).layers == 2, "%s is on layer 2 only, so captures do not see it" % node.name)

	# Busy: the elapsed time counts up while the request runs.
	client.state_changed.emit("requesting", "s-1")
	check(hud.status_kind == "busy" and hud.status_text.begins_with("Busy"), "Requesting shows busy")
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < 250:
		await process_frame
	check(hud.status_text.ends_with(" s") and not hud.status_text.ends_with("0.0 s"), "Busy time counts up: " + hud.status_text)

	# A mock paired result: both models, every stage, totals with units, mock clearly labeled.
	var mock := _fixture()
	mock["client_total_ms"] = 153.087
	var context := {"captured_usec": Time.get_ticks_usec() - 170000}
	client.state_changed.emit("awaiting_apply", "s-1")
	client.result_ready.emit("abc123-1", mock, context)
	client.state_changed.emit("idle", "Applied")
	check(hud.status_kind == "applied", "Applied after acknowledgment")
	check(mode.text.begins_with("MOCK"), "Mock backend is labeled: " + mode.text)
	var text := timings.text
	for needed in ["Probe 1", "client total 153.1 ms", "Server total 0.00 ms", "Capture to result 1",
			"A · DINO v1 (dino_vits16) · nearest (not FeatUp)", "B · DINOv2 (dinov2_vits14) · nearest (not FeatUp)",
			"encode 0.00", "featup -", "match -", "(ms)"]:
		check(text.contains(needed), "Timings show '%s':\n%s" % [needed, text])

	# A failure leaves the last timings visible and says why.
	client.state_changed.emit("requesting", "s-2")
	client.state_changed.emit("idle", "Request timed out; previous result retained")
	check(hud.status_kind == "error" and hud.status_text.contains("Request timed out"), "Timeout shows the error: " + hud.status_text)
	check(timings.text == text, "Error keeps the last timings")

	# A real single-model result with FeatUp: stage values, no mock label, small times stay visible.
	var real := _fixture()
	real["mode"] = "real"
	real["server_total_ms"] = 61.2
	real["client_total_ms"] = 88.0
	real["results"] = [real["results"][0]]
	real["results"][0]["upsampler"] = "featup_jbu"
	real["results"][0]["timings_ms"] = {"encode": 22.1, "cluster": 9.1, "featup": 14.5, "assign": 0.03, "match": 0.4}
	client.state_changed.emit("requesting", "s-3")
	client.state_changed.emit("awaiting_apply", "s-3")
	client.result_ready.emit("abc123-3", real, {})
	client.state_changed.emit("idle", "Discarded; history unchanged")
	check(mode.text == "REAL BACKEND", "Real backend is labeled real: " + mode.text)
	check(hud.status_kind == "discarded", "Discarded result is not shown as applied")
	text = timings.text
	for needed in ["Probe 3", "client total 88.0 ms", "Server total 61.2 ms", "A · DINO v1 (dino_vits16) · FeatUp",
			"encode 22.1", "featup 14.5", "assign 0.03", "match 0.40"]:
		check(text.contains(needed), "Timings show '%s':\n%s" % [needed, text])
	check(not text.contains("dinov2_vits14") and not text.contains("Capture to result"), "Old model B and missing capture time are not shown")
	check(hud.probes_shown == 2, "Every completed probe updates the HUD")

	client.state_changed.emit("idle", "Scene/session reset; consumer must clear its overlay")
	check(hud.status_kind == "reset", "Reset is shown as reset, not as an error")

	# The panel follows the camera at its offset, facing it.
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.global_transform = Transform3D(Basis(Vector3.UP, 0.7), Vector3(1, 1.6, 2))
	hud.follow = camera
	await process_frame
	await process_frame
	var local := camera.global_transform.affine_inverse() * hud.global_position
	check(local.is_equal_approx(hud.offset), "Panel sits at the offset from the camera")
	check(hud.global_basis.z.is_equal_approx(camera.global_basis.z), "Panel faces the camera")
	var plate: QuadMesh = hud.get_node("Panel/Background").mesh
	check(plate.size.x > 0.1 and plate.size.y > 0.05, "Backing plate is sized to the text: %s" % plate.size)

	print("LatencyHUD checks: %s" % ("PASS" if errors == 0 else "FAIL (%d)" % errors))
	quit(0 if errors == 0 else 1)


func _fixture() -> Dictionary:
	var path := ProjectSettings.globalize_path("res://").path_join(FIXTURE)
	return JSON.parse_string(FileAccess.get_file_as_string(path))
