extends SceneTree
## Frame-time measurement of the demo scenes with the overlay painted (A10 groundwork; not a pass/fail test).
## Prints the average and the slowest frame per scene on THIS machine; only the lab PC's numbers count.
## Needs the props (python tools/fetch_props.py) and a window (not --headless).
##   godot --path godot --script res://scripts/overlay/bench_scenes.gd
## Limit with SEESAW_TEST_SCENES=saloon,street. Frames: SEESAW_BENCH_FRAMES (default 240, after 30 warm-up).

const Support = preload("res://scripts/overlay/overlay_test_support.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var frames := int(OS.get_environment("SEESAW_BENCH_FRAMES")) if not OS.get_environment("SEESAW_BENCH_FRAMES").is_empty() else 240
	var wanted := OS.get_environment("SEESAW_TEST_SCENES")
	print("renderer: %s | GPU: %s" % [RenderingServer.get_current_rendering_method(), RenderingServer.get_video_adapter_name()])
	for scenario in SeeSawSceneBuilder.NAMES:
		if wanted.is_empty() or wanted.split(",").has(scenario):
			await _bench(scenario, frames)
	quit(0)


func _bench(scenario: String, frames: int) -> void:
	var demo: SeeSawDemoWorld = load("res://scenes/DemoWorld.tscn").instantiate()
	demo.scenario = scenario
	root.add_child(demo)
	var camera := Camera3D.new()
	camera.fov = 90.0
	demo.add_child(camera)
	camera.current = true
	camera.global_transform = Transform3D(Basis(Vector3.UP, deg_to_rad(demo.start_yaw_deg)), demo.start_position)
	for _i in range(60):
		await process_frame
		if demo.depth_provider.calibrated:
			break
	# One capture with depth and a label map, so the overlay shader does its full work.
	var viewport := SubViewport.new()
	viewport.size = Vector2i(224, 224)
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	demo.add_child(viewport)
	var capture_camera := Support.capture_camera(viewport, camera.global_transform)
	demo.depth_provider.begin_capture(capture_camera, "bench")
	await RenderingServer.frame_post_draw
	var depth: Image = demo.depth_provider.finish_capture("bench").get("image")
	var labels := Support.label_image(func(x: int, y: int) -> int: return x / 56 + 4 * (y / 112))
	demo.overlay.apply_labels(&"a", labels, Support.uniform_attention(1.0), Support.context_for(capture_camera, depth, "bench"), "bench", "dinov2_vits14")
	var triangles := 0
	for node: MeshInstance3D in get_nodes_in_group(SeeSawDemoWorld.SURFACE_GROUP):
		triangles += node.mesh.get_faces().size() / 3
	for _i in range(30):
		await process_frame
	var samples: Array[float] = []
	for _i in range(frames):
		var started := Time.get_ticks_usec()
		await process_frame
		samples.append((Time.get_ticks_usec() - started) / 1000.0)
	samples.sort()
	var total := 0.0
	for value in samples:
		total += value
	print("%-12s %7d triangles | avg %.2f ms (%.0f fps) | median %.2f ms | 99th %.2f ms | worst %.2f ms" % [
		scenario, triangles, total / samples.size(), samples.size() / total * 1000.0,
		samples[samples.size() / 2], samples[int(samples.size() * 0.99)], samples[-1]])
	demo.queue_free()
	await process_frame
