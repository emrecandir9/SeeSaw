extends SceneTree
## B3 rendered test: the three prop-filled demo scenes (living room, saloon, street).
## For each scene: all props load, depth is captured, the labels are painted exactly where the capture saw them
## after moving and turning (checked against a physics ray-cast oracle, on real furniture and props), a surface
## hidden from the capture stays clean, and both models show with the lens.
## Needs the props (python tools/fetch_props.py) and a rendering driver (not --headless).
##   godot --path godot --script res://scripts/overlay/test_scenes.gd
## Optional: SEESAW_EVIDENCE_DIR=<folder> saves images; SEESAW_TEST_SCENES=saloon,street limits the scenes.

const Support = preload("res://scripts/overlay/overlay_test_support.gd")
const PAIRED := "../sidecar/fixtures/contract/paired_valid.json"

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
	if not SeeSawProps.available("Sofa_01"):
		print("B3 scene checks: SKIPPED (props missing; run python tools/fetch_props.py)")
		quit(0)
		return
	var wanted := OS.get_environment("SEESAW_TEST_SCENES")
	for scenario in ["living_room", "saloon", "street"]:
		if wanted.is_empty() or wanted.split(",").has(scenario):
			await _test_scenario(scenario)
	print("B3 scene checks: %s" % ("PASS" if errors == 0 else "FAIL (%d)" % errors))
	quit(0 if errors == 0 else 1)


func _test_scenario(scenario: String) -> void:
	print("--- %s" % scenario)
	var demo: SeeSawDemoWorld = load("res://scenes/DemoWorld.tscn").instantiate()
	demo.scenario = scenario
	root.add_child(demo)
	await physics_frame
	await physics_frame
	for _i in range(60):
		if demo.depth_provider.calibrated:
			break
		await process_frame
	check(demo.depth_provider.calibrated, "%s: depth provider must calibrate: %s" % [scenario, demo.depth_provider.calibration_error])
	check(demo.scenario == scenario, "%s: scenario must be applied (SEESAW_SCENE set?)" % scenario)
	check(demo.missing_props.is_empty(), "%s: props missing: %s" % [scenario, demo.missing_props])
	var surfaces := get_nodes_in_group(SeeSawDemoWorld.SURFACE_GROUP)
	var triangles := 0
	for node: MeshInstance3D in surfaces:
		triangles += node.mesh.get_faces().size() / 3
	print("%s: %d surfaces registered, %d triangles" % [scenario, surfaces.size(), triangles])
	check(surfaces.size() >= 30, "%s: expected a furnished scene, got %d meshes" % [scenario, surfaces.size()])
	var overlay := demo.overlay
	overlay.overlay_alpha = 1.0

	# Capture with depth, like the rig: a square 224 x 224 viewport.
	var pose := Transform3D(Basis(Vector3.UP, deg_to_rad(demo.start_yaw_deg)), demo.start_position)
	var capture_viewport := SubViewport.new()
	capture_viewport.size = Vector2i(224, 224)
	capture_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	demo.add_child(capture_viewport)
	var capture_camera := Support.capture_camera(capture_viewport, pose)
	demo.depth_provider.begin_capture(capture_camera, "c-" + scenario)
	await RenderingServer.frame_post_draw
	var depth: Image = demo.depth_provider.finish_capture("c-" + scenario).get("image")
	check(depth != null, "%s: capture depth must be produced" % scenario)
	if depth == null:
		demo.queue_free()
		return
	# Open sky has no surface: its depth is the far plane (100 m) and there is nothing to paint there.
	var nearest := 1e9
	var farthest := 0.0
	var sky := 0
	for y in range(0, 224, 8):
		for x in range(0, 224, 8):
			var metres := depth.get_pixel(x, y).r
			if metres >= 99.9:
				sky += 1
				continue
			nearest = minf(nearest, metres)
			farthest = maxf(farthest, metres)
	print("%s: capture depth %.2f m .. %.2f m, %d of 784 samples are sky" % [scenario, nearest, farthest, sky])
	check(nearest > 0.1 and farthest < 60.0, "%s: depth must be plausible" % scenario)
	check(sky < 784 * 0.3, "%s: too much of the start view is empty sky" % scenario)

	var context := Support.context_for(capture_camera, depth, "c-" + scenario)
	var labels := Support.label_image(func(x: int, y: int) -> int: return x / 56 + 4 * (y / 112))
	check(overlay.apply_labels(&"a", labels, Support.uniform_attention(1.0), context, "p-" + scenario, "dinov2_vits14") == "", "%s: layer must apply" % scenario)

	# Same view: palette colors where the capture looked.
	var painted_same := await _render(demo, pose, 224)
	var matched := 0
	var total := 0
	for y in range(12, 212):
		for x in range(12, 212):
			if depth.get_pixel(x, y).r >= 99.9:
				continue
			total += 1
			var expected := SeeSawOverlay.PALETTE[int(labels.get_pixel(x, y).r * 255.0 + 0.5)]
			var color := painted_same.get_pixel(x, y)
			if absf(color.r - expected.r) < 0.03 and absf(color.g - expected.g) < 0.03 and absf(color.b - expected.b) < 0.03:
				matched += 1
	var same_ratio := float(matched) / total
	print("%s: same-view palette match %.2f%%" % [scenario, same_ratio * 100.0])
	check(same_ratio > 0.93, "%s: same-view must show the label colors (%.2f%%)" % [scenario, same_ratio * 100.0])

	# Moving and turning: painted exactly where the oracle says the capture saw the surface.
	var views := {
		"step_right": Transform3D(pose.basis, pose.origin + Vector3(1.3, 0, 0)),
		"step_left_back": Transform3D(pose.basis, pose.origin + Vector3(-1.3, 0, 0.7)),
		"turn_right": Transform3D(pose.basis.rotated(Vector3.UP, deg_to_rad(-40)), pose.origin + Vector3(0.4, 0, 0)),
		"turn_left": Transform3D(pose.basis.rotated(Vector3.UP, deg_to_rad(40)), pose.origin + Vector3(-0.4, 0, 0)),
		"raised": Transform3D(pose.basis.rotated(Vector3.RIGHT, deg_to_rad(-12)), pose.origin + Vector3(0.8, 0.5, 0.4)),
	}
	var space := demo.get_world_3d().direct_space_state
	for name: String in views:
		var view_pose: Transform3D = views[name]
		var painted_image := await _render(demo, view_pose, 224)
		overlay.overlay_alpha = 0.0
		var plain_image := await _render(demo, view_pose, 224)
		overlay.overlay_alpha = 1.0
		var view_camera := Support.capture_camera(demo, view_pose)
		var expect_paint := 0
		var ok_paint := 0
		var expect_clean := 0
		var ok_clean := 0
		var ambiguous := 0
		var pixels := 0
		for y in range(1, 224, 2):
			for x in range(1, 224, 2):
				var direction: Vector3 = (view_pose.basis * Support.pixel_ray(view_camera, x, y)).normalized()
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(view_pose.origin, view_pose.origin + direction * 80.0, 1))
				if hit.is_empty():
					continue
				pixels += 1
				var state := Support.paint_oracle(hit.position, capture_camera, pose, depth, space)
				if state == -1:
					ambiguous += 1
					continue
				var painted := _differs(painted_image.get_pixel(x, y), plain_image.get_pixel(x, y))
				if state == 1:
					expect_paint += 1
					ok_paint += 1 if painted else 0
				else:
					expect_clean += 1
					ok_clean += 1 if not painted else 0
		view_camera.queue_free()
		var decided := expect_paint + expect_clean
		var wrong := (expect_paint - ok_paint) + (expect_clean - ok_clean)
		print("%s/%s: %d px, must paint %d (%d ok), must stay clean %d (%d ok), ambiguous %d" % [scenario, name, pixels, expect_paint, ok_paint, expect_clean, ok_clean, ambiguous])
		check(decided > 500, "%s/%s: too few decidable pixels (%d)" % [scenario, name, decided])
		check(wrong <= decided * 0.03, "%s/%s: %d of %d decided pixels disagree with the ray-cast oracle" % [scenario, name, wrong, decided])
		check(float(ambiguous) / maxf(pixels, 1.0) < 0.5, "%s/%s: oracle too ambiguous (%d of %d)" % [scenario, name, ambiguous, pixels])
		check(expect_clean > 0 or name == "turn_left" or name == "turn_right", "%s/%s: expected some surface hidden from the capture" % [scenario, name])

	# Evidence images and the lens.
	overlay.overlay_alpha = 0.0
	_save(await _render(demo, pose, 448), scenario + "_plain")
	overlay.overlay_alpha = 0.62
	_save(await _render(demo, pose, 448), scenario + "_painted")
	_save(await _render(demo, views["step_right"], 448), scenario + "_painted_after_step")
	var paired_file := FileAccess.open(ProjectSettings.globalize_path("res://").path_join(PAIRED), FileAccess.READ)
	check(paired_file != null, "Paired fixture must be readable")
	if paired_file != null:
		var paired: Dictionary = JSON.parse_string(paired_file.get_as_text())
		for entry: Dictionary in paired["results"]:
			var map := Image.new()
			map.load_png_from_buffer(Marshalls.base64_to_raw(entry["cluster_map_png_base64"]))
			entry["labels"] = map
		overlay.set_model_ids("dinov2_vits14", "dino_vits16")
		paired["results"][1]["model_id"] = "dino_vits16"
		check(overlay.apply_response(paired, context) == "", "%s: paired response must apply" % scenario)
		overlay.set_lens(pose.origin + pose.basis * Vector3(0.0, -0.05, -1.4), pose.basis * Vector3(0, 0, 1), 0.6, true)
		_save(await _render(demo, pose, 448), scenario + "_lens")
		overlay.set_lens(Vector3.ZERO, Vector3(0, 0, 1), 0.6, false)

	# Switching scene at runtime clears the overlay and rebuilds the room.
	demo.set_scenario("test_room")
	check(not overlay.has_layer(&"a"), "%s: switching scene must clear the overlay" % scenario)
	check(get_nodes_in_group(SeeSawDemoWorld.SURFACE_GROUP).size() >= 40, "%s: test room must be rebuilt after a switch" % scenario)
	demo.queue_free()
	await process_frame


func _differs(a: Color, b: Color) -> bool:
	return maxf(maxf(absf(a.r - b.r), absf(a.g - b.g)), absf(a.b - b.b)) > 0.05


func _render(demo: Node3D, pose: Transform3D, size: int) -> Image:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(size, size)
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var camera := Support.capture_camera(viewport, pose, 0xFFFFF)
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
