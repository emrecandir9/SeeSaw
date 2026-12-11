extends SceneTree
## B1 integration test: the real MainXR + CaptureRig (Gloria) with DemoWorld (Biswarup) in WorldSlot.
## A real capture with real depth -> the asymmetric contract fixture -> overlay -> checks.
## Needs a rendering driver (not --headless). Exits nonzero on failure.
##   godot --path godot --script res://scripts/overlay/test_demo_world.gd
## Optional: SEESAW_EVIDENCE_DIR=<folder> saves screenshots there.

const Support = preload("res://scripts/overlay/overlay_test_support.gd")
const FIXTURE := "../sidecar/fixtures/contract/one_model_valid.json"
var errors := 0
var evidence := ""


func check(condition: bool, description: String) -> void:
	if not condition:
		errors += 1
		push_error("FAIL: " + description)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	evidence = OS.get_environment("SEESAW_EVIDENCE_DIR")
	var main: Node3D = load("res://scenes/MainXR.tscn").instantiate()
	main.calibration_enabled = false
	root.add_child(main)
	var demo: SeeSawDemoWorld = load("res://scenes/DemoWorld.tscn").instantiate()
	main.get_node("WorldSlot").add_child(demo)
	await physics_frame
	await physics_frame
	var rig: SeeSawCaptureRig = main.get_node("CaptureRig")
	demo.attach_capture_rig(rig)
	demo.attach_aim_source(main)
	demo.overlay.overlay_alpha = 1.0
	for _i in range(60):
		if demo.depth_provider.calibrated:
			break
		await process_frame
	check(demo.depth_provider.calibrated, "Depth provider must calibrate: " + demo.depth_provider.calibration_error)
	var surfaces := get_nodes_in_group(SeeSawDemoWorld.SURFACE_GROUP)
	print("registered surfaces: %d" % surfaces.size())
	check(surfaces.size() >= 40, "DemoWorld must register its meshes, got %d" % surfaces.size())
	check(rig.depth_provider == demo.depth_provider, "attach_capture_rig must hand over the provider")

	# Capture from the room's start position, exactly like a trigger press.
	var head: Camera3D = main.get_node("DesktopHead")
	var received: Array[CaptureSnapshot] = []
	var failures: Array[String] = []
	rig.capture_completed.connect(func(value: CaptureSnapshot) -> void: received.append(value))
	rig.capture_failed.connect(func(reason: String) -> void: failures.append(reason))
	var pose := head.global_transform
	check(rig.request_capture(pose), "Capture must start")
	await RenderingServer.frame_post_draw
	await process_frame
	check(failures.is_empty(), "Capture failed: %s" % [failures])
	check(received.size() == 1, "Capture must complete")
	if received.size() != 1:
		quit(1)
		return
	var snapshot := received[0]
	check(snapshot.projection_ready(), "Real depth must make the snapshot projection-ready")
	var depth_centre := snapshot.depth.get_pixel(112, 112).r
	print("capture depth at centre: %.3f m (back wall at 6.0 m)" % depth_centre)
	check(absf(depth_centre - 6.0) < 0.05, "Centre pixel looks at the back wall 6 m away, got %.3f" % depth_centre)
	var first_png := snapshot.rgb_png.duplicate()

	# The asymmetric fixture: group 0 is the top-left 28 x 28 block.
	var file := FileAccess.open(ProjectSettings.globalize_path("res://").path_join(FIXTURE), FileAccess.READ)
	check(file != null, "Fixture must be readable")
	if file == null:
		quit(1)
		return
	var fixture: Dictionary = JSON.parse_string(file.get_as_text())
	var item: Dictionary = fixture["results"][0]
	var labels := Image.new()
	check(labels.load_png_from_buffer(Marshalls.base64_to_raw(item["cluster_map_png_base64"])) == OK, "Fixture labels must decode")
	item["labels"] = labels
	var context := {
		"capture_id": snapshot.probe_id, "view": snapshot.view, "projection": snapshot.projection,
		"depth": snapshot.depth, "depth_available": snapshot.projection_ready(),
	}
	# First with uniform attention so every group shows its pure palette color.
	var real_attention: Array = item["attention_norm"]
	item["attention_norm"] = Support.uniform_attention(1.0)
	var response := {"probe_id": "fixture-1", "mode": "mock", "results": [item]}
	var reason := demo.overlay.apply_response(response, context)
	check(reason == "", "Fixture response must apply: " + reason)

	# The model must not see its own painting: a second capture is byte-identical to the first.
	received.clear()
	check(rig.request_capture(pose), "Second capture must start")
	await RenderingServer.frame_post_draw
	await process_frame
	check(received.size() == 1 and received[0].rgb_png == first_png, "Capture after applying the overlay must be unchanged")

	# Same viewpoint as the capture: palette colors on the surfaces, group 0 at the top-left.
	var image := await _render(pose, 224)
	_save(image, "demo_world_overlay_same_view")
	var matched := 0
	var total := 0
	for y in range(10, 214):
		for x in range(10, 214):
			var group := int(labels.get_pixel(x, y).r * 255.0 + 0.5)
			if _near_border(labels, x, y, group):
				continue # group borders carry a thin dark line (test_overlay.gd checks it)
			total += 1
			var expected := SeeSawOverlay.PALETTE[group]
			var color := image.get_pixel(x, y)
			if absf(color.r - expected.r) < 0.03 and absf(color.g - expected.g) < 0.03 and absf(color.b - expected.b) < 0.03:
				matched += 1
	var ratio := float(matched) / total
	print("DemoWorld same-view palette match: %.2f%%" % [ratio * 100.0])
	check(ratio > 0.97, "DemoWorld surfaces must show the fixture's palette colors (%.2f%%)" % [ratio * 100.0])
	var corner := image.get_pixel(14, 14)
	check(absf(corner.r - SeeSawOverlay.PALETTE[0].r) < 0.03 and absf(corner.b - SeeSawOverlay.PALETTE[0].b) < 0.03, "Fixture group 0 must land top-left (texture Y convention)")

	# Stepping sideways: evidence images (the wall behind the pillar must stay clean).
	var side := Transform3D(pose.basis, pose.origin + Vector3(2.2, 0, 0.4))
	_save(await _render(side, 448), "demo_world_after_sideways_step")
	_save(await _render(Transform3D(pose.basis.rotated(Vector3.UP, deg_to_rad(50)), pose.origin + Vector3(-1.0, 0, 0.5)), 448), "demo_world_after_turn")
	# The fixture's own attention values and the default transparency: the look the user gets.
	item["attention_norm"] = real_attention
	check(demo.overlay.apply_response(response, context) == "", "Fixture response with real attention must apply")
	demo.overlay.overlay_alpha = 0.62
	_save(await _render(pose, 448), "demo_world_default_look")
	_save(await _render(side, 448), "demo_world_default_look_sideways")
	demo.overlay.reset()
	_save(await _render(pose, 448), "demo_world_plain")

	# B2: the paired fixture (A = real DINO v1 output, B = mirrored stand-in) with the lens held ahead.
	var paired_file := FileAccess.open(ProjectSettings.globalize_path("res://").path_join("../sidecar/fixtures/contract/paired_valid.json"), FileAccess.READ)
	check(paired_file != null, "Paired fixture must be readable")
	if paired_file != null:
		var paired: Dictionary = JSON.parse_string(paired_file.get_as_text())
		for entry: Dictionary in paired["results"]:
			var map := Image.new()
			check(map.load_png_from_buffer(Marshalls.base64_to_raw(entry["cluster_map_png_base64"])) == OK, "Paired labels must decode")
			entry["labels"] = map
		demo.overlay.set_model_ids("dino_vits16", "dinov2_vits14")
		var paired_reason := demo.overlay.apply_response(paired, context)
		check(paired_reason == "", "Paired fixture must apply: " + paired_reason)
		demo.overlay.set_lens(pose.origin + pose.basis * Vector3(0.0, -0.05, -1.4), pose.basis * Vector3(0, 0, 1), 0.6, true)
		_save(await _render(pose, 448), "demo_world_lens")
		_save(await _render(Transform3D(pose.basis, pose.origin + Vector3(0.9, 0, 0.0)), 448), "demo_world_lens_sideways")
		demo.overlay.set_lens(Vector3.ZERO, Vector3(0, 0, 1), 0.6, false)
		check(demo.overlay.layer_info(&"b").get("model_id") == "dinov2_vits14", "Paired apply must fill slot B")

	print("B1 DemoWorld integration checks: %s" % ("PASS" if errors == 0 else "FAIL (%d)" % errors))
	main.queue_free()
	await process_frame
	quit(0 if errors == 0 else 1)


func _render(pose: Transform3D, size: int) -> Image:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(size, size)
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var camera := Camera3D.new()
	camera.fov = 70.0
	camera.near = 0.05
	camera.far = 100.0
	viewport.add_child(camera)
	root.add_child(viewport)
	camera.current = true
	camera.global_transform = pose
	await process_frame
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	viewport.queue_free()
	return image


func _save(image: Image, name: String) -> void:
	if evidence.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(evidence)
	image.save_png(evidence.path_join(name + ".png"))


## True if a label within 2 pixels (left, right, up, down) differs from `group`.
func _near_border(labels: Image, x: int, y: int, group: int) -> bool:
	for d in [-2, -1, 1, 2]:
		for at: Vector2i in [Vector2i(x + d, y), Vector2i(x, y + d)]:
			if int(labels.get_pixel(at.x, at.y).r * 255.0 + 0.5) != group:
				return true
	return false
