extends SceneTree
## Headless: godot --headless --path godot --script res://scripts/lab/test_lab_log.gd
## The frame statistics and line formatting behind the lab session log (no frames are rendered here).

const SeeSawLabLog = preload("res://scripts/lab/lab_log.gd")

var errors := 0


func check(ok: bool, message: String) -> void:
	if not ok:
		errors += 1
		push_error(message)


func _initialize() -> void:
	# 72 Hz frames (13 889 usec apart) for one second, with one 50 ms hitch in the middle.
	var interval := 13889.0
	var times := PackedInt64Array()
	var t := 0
	for i in range(73):
		times.append(t)
		t += 50000 if i == 36 else int(interval)
	var all := SeeSawLabLog.stats_between(times, 0, times[times.size() - 1], interval)
	check(all.frames == 73, "every frame in the window counts, got %s" % all.frames)
	check(absf(all.worst_frame_ms - 50.0) < 0.01, "the hitch is the worst frame, got %s" % all.worst_frame_ms)
	check(all.slow_frames == 1, "one slow frame, got %s" % all.slow_frames)
	check(absf(all.fps - 72.0 / (times[72] / 1000000.0)) < 0.01, "fps is 1 / the mean frame time, got %s" % all.fps)
	var short := SeeSawLabLog.stats_between(times, times[10] - 100, times[10] + 100, interval)
	check(short.frames == 1 and absf(short.fps - 72.0) < 0.1, "a request shorter than a frame still gets the frame rate, got %s" % short)

	# A window that starts mid-run still measures its first frame against the frame before it.
	var later := SeeSawLabLog.stats_between(times, times[37], times[40], interval)
	check(later.frames == 4, "frames 37..40, got %s" % later.frames)
	check(absf(later.worst_frame_ms - 50.0) < 0.01, "the gap into the window counts, got %s" % later.worst_frame_ms)

	check(SeeSawLabLog.stats_between(times, 2000000, 3000000, interval).is_empty(), "no frames: empty")
	check(SeeSawLabLog.stats_between(PackedInt64Array(), 0, 10, interval).is_empty(), "no times: empty")
	check(SeeSawLabLog.frame_stats(0, 10).is_empty(), "no lab log node: empty")

	check(SeeSawLabLog.format_fields({"room": "living room", "ok": true}) == " room=living_room ok=true",
		"fields are key=value with no spaces, got '%s'" % SeeSawLabLog.format_fields({"room": "living room", "ok": true}))

	print("lab log: %s" % ("PASS" if errors == 0 else "FAIL (%d)" % errors))
	quit(1 if errors else 0)
