extends SceneTree
## B1 rendered test (A5, A6): colors, orientation, attention, aimed group, frustum and capture-depth
## rejection, refusal of bad responses, and "the capture never sees the overlay".
## Needs a rendering driver (not --headless). Exits nonzero on failure.
##   godot --path godot --script res://scripts/overlay/test_overlay.gd
## Optional: SEESAW_EVIDENCE_DIR=<folder> saves the rendered images there.

const Support = preload("res://scripts/overlay/overlay_test_support.gd")
const GREY := Color(0.5, 0.5, 0.5)
const CAPTURE_POSE := Transform3D(Basis(), Vector3(0, 1.5, 0))

var errors := 0
var world: Node3D
var overlay: SeeSawOverlay
var provider: SeeSawCaptureDepth
var capture_camera: Camera3D
var context: Dictionary
var evidence := ""


func check(condition: bool, description: String) -> void:
	if not condition:
		errors += 1
		push_error("FAIL: " + description)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	evidence = OS.get_environment("SEESAW_EVIDENCE_DIR")
	world = Node3D.new()
	root.add_child(world)
	Support.build_stage(world)
	overlay = SeeSawOverlay.new()
	overlay.overlay_alpha = 1.0
	world.add_child(overlay)
	check(overlay.register_surfaces(world) == 3, "Three stage meshes must be registered")
	provider = SeeSawCaptureDepth.new()
	world.add_child(provider)
	# Like the real rig: the capture camera lives in a square 224 x 224 SubViewport, so its
	# projection is square regardless of the window.
	var capture_viewport := SubViewport.new()
	capture_viewport.size = Vector2i(224, 224)
	capture_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	world.add_child(capture_viewport)
	capture_camera = Support.capture_camera(capture_viewport, CAPTURE_POSE)
	await physics_frame
	await physics_frame
	for _i in range(60):
		if provider.calibrated:
			break
		await process_frame
	check(provider.calibrated, "Depth provider must be calibrated: " + provider.calibration_error)
	if not provider.calibrated:
		quit(1)
		return
	print("renderer depth encoding: srgb_encoded=%s" % provider.srgb_encoded)

	# --- Capture with depth, then apply a label map: nothing is painted before that.
	var depth := await _capture_depth(capture_camera, "c1")
	context = Support.context_for(capture_camera, depth, "c1")
	var before := await _render(CAPTURE_POSE)
	check(_count_not_grey(before, 1) == 0, "Without a layer nothing may be painted")
	var labels := Support.label_image(func(x: int, y: int) -> int: return x / 56 + 4 * (y / 112))
	var attention := Support.uniform_attention(1.0)
	check(overlay.apply_labels(&"a", labels, attention, context, "p1", "dino_vits16") == "", "Valid layer must apply")

	await _test_colors_and_orientation(labels)
	await _test_boundary_lines()
	await _test_capture_excludes_overlay()
	await _test_attention()
	await _test_aim_highlight(labels)
	await _test_projection_oracle(labels, depth)
	await _test_refusals(labels, attention)
	await _test_straight_lines()
	await _test_reset()

	print("B1 overlay checks: %s" % ("PASS" if errors == 0 else "FAIL (%d)" % errors))
	world.queue_free()
	await process_frame
	quit(0 if errors == 0 else 1)


# A5: every pixel of the capture's own view shows the palette color of its label, top-left origin.
func _test_colors_and_orientation(labels: Image) -> void:
	var image := await _render(CAPTURE_POSE)
	_save(image, "overlay_same_view")
	var matched := 0
	var total := 0
	var first_bad := ""
	for y in range(12, 212):
		for x in range(12, 212):
			# Group boundaries carry a thin dark line (checked in _test_boundary_lines): skip 3 px around them.
			if absi(x - 56) <= 3 or absi(x - 112) <= 3 or absi(x - 168) <= 3 or absi(y - 112) <= 3:
				continue
			total += 1
			var expected := SeeSawOverlay.PALETTE[int(labels.get_pixel(x, y).r * 255.0 + 0.5)]
			if _close(image.get_pixel(x, y), expected, 0.03):
				matched += 1
			elif first_bad.is_empty():
				first_bad = "(%d,%d) got %s expected %s" % [x, y, image.get_pixel(x, y), expected]
	var ratio := float(matched) / total
	print("same-view palette match: %.2f%% of %d pixels" % [ratio * 100.0, total])
	check(ratio > 0.99, "Same-view pixels must show their group's palette color (%.2f%%), first miss %s" % [ratio * 100.0, first_bad])
	# Orientation: group 0 is the top-left block, group 7 the bottom-right block.
	check(_close(image.get_pixel(30, 30), SeeSawOverlay.PALETTE[0], 0.03), "Top-left block must be group 0 (image origin top-left)")
	check(_close(image.get_pixel(200, 200), SeeSawOverlay.PALETTE[7], 0.03), "Bottom-right block must be group 7")
	check(_close(image.get_pixel(200, 30), SeeSawOverlay.PALETTE[3], 0.03), "Top-right block must be group 3")
	check(_close(image.get_pixel(30, 200), SeeSawOverlay.PALETTE[4], 0.03), "Bottom-left block must be group 4")


# Group boundaries: a crisp fill with a thin dark line on the border, the same few screen pixels wide however
# close the surface is (no soft blended band). Outline: where the capture's view ends, a thin light line.
func _test_boundary_lines() -> void:
	for zoom: float in [1.0, 6.0]:
		var image := await _render(CAPTURE_POSE, 0xFFFFF, zoom)
		_save(image, "overlay_boundary_lines_x%d" % int(zoom))
		var dark := 0
		var blended := 0
		var darkest := 1.0
		for x in range(80, 145):
			var pixel := image.get_pixel(x, 50)
			if _close(pixel, SeeSawOverlay.PALETTE[1], 0.03) or _close(pixel, SeeSawOverlay.PALETTE[2], 0.03):
				continue
			darkest = minf(darkest, pixel.get_luminance())
			if pixel.get_luminance() < minf(SeeSawOverlay.PALETTE[1].get_luminance(), SeeSawOverlay.PALETTE[2].get_luminance()) - 0.12:
				dark += 1
			else:
				blended += 1
		check(dark >= 1 and dark <= 4, "Zoom %d: the border of groups 1 and 2 has a thin dark line (%d dark pixels, darkest %.2f)" % [zoom, dark, darkest])
		check(blended <= 3, "Zoom %d: no soft blended band beside the line (%d in-between pixels)" % [zoom, blended])
	var same := await _render(CAPTURE_POSE)
	var rim := same.get_pixel(0, 100)
	check(rim.get_luminance() > GREY.get_luminance() + 0.12, "A light outline marks the capture's edge: %s" % rim)


# A sloped border in the label map is a staircase of texels (here one step down every three columns).
# Magnified, the line must run straight along it, not trace the steps.
func _test_straight_lines() -> void:
	var labels := Support.label_image(func(x: int, y: int) -> int: return 1 if y < 80 + x / 3 else 2)
	check(overlay.apply_labels(&"a", labels, Support.uniform_attention(1.0), context, "p-slope", "dino_vits16") == "", "Sloped layer must apply")
	var image := await _render(CAPTURE_POSE, 0xFFFFF, 6.0)
	_save(image, "overlay_sloped_line")
	var xs: Array[float] = []
	var ys: Array[float] = []
	for x in range(16, 208):
		var sum := 0.0
		var count := 0
		for y in range(224):
			if image.get_pixel(x, y).get_luminance() < 0.2:
				sum += y
				count += 1
		if count > 0:
			xs.append(x)
			ys.append(sum / count)
	check(xs.size() > 150, "The sloped line is visible across the view (%d columns)" % xs.size())
	if xs.size() < 2:
		return
	# Least-squares line through the line's centres; the largest distance from it is how much it zigzags.
	var n := float(xs.size())
	var mean_x := 0.0
	var mean_y := 0.0
	for i in range(xs.size()):
		mean_x += xs[i] / n
		mean_y += ys[i] / n
	var sxy := 0.0
	var sxx := 0.0
	for i in range(xs.size()):
		sxy += (xs[i] - mean_x) * (ys[i] - mean_y)
		sxx += (xs[i] - mean_x) * (xs[i] - mean_x)
	var slope := sxy / sxx
	var worst := 0.0
	for i in range(xs.size()):
		worst = maxf(worst, absf(ys[i] - (mean_y + slope * (xs[i] - mean_x))))
	print("sloped line: slope %.3f, largest zigzag %.2f px" % [slope, worst])
	check(absf(slope - 1.0 / 3.0) < 0.03, "The line follows the border's slope (%.3f)" % slope)
	check(worst < 1.0, "Magnified, the line is straight, not stair-stepped (largest zigzag %.2f px)" % worst)


# The model must never see the overlay: a capture camera (cull mask = layer 1) shows plain surfaces.
func _test_capture_excludes_overlay() -> void:
	var image := await _render(CAPTURE_POSE, 1)
	_save(image, "capture_rgb_no_overlay")
	var painted := _count_not_grey(image, 0)
	check(painted == 0, "Capture camera must not render the overlay, %d painted pixels" % painted)


# Brightness follows attention. Exact colors differ per renderer (sRGB vs linear math), so check order.
func _test_attention() -> void:
	var labels := Support.label_image(func(x: int, _y: int) -> int: return 0 if x < 75 else (1 if x < 150 else 2))
	var attention := [1.0, 0.5, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	check(overlay.apply_labels(&"a", labels, attention, context, "p2", "dino_vits16") == "", "Attention layer must apply")
	var image := await _render(CAPTURE_POSE)
	_save(image, "overlay_attention")
	var full := image.get_pixel(40, 60)
	var half := image.get_pixel(112, 60)
	var low := image.get_pixel(190, 60)
	# Same hue family per group, so compare against each group's own full-brightness color.
	check(_close(full, SeeSawOverlay.PALETTE[0], 0.03), "Attention 1.0 must show the pure palette color")
	var fraction_half := _luma(half) / _luma(SeeSawOverlay.PALETTE[1])
	var fraction_low := _luma(low) / _luma(SeeSawOverlay.PALETTE[2])
	print("attention brightness fractions: 0.5 -> %.2f, 0.0 -> %.2f" % [fraction_half, fraction_low])
	check(fraction_low < fraction_half and fraction_half < 1.0, "Brightness must rise with attention")
	# min_brightness 0.30: attention 0 -> 0.30 of the color, attention 0.5 -> 0.65, on every renderer.
	check(absf(fraction_half - 0.65) < 0.06, "Attention 0.5 must give about 65%% brightness, got %.2f" % fraction_half)
	check(absf(fraction_low - 0.30) < 0.06, "Attention 0.0 must give about 30%% brightness, got %.2f" % fraction_low)


# Aimed group: client-side, per frame, no new probe.
func _test_aim_highlight(_labels: Image) -> void:
	var labels := Support.label_image(func(x: int, _y: int) -> int: return 0 if x < 112 else 1)
	check(overlay.apply_labels(&"a", labels, Support.uniform_attention(1.0), context, "p3", "dino_vits16") == "", "Aim layer must apply")
	overlay.overlay_alpha = 0.6
	var plain := await _render(CAPTURE_POSE)
	var space := world.get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(CAPTURE_POSE.origin, CAPTURE_POSE.origin + CAPTURE_POSE.basis * Support.pixel_ray(capture_camera, 150, 80) * 50.0, 1))
	check(not hit.is_empty(), "Aim ray must hit the stage")
	var hit_dict := {"position": [hit.position.x, hit.position.y, hit.position.z], "normal": [hit.normal.x, hit.normal.y, hit.normal.z]}
	var changes := []
	overlay.aim_group_changed.connect(func(slot: StringName, group: int) -> void: changes.append([slot, group]))
	overlay.set_aim_hit(hit_dict)
	check(overlay.group_at_point(&"a", hit.position, hit.normal) == 1, "Point under pixel (150,80) belongs to group 1")
	var aimed := await _render(CAPTURE_POSE)
	_save(aimed, "overlay_aimed_group")
	check(_luma(aimed.get_pixel(150, 80)) > _luma(plain.get_pixel(150, 80)) + 0.03, "Aimed group must be brighter")
	check(_close(aimed.get_pixel(40, 80), plain.get_pixel(40, 80), 0.01), "Other groups must be unchanged by the highlight")
	check(not changes.is_empty() and changes[-1][1] == 1, "aim_group_changed must report group 1")
	overlay.set_aim_hit({})
	check(overlay.group_at_point(&"a", Vector3(0, 1.5, 100.0)) == -1, "A point behind the capture must not have a group")
	var cleared := await _render(CAPTURE_POSE)
	check(_close(cleared.get_pixel(150, 80), plain.get_pixel(150, 80), 0.01), "An empty aim hit must clear the highlight")
	# A point inside the frustum but hidden by the pillar has no group either.
	# The pillar (x 0.5..1.1, z -2.6..-2.0) shades the back wall (z = -5) between x = 1.25 and 2.1 from the origin.
	var wall_behind_pillar := Vector3(1.7, 1.5, -5.0)
	check(overlay.group_at_point(&"a", wall_behind_pillar, Vector3(0, 0, 1)) == -1, "Wall behind the pillar was hidden from the capture camera")
	check(overlay.group_at_point(&"a", Vector3(-2.0, 1.5, -5.0), Vector3(0, 0, 1)) != -1, "Visible wall point must have a group")
	overlay.overlay_alpha = 1.0


# A6: after moving, rotating and stepping behind the pillar, paint exactly where the capture saw.
func _test_projection_oracle(labels: Image, depth: Image) -> void:
	check(overlay.apply_labels(&"a", labels, Support.uniform_attention(1.0), context, "p4", "dino_vits16") == "", "Oracle layer must apply")
	var views := {
		"sideways_step": Transform3D(Basis(), Vector3(1.6, 1.5, 0)),
		"step_left": Transform3D(Basis(), Vector3(-1.4, 1.5, 0.5)),
		"rotated_right": Transform3D(Basis(Vector3.UP, deg_to_rad(-55)), Vector3(0, 1.5, 0)),
		"far_side": Transform3D(Basis(Vector3.UP, deg_to_rad(25)), Vector3(2.4, 2.2, -1.0)),
	}
	var space := world.get_world_3d().direct_space_state
	for name: String in views:
		var pose: Transform3D = views[name]
		var image := await _render(pose)
		_save(image, "projection_" + name)
		var view_camera := Support.capture_camera(world, pose)
		var painted_expected := 0
		var painted_ok := 0
		var hidden_expected := 0
		var hidden_ok := 0
		var ambiguous := 0
		var pixels := 0
		for y in range(1, 224, 2):
			for x in range(1, 224, 2):
				var direction: Vector3 = (pose.basis * Support.pixel_ray(view_camera, x, y)).normalized()
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(pose.origin, pose.origin + direction * 80.0, 1))
				if hit.is_empty():
					continue
				pixels += 1
				var state := _expected_state(hit.position, hit.normal, depth, space)
				if state == -1:
					ambiguous += 1
					continue
				var painted := not _close(image.get_pixel(x, y), GREY, 0.045)
				if state == 1:
					painted_expected += 1
					if painted:
						painted_ok += 1
				else:
					hidden_expected += 1
					if not painted:
						hidden_ok += 1
		var wrong := (painted_expected - painted_ok) + (hidden_expected - hidden_ok)
		var decided := painted_expected + hidden_expected
		print("%s: %d pixels, %d must paint (%d ok), %d must stay clean (%d ok), %d ambiguous skipped" % [name, pixels, painted_expected, painted_ok, hidden_expected, hidden_ok, ambiguous])
		check(decided > 600, "%s: too few decidable pixels (%d)" % [name, decided])
		check(painted_expected > 100 or name == "far_side", "%s: expected some painted pixels" % name)
		check(wrong <= decided * 0.01, "%s: %d of %d decided pixels disagree with the ray-cast oracle" % [name, wrong, decided])
		check(float(ambiguous) / maxf(pixels, 1.0) < 0.35, "%s: oracle too ambiguous (%d of %d)" % [name, ambiguous, pixels])
		view_camera.queue_free()
	# The headline cases of the plan: a surface hidden behind the pillar stays clean after the sideways step.
	var side := await _render(views["sideways_step"])
	var side_camera := Support.capture_camera(world, views["sideways_step"])
	var revealed := _find_pixel_at(side_camera, views["sideways_step"], Vector3(1.7, 1.5, -5.0), space)
	if revealed.x >= 0:
		check(_close(side.get_pixel(revealed.x, revealed.y), GREY, 0.045), "Wall hidden behind the pillar must stay unpainted after a sideways step")
	else:
		check(false, "Test geometry: wall point behind the pillar is not visible from the sideways view")
	side_camera.queue_free()


func _expected_state(point: Vector3, _normal: Vector3, depth: Image, space: PhysicsDirectSpaceState3D) -> int:
	return Support.paint_oracle(point, capture_camera, CAPTURE_POSE, depth, space)


func _find_pixel_at(camera: Camera3D, pose: Transform3D, point: Vector3, space: PhysicsDirectSpaceState3D) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_distance := 0.12
	for y in range(0, 224, 2):
		for x in range(0, 224, 2):
			var direction: Vector3 = (pose.basis * Support.pixel_ray(camera, x, y)).normalized()
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(pose.origin, pose.origin + direction * 80.0, 1))
			if not hit.is_empty() and (hit.position as Vector3).distance_to(point) < best_distance:
				best_distance = (hit.position as Vector3).distance_to(point)
				best = Vector2i(x, y)
	return best


# Refused responses change nothing and say why.
func _test_refusals(labels: Image, attention: Array) -> void:
	check(overlay.apply_labels(&"a", labels, attention, context, "keep", "dino_vits16") == "", "Reference layer must apply")
	var reference := await _render(CAPTURE_POSE)
	var no_depth := context.duplicate()
	no_depth["depth"] = null
	no_depth["depth_available"] = false
	check(overlay.apply_labels(&"a", labels, attention, no_depth) != "", "A capture without depth must be refused")
	var bad_labels := labels.duplicate()
	bad_labels.set_pixel(5, 5, Color(9.0 / 255.0, 0, 0))
	check(overlay.apply_labels(&"a", bad_labels, attention, context) != "", "Label 9 must be refused")
	check(overlay.apply_labels(&"a", labels, [1, 2, 3], context) != "", "Seven or fewer attention values must be refused")
	check(overlay.apply_labels(&"a", labels, [1, 1, 1, 1, 1, 1, 1, NAN], context) != "", "Non-finite attention must be refused")
	var no_view := context.duplicate()
	no_view.erase("view")
	check(overlay.apply_labels(&"a", labels, attention, no_view) != "", "Missing saved view must be refused")
	var wrong_size := Image.create(100, 100, false, Image.FORMAT_L8)
	check(overlay.apply_labels(&"a", wrong_size, attention, context) != "", "Wrong label size must be refused")
	var after := await _render(CAPTURE_POSE)
	check(_close(after.get_pixel(30, 30), reference.get_pixel(30, 30), 0.005) and _close(after.get_pixel(200, 200), reference.get_pixel(200, 200), 0.005), "Refusals must keep the previous overlay")
	check(overlay.layer_info(&"a").get("probe_id") == "keep", "Layer info must still describe the applied probe")
	# The same through the client-shaped entry point.
	var response := {"probe_id": "px", "results": [{"model_id": "dino_vits16", "labels": labels, "attention_norm": attention}]}
	check(overlay.apply_response(response, context) == "", "Client-shaped response must apply")
	check(overlay.layer_info(&"a").get("probe_id") == "px", "apply_response must record the probe")
	var foreign := {"probe_id": "py", "results": [{"model_id": "some_other_model", "labels": labels, "attention_norm": attention}]}
	check(overlay.apply_response(foreign, context) != "", "A response for no shown model must be refused")
	check(overlay.layer_info(&"a").get("probe_id") == "px", "A refused response must not replace the layer")


func _test_reset() -> void:
	overlay.reset()
	check(not overlay.has_layer(&"a"), "Reset must remove the layer")
	var image := await _render(CAPTURE_POSE)
	check(_count_not_grey(image, 0) == 0, "Reset must clear all painting, %d painted pixels" % _count_not_grey(image, 0))


# --- helpers -----------------------------------------------------------------------------------

func _capture_depth(camera: Camera3D, probe_id: String) -> Image:
	provider.begin_capture(camera, probe_id)
	await RenderingServer.frame_post_draw
	var result := provider.finish_capture(probe_id)
	return result.get("image")


func _render(pose: Transform3D, cull_mask := 0xFFFFF, zoom := 1.0) -> Image:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(224, 224)
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var camera := Support.capture_camera(viewport, pose, cull_mask)
	root.add_child(viewport)
	camera.current = true
	camera.global_transform = pose
	if zoom != 1.0:
		camera.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(camera.fov) * 0.5) / zoom))
	await process_frame
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	viewport.queue_free()
	return image


func _close(a: Color, b: Color, tolerance: float) -> bool:
	return absf(a.r - b.r) <= tolerance and absf(a.g - b.g) <= tolerance and absf(a.b - b.b) <= tolerance


func _luma(color: Color) -> float:
	return 0.299 * color.r + 0.587 * color.g + 0.114 * color.b


func _count_not_grey(image: Image, border: int) -> int:
	var count := 0
	for y in range(border, 224 - border):
		for x in range(border, 224 - border):
			if not _close(image.get_pixel(x, y), GREY, 0.045):
				count += 1
	return count


func _save(image: Image, name: String) -> void:
	if evidence.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(evidence)
	image.save_png(evidence.path_join(name + ".png"))
