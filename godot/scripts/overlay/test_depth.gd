extends SceneTree
## B1 rendered test: the capture-depth provider against physics ray casts.
## Needs a rendering driver (not --headless). Exits nonzero on failure.
##   godot --path godot --script res://scripts/overlay/test_depth.gd

const Support = preload("res://scripts/overlay/overlay_test_support.gd")
var errors := 0


func check(condition: bool, description: String) -> void:
	if not condition:
		errors += 1
		push_error("FAIL: " + description)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var stage := Support.build_stage(world)
	for key: String in stage:
		(stage[key] as MeshInstance3D).add_to_group(SeeSawCaptureDepth.SURFACE_GROUP)
	var provider := SeeSawCaptureDepth.new()
	world.add_child(provider)
	var pose := Transform3D(Basis(), Vector3(0, 1.5, 0))
	var camera := Support.capture_camera(world, pose)
	await physics_frame
	await physics_frame
	for _i in range(10):
		if provider.calibrated:
			break
		await process_frame
	check(provider.calibrated, "Depth encoding self-test must succeed: " + provider.calibration_error)
	print("calibrated=%s srgb_encoded=%s" % [provider.calibrated, provider.srgb_encoded])
	if not provider.calibrated:
		quit(1)
		return

	provider.begin_capture(camera, "p1")
	await RenderingServer.frame_post_draw
	var result := provider.finish_capture("p1")
	check(result.get("probe_id") == "p1", "Result must echo the probe ID")
	var image: Image = result.get("image")
	check(image != null and image.get_size() == Vector2i(224, 224) and image.get_format() == Image.FORMAT_RF, "Depth must be 224 x 224 RF")
	if image == null:
		quit(1)
		return

	# Ground truth: ray cast through the centre of each pixel, depth along the camera's -Z axis.
	var space := world.get_world_3d().direct_space_state
	var view := camera.get_camera_transform().affine_inverse()
	var compared := 0
	var worst := 0.0
	var samples := {}
	for y in range(2, 224, 6):
		for x in range(2, 224, 6):
			var direction := (pose.basis * Support.pixel_ray(camera, x, y)).normalized()
			var query := PhysicsRayQueryParameters3D.create(pose.origin, pose.origin + direction * 100.0, 1)
			var hit := space.intersect_ray(query)
			var actual := image.get_pixel(x, y).r
			if hit.is_empty():
				check(is_equal_approx(actual, 100.0) or actual > 99.0, "No geometry must read as far plane at (%d,%d), got %f" % [x, y, actual])
				continue
			var expected := -(view * (hit.position as Vector3)).z
			# Skip silhouette pixels, where a half-covered texel legitimately differs.
			var neighbours := [image.get_pixel(x - 1, y).r, image.get_pixel(x + 1, y).r, image.get_pixel(x, y - 1).r, image.get_pixel(x, y + 1).r]
			var smooth := true
			for n: float in neighbours:
				if absf(n - actual) > 0.25:
					smooth = false
			if not smooth:
				continue
			var error := absf(actual - expected)
			worst = maxf(worst, error)
			compared += 1
			samples[Vector2i(x, y)] = [actual, expected]
	print("compared %d pixels, worst depth error %.5f m" % [compared, worst])
	check(compared > 800, "Too few comparable pixels: %d" % compared)
	check(worst < 0.005, "Depth must match ray casts within 5 mm, worst %.5f" % worst)
	# Centre pixel looks along -Z at the back wall's front face (z = -5.0).
	var centre := image.get_pixel(112, 112).r
	check(absf(centre - 5.0) < 0.01, "Centre pixel must see the back wall at 5.0 m, got %f" % centre)
	# The pillar (front face z = -2.0) occupies x 0.5..1.1 at the origin's height: pixel right of centre.
	var right_of_centre := image.get_pixel(112 + 40, 100).r
	check(right_of_centre < 3.0, "Pillar must be nearer than the wall, got %f" % right_of_centre)

	# The mirror follows its source: move the pillar and capture again.
	(stage["pillar"] as MeshInstance3D).get_parent().position.x += 3.0
	provider.begin_capture(camera, "p2")
	await RenderingServer.frame_post_draw
	var second := provider.finish_capture("p2")
	check(second["image"] != null and absf((second["image"] as Image).get_pixel(112 + 40, 100).r - 5.0) < 0.01, "Moved pillar must no longer occlude")
	check(image.get_pixel(112 + 40, 100).r < 3.0, "Earlier depth image must not change with later captures")

	# Wrong IDs and missing begin_capture are refused, never silently matched.
	provider.begin_capture(camera, "p3")
	var wrong := provider.finish_capture("other")
	check(wrong["image"] == null, "Mismatched probe ID must yield no image")
	await RenderingServer.frame_post_draw
	check(provider.finish_capture("p3")["image"] == null, "A pending capture is consumed by the failed finish")

	# Capture camera layer mask: a mesh on another layer must not appear.
	(stage["wall"] as MeshInstance3D).layers = 2
	provider.begin_capture(camera, "p4")
	await RenderingServer.frame_post_draw
	var hidden := provider.finish_capture("p4")["image"] as Image
	check(hidden != null and hidden.get_pixel(112, 40).r > 99.0, "Mesh outside the capture camera's cull mask must not write depth")

	print("B1 depth checks: %s" % ("PASS" if errors == 0 else "FAIL (%d)" % errors))
	world.queue_free()
	await process_frame
	quit(0 if errors == 0 else 1)
