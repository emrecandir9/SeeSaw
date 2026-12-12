extends SceneTree
## Backend check: the failure message names every address tried, the /health URL comes from the probe URL,
## and two unreachable addresses give one failure after both were tried. Closed local ports stand in for an
## unreachable backend. Runs headless. Exits nonzero on failure.
##   godot --headless --path godot --script res://scripts/ui/test_backend_check.gd

var errors := 0


func check(condition: bool, description: String) -> void:
	if not condition:
		errors += 1
		push_error("FAIL: " + description)


func _initialize() -> void:
	create_timer(30.0).timeout.connect(func() -> void:
		push_error("FAIL: backend check test timed out")
		quit(1))
	_run.call_deferred()


func _run() -> void:
	check(SeeSawBackendCheck.failure_message("http://127.0.0.1:8765/probe", "http://10.5.5.102:8765/probe")
		== "Backend not reachable (cable 127.0.0.1:8765, Wi-Fi 10.5.5.102:8765)", "Names both addresses")
	check(SeeSawBackendCheck.failure_message("http://127.0.0.1:8765/probe", "")
		== "Backend not reachable (cable 127.0.0.1:8765)", "No fallback, one address")
	check(SeeSawBackendCheck.failure_message("http://10.5.5.102:8765/probe", "")
		== "Backend not reachable (Wi-Fi 10.5.5.102:8765)", "A network address is Wi-Fi")
	check(SeeSawBackendCheck.health_url("http://127.0.0.1:8765/probe") == "http://127.0.0.1:8765/health", "Health URL")

	var node := SeeSawBackendCheck.new()
	root.add_child(node)
	var outcome: Array = []
	node.finished.connect(func(ok: bool, _parsed: Dictionary, endpoint: String) -> void: outcome.append([ok, endpoint]))
	check(not node.running, "Not running before start")
	SeeSawSession.remember_health({"models": []}, "old")
	node.start("http://127.0.0.1:9/probe", "http://127.0.0.1:10/probe", 1.0)
	check(node.running, "Running after start")
	for _i in range(600):
		if not outcome.is_empty():
			break
		await process_frame
	check(outcome.size() == 1 and outcome[0][0] == false, "Both refused: one failure: %s" % [outcome])
	check(node.tried == ["http://127.0.0.1:9/probe", "http://127.0.0.1:10/probe"], "Tried primary, then fallback: %s" % [node.tried])
	check(not node.running, "Not running after the answer")
	check(SeeSawSession.fresh_health().is_empty(), "Failed health check invalidates previous success")
	print("Backend check checks: %s" % ("PASS" if errors == 0 else "FAIL (%d)" % errors))
	quit(1 if errors else 0)
