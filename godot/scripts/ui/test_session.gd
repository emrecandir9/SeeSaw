extends SceneTree
## Session store checks: the first-entry hint is due once per mode, the last /health answer is remembered with
## its address and expires, stored values fall back to defaults and are clamped to each mode's range.
## Runs headless. Exits nonzero on failure.
##   godot --headless --path godot --script res://scripts/ui/test_session.gd

var errors := 0


func check(condition: bool, description: String) -> void:
	if not condition:
		errors += 1
		push_error("FAIL: " + description)


func _initialize() -> void:
	SeeSawSession.reset()
	check(SeeSawSession.groups == "auto" and SeeSawSession.paint_strength == 0.6, "Defaults")
	check(not SeeSawSession.disagreement and SeeSawSession.lens_radius < 0.0 and SeeSawSession.lens_distance < 0.0, "Lens defaults unset")
	check(SeeSawSession.hint_due("virtual"), "First virtual entry shows the hint")
	check(not SeeSawSession.hint_due("virtual"), "Second virtual entry does not")
	check(SeeSawSession.hint_due("real"), "The real world has its own first time")
	check(SeeSawSession.fresh_health().is_empty(), "No health remembered yet")
	SeeSawSession.remember_health({"status": "ok", "models": ["dino_vits16", "dinov2_vits14"]}, "http://127.0.0.1:8765/probe")
	var health := SeeSawSession.fresh_health()
	check(health.get("endpoint", "") == "http://127.0.0.1:8765/probe", "Health remembered with its address")
	check(health.get("parsed", {}).get("models", []).size() == 2, "Health answer kept")
	check(SeeSawSession.fresh_health(-1.0).is_empty(), "Too old health is ignored")
	check(SeeSawSession.clamped(-1.0, 0.05, 0.4, 0.15) == 0.15, "Unset value uses the default")
	check(SeeSawSession.clamped(0.9, 0.05, 0.4, 0.15) == 0.4, "Stored value is clamped to the mode's range")
	check(SeeSawSession.clamped(0.2, 0.05, 0.4, 0.15) == 0.2, "Stored value in range is kept")
	SeeSawSession.reset()
	check(SeeSawSession.hint_due("virtual") and SeeSawSession.fresh_health().is_empty(), "Reset clears hints and health")
	print("Session checks: %s" % ("PASS" if errors == 0 else "FAIL (%d)" % errors))
	quit(1 if errors else 0)
