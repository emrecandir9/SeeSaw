extends SceneTree
## Smoke test for the desktop viewer: it starts, a capture paints the overlay, the lens toggles.
## Needs a rendering driver (not --headless). Exits nonzero on failure.

var errors := 0


func check(condition: bool, description: String) -> void:
	if not condition:
		errors += 1
		push_error("FAIL: " + description)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var viewer: Node3D = load("res://scenes/DemoWorldViewer.tscn").instantiate()
	root.add_child(viewer)
	for _i in range(60):
		await process_frame
		if viewer.demo.depth_provider.calibrated:
			break
	check(viewer.capture_now(), "Capture must start")
	await RenderingServer.frame_post_draw
	await process_frame
	await process_frame
	check(viewer.demo.overlay.has_layer(&"a") and viewer.demo.overlay.has_layer(&"b"), "A capture must fill both overlay slots")
	var key := InputEventKey.new()
	key.keycode = KEY_L
	key.pressed = true
	viewer._unhandled_key_input(key)
	await process_frame
	check(viewer.demo.overlay.lens_state().enabled, "L must switch the lens on")
	# N: next scene. The overlay of the old scene is cleared and the viewer moves to the new start position.
	var first_scene: String = viewer.demo.scenario
	var next_key := InputEventKey.new()
	next_key.keycode = KEY_N
	next_key.pressed = true
	viewer._unhandled_key_input(next_key)
	await process_frame
	check(viewer.demo.scenario != first_scene, "N must switch to another scene")
	check(not viewer.demo.overlay.has_layer(&"a") and not viewer.demo.overlay.has_layer(&"b"), "Switching scene must clear the overlay")
	var head: Camera3D = viewer.main.get_node("DesktopHead")
	check(head.position.is_equal_approx(viewer.demo.start_position), "The viewer must move to the new scene's start position")
	for _i in range(5):
		viewer._unhandled_key_input(next_key)
	await process_frame
	check(viewer.demo.scenario != "" and SeeSawSceneBuilder.NAMES.has(viewer.demo.scenario), "Cycling scenes must stay within the known scenes")
	print("DemoWorldViewer checks: %s" % ("PASS" if errors == 0 else "FAIL (%d)" % errors))
	quit(0 if errors == 0 else 1)
