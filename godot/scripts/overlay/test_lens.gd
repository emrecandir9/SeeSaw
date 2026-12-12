extends SceneTree
## B2 rendered test (rendering part of A8): model A outside / model B inside a world-space lens, on
## the same surfaces, per eye, each model bound to its OWN capture, with capture-depth rejection for both;
## plus the optional disagreement mode (B only where it differs from A).
## Needs a rendering driver (not --headless). Exits nonzero on failure.
##   godot --path godot --script res://scripts/overlay/test_lens.gd
## Optional: SEESAW_EVIDENCE_DIR=<folder> saves the rendered images.

const Support = preload("res://scripts/overlay/overlay_test_support.gd")
const GREY := Color(0.5, 0.5, 0.5)
const MODEL_A := "dino_vits16"
const MODEL_B := "dinov2_vits14"
const POSE_A := Transform3D(Basis(), Vector3(0, 1.5, 0))
const IPD := 0.065

var errors := 0
var _simulated_multiview := false
var world: Node3D
var overlay: SeeSawOverlay
var provider: SeeSawCaptureDepth
var camera_a: Camera3D
var camera_b: Camera3D
var pose_b: Transform3D
var depth_a: Image
var depth_b: Image
var context_a: Dictionary
var context_b: Dictionary
var evidence := ""
var lens_center := Vector3(0.1, 1.5, -1.2)
var lens_normal := Vector3(0, 0, 1)
var lens_radius := 0.45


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
	overlay.register_surfaces(world)
	provider = SeeSawCaptureDepth.new()
	world.add_child(provider)
	# Two captures from different poses: model B's result comes from another probe than A's.
	pose_b = Transform3D(Basis(Vector3.UP, deg_to_rad(-12)), Vector3(0.9, 1.6, 0.3))
	camera_a = _capture_camera(POSE_A)
	camera_b = _capture_camera(pose_b)
	await physics_frame
	await physics_frame
	for _i in range(60):
		if provider.calibrated:
			break
		await process_frame
	check(provider.calibrated, "Depth provider must calibrate: " + provider.calibration_error)
	if not provider.calibrated:
		quit(1)
		return
	depth_a = await _capture_depth(camera_a, "ca")
	depth_b = await _capture_depth(camera_b, "cb")
	context_a = Support.context_for(camera_a, depth_a, "ca")
	context_b = Support.context_for(camera_b, depth_b, "cb")

	await _test_model_ids_and_atomic_pairs()
	await _test_lens_per_eye()
	# Exercise the production eye-origin helper with simulated multiview built-ins.
	# Ordinary Camera3D views alone cannot catch a shared-midpoint regression.
	var production: Shader = overlay.material().shader
	var simulated := Shader.new()
	simulated.code = production.code.replace("void fragment() {", "uniform mat4 test_head;\nuniform vec3 test_eye;\nvoid fragment() {").replace("render_eye_world(INV_VIEW_MATRIX, EYE_OFFSET)", "render_eye_world(test_head, test_eye)")
	overlay.material().shader = simulated
	_simulated_multiview = true
	await _test_lens_per_eye()
	_simulated_multiview = false
	overlay.material().shader = production
	await _test_lens_off_and_missing_b()
	await _test_aim_both_slots()
	await _test_disagreement_mode()

	print("B2 lens checks: %s" % ("PASS" if errors == 0 else "FAIL (%d)" % errors))
	world.queue_free()
	await process_frame
	quit(0 if errors == 0 else 1)


func _uniform_labels(group: int) -> Image:
	return Support.label_image(func(_x: int, _y: int) -> int: return group)


func _pair_response(labels_a: Image, labels_b: Image, attention_b := Support.uniform_attention(1.0)) -> Dictionary:
	return {"probe_id": "pair", "results": [
		{"model_id": MODEL_A, "labels": labels_a, "attention_norm": Support.uniform_attention(1.0)},
		{"model_id": MODEL_B, "labels": labels_b, "attention_norm": attention_b},
	]}


# Both models arrive in one response and bind to their own captures; a bad half refuses the whole response.
func _test_model_ids_and_atomic_pairs() -> void:
	check(overlay.apply_response(_pair_response(_uniform_labels(0), _uniform_labels(1)), context_a) != "", "Model B has no slot until its ID is set")
	overlay.reset()
	overlay.set_model_ids(MODEL_A, MODEL_B)
	check(overlay.apply_response(_pair_response(_uniform_labels(0), _uniform_labels(1)), context_a) == "", "Paired response must apply")
	check(overlay.has_layer(&"a") and overlay.has_layer(&"b"), "Both slots must hold a layer")
	check(overlay.layer_info(&"b").get("model_id") == MODEL_B, "Slot B must record its model")
	# B alone, bound to the other capture, leaves A intact.
	var only_b := {"probe_id": "only-b", "results": [{"model_id": MODEL_B, "labels": _uniform_labels(2), "attention_norm": Support.uniform_attention(1.0)}]}
	check(overlay.apply_response(only_b, context_b) == "", "A response for B alone must apply")
	check(overlay.layer_info(&"a").get("probe_id") == "pair" and overlay.layer_info(&"b").get("probe_id") == "only-b", "A must be untouched by a B-only response")
	check(overlay.layer_info(&"b").get("capture_id") == "cb", "B must bind to its own capture")
	# Atomicity: B invalid -> nothing applied, A keeps the previous result.
	var bad := _uniform_labels(3)
	bad.set_pixel(0, 0, Color(12.0 / 255.0, 0, 0))
	var refused := overlay.apply_response(_pair_response(_uniform_labels(4), bad), context_a)
	check(refused != "", "A pair with one invalid map must be refused")
	check(overlay.layer_info(&"a").get("probe_id") == "pair", "A refused pair must not update A")
	# Switching a model clears its slot.
	overlay.set_model_ids(MODEL_A, "another_model_b")
	check(not overlay.has_layer(&"b") and overlay.has_layer(&"a"), "Changing model B must clear only slot B")
	overlay.set_model_ids(MODEL_A, MODEL_B)


# The core of B2: per eye, B inside the world-space disc and A outside, matching an independent oracle.
func _test_lens_per_eye() -> void:
	overlay.reset()
	check(overlay.apply_labels(&"a", _uniform_labels(0), Support.uniform_attention(1.0), context_a, "pa", MODEL_A) == "", "A must apply")
	check(overlay.apply_labels(&"b", _uniform_labels(1), Support.uniform_attention(1.0), context_b, "pb", MODEL_B) == "", "B must apply")
	overlay.set_lens(lens_center, lens_normal, lens_radius, true)
	var views := {
		"left_eye": Transform3D(Basis(), POSE_A.origin + Vector3(-IPD * 0.5, 0, 0)),
		"right_eye": Transform3D(Basis(), POSE_A.origin + Vector3(IPD * 0.5, 0, 0)),
		"oblique_view": Transform3D(Basis(Vector3.UP, deg_to_rad(18)), Vector3(0.7, 1.6, 0.6)),
		"stepped_aside": Transform3D(Basis(), Vector3(-1.3, 1.4, 0.2)),
	}
	var space := world.get_world_3d().direct_space_state
	var inside_pixels := {}
	for name: String in views:
		var pose: Transform3D = views[name]
		var image := await _render(pose)
		_save(image, "lens_" + name)
		var view_camera := Support.capture_camera(world, pose)
		var stats := {"a_ok": 0, "a_bad": 0, "b_ok": 0, "b_bad": 0, "clean_ok": 0, "clean_bad": 0, "skipped": 0}
		var mask := {}
		for y in range(1, 224, 2):
			for x in range(1, 224, 2):
				var direction: Vector3 = (pose.basis * Support.pixel_ray(view_camera, x, y)).normalized()
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(pose.origin, pose.origin + direction * 80.0, 1))
				if hit.is_empty():
					continue
				var point: Vector3 = hit.position
				var verdict := _lens_verdict(pose.origin, direction, point.distance_to(pose.origin))
				if verdict == -1:
					stats["skipped"] += 1
					continue
				var use_b := verdict == 1
				mask[Vector2i(x, y)] = use_b
				var paints := Support.paint_oracle(point, camera_b if use_b else camera_a, pose_b if use_b else POSE_A, depth_b if use_b else depth_a, space)
				if paints == -1:
					stats["skipped"] += 1
					continue
				var pixel := image.get_pixel(x, y)
				if paints == 0:
					var clean := _close(pixel, GREY, 0.045)
					stats["clean_ok" if clean else "clean_bad"] += 1
				elif use_b:
					var ok := _close(pixel, SeeSawOverlay.PALETTE[1], 0.03)
					stats["b_ok" if ok else "b_bad"] += 1
				else:
					var ok := _close(pixel, SeeSawOverlay.PALETTE[0], 0.03)
					stats["a_ok" if ok else "a_bad"] += 1
		print("%s: %s" % [name, stats])
		check(stats["a_bad"] + stats["b_bad"] + stats["clean_bad"] <= (0.0 if _simulated_multiview else 0.005) * (stats["a_ok"] + stats["b_ok"] + stats["clean_ok"]), "%s: pixels disagree with the lens oracle: %s" % [name, stats])
		check(stats["a_ok"] > 1500, "%s: expected model A outside the lens, got %d" % [name, stats["a_ok"]])
		if name != "stepped_aside":
			check(stats["b_ok"] > 150, "%s: expected model B inside the lens, got %d" % [name, stats["b_ok"]])
		inside_pixels[name] = mask
		view_camera.queue_free()
	# Per-eye evaluation matters: the disc is seen at a different place by each eye.
	var differing := 0
	var left_mask: Dictionary = inside_pixels["left_eye"]
	var right_mask: Dictionary = inside_pixels["right_eye"]
	for key: Vector2i in left_mask:
		if right_mask.has(key) and left_mask[key] != right_mask[key]:
			differing += 1
	print("pixels whose lens membership differs between the eyes: %d" % differing)
	check(differing > 20, "The lens disc must appear shifted between the eyes (parallax), got %d differing pixels" % differing)


func _lens_verdict(eye: Vector3, direction: Vector3, surface_distance: float) -> int:
	# 1 = inside lens (B), 0 = outside (A), -1 = too close to the rim or the surface to judge.
	var denominator := direction.dot(lens_normal)
	if absf(denominator) < 1e-6:
		return 0
	var t := (lens_center - eye).dot(lens_normal) / denominator
	if t <= 0.0:
		return 0
	if absf(t - surface_distance) < 0.03:
		return -1
	if t > surface_distance:
		return 0
	var rim := (eye + direction * t).distance_to(lens_center) - lens_radius
	if absf(rim) < 0.015:
		return -1
	return 1 if rim < 0.0 else 0


func _test_lens_off_and_missing_b() -> void:
	var pose := Transform3D(Basis(), POSE_A.origin)
	overlay.set_lens(lens_center, lens_normal, lens_radius, false)
	var off := await _render(pose)
	check(_count_color(off, SeeSawOverlay.PALETTE[1]) == 0, "A disabled lens must show no model B pixels, got %d" % _count_color(off, SeeSawOverlay.PALETTE[1]))
	check(_count_color(off, SeeSawOverlay.PALETTE[0]) > 5000, "A disabled lens must show model A everywhere")
	# Enabled, but model B has no result yet: the inside is left unpainted, never filled with A.
	overlay.clear(&"b")
	overlay.set_lens(lens_center, lens_normal, lens_radius, true)
	var missing := await _render(pose)
	_save(missing, "lens_without_b")
	var tan_half := tan(deg_to_rad(35.0))
	var centre_pixel := Vector2i(roundi(112.0 + 112.0 * (lens_center.x / 1.2) / tan_half), 112)
	check(_close(missing.get_pixel(centre_pixel.x, centre_pixel.y), GREY, 0.045), "Inside the lens without a B result nothing may be painted")
	check(_close(missing.get_pixel(20, 112), SeeSawOverlay.PALETTE[0], 0.03), "Outside the lens model A must remain")
	# Non-finite or degenerate lens updates are ignored, keeping the last valid lens.
	var before := overlay.lens_state()
	overlay.set_lens(Vector3(NAN, 0, 0), lens_normal, 0.3, true)
	overlay.set_lens(lens_center, Vector3.ZERO, 0.3, true)
	check(overlay.lens_state() == before, "Invalid lens updates must be ignored")


func _test_aim_both_slots() -> void:
	overlay.reset()
	var left_right := Support.label_image(func(x: int, _y: int) -> int: return 0 if x < 112 else 1)
	var top_bottom := Support.label_image(func(_x: int, y: int) -> int: return 2 if y < 112 else 3)
	check(overlay.apply_labels(&"a", left_right, Support.uniform_attention(1.0), context_a, "qa", MODEL_A) == "", "A must apply")
	check(overlay.apply_labels(&"b", top_bottom, Support.uniform_attention(1.0), context_a, "qb", MODEL_B) == "", "B must apply")
	var space := world.get_world_3d().direct_space_state
	var direction := POSE_A.basis * Support.pixel_ray(camera_a, 150, 60)
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(POSE_A.origin, POSE_A.origin + direction * 50.0, 1))
	var changes := {}
	overlay.aim_group_changed.connect(func(slot: StringName, group: int) -> void: changes[slot] = group)
	overlay.set_aim_hit({"position": [hit.position.x, hit.position.y, hit.position.z], "normal": [hit.normal.x, hit.normal.y, hit.normal.z]})
	check(changes.get(&"a") == 1 and changes.get(&"b") == 2, "Aim must report the group in each model's own map, got %s" % [changes])
	overlay.set_aim_hit({})
	check(changes.get(&"a") == -1 and changes.get(&"b") == -1, "An empty aim hit must clear both")


# Optional disagreement mode: B's groups are matched to A's by overlap; inside the lens only the pixels
# where B's matched group differs from A's are painted, in the matched A color. Outside, A is unchanged.
func _test_disagreement_mode() -> void:
	overlay.reset()
	overlay.set_aim_hit({})
	# A: 0 on the left half, 1 on the right. B: the same split under other IDs (5 left, 3 right), except
	# that B also puts the top of the left half (y < 100) into its right-hand group 3.
	var a_map := Support.label_image(func(x: int, _y: int) -> int: return 0 if x < 112 else 1)
	var b_map := Support.label_image(func(x: int, y: int) -> int: return 3 if x >= 112 or y < 100 else 5)
	var aligned := SeeSawOverlay.align_groups(a_map, b_map)
	check(aligned.b_to_a[3] == 1 and aligned.b_to_a[5] == 0, "B group 3 must match A group 1 and 5 match 0, got %s" % [aligned.b_to_a])
	check(absf(aligned.agreement - (112.0 * 224.0 + 112.0 * 124.0) / (224.0 * 224.0)) < 1e-6, "Agreement must count the matched pixels, got %f" % aligned.agreement)
	var ids := {}
	for value in aligned.b_to_a:
		ids[value] = true
	check(ids.size() == 8, "The matching must be one-to-one, got %s" % [aligned.b_to_a])

	overlay.set_lens(lens_center, lens_normal, lens_radius, true)
	overlay.set_disagreement(true)
	# B from another capture than A: no alignment, the lens shows B as usual.
	check(overlay.apply_labels(&"a", a_map, Support.uniform_attention(1.0), context_a, "da", MODEL_A) == "", "A must apply")
	check(overlay.apply_labels(&"b", b_map, Support.uniform_attention(1.0), context_b, "db-other", MODEL_B) == "", "B must apply")
	check(not overlay.alignment().ready, "A and B of different captures must not be aligned")
	check(overlay.material().get_shader_parameter("disagreement_mode") == false, "Disagreement mode must stay off in the shader without alignment")
	# Same capture: aligned, the shader mode turns on.
	check(overlay.apply_labels(&"b", b_map, Support.uniform_attention(1.0), context_a, "db", MODEL_B) == "", "B must apply")
	check(overlay.alignment().ready and overlay.alignment().b_to_a[3] == 1, "A and B of one capture must be aligned")
	check(overlay.material().get_shader_parameter("disagreement_mode") == true, "Disagreement mode must reach the shader")

	var pose := Transform3D(Basis(), POSE_A.origin)
	var image := await _render(pose)
	_save(image, "lens_disagreement")
	# Boxes in render pixels (the render camera is the capture camera); the lens disc spans about
	# x 65..185, y 52..172 here.
	var disagree := _box_share(image, Rect2i(80, 70, 20, 20), SeeSawOverlay.PALETTE[1])
	# Where they agree the lens is not fully clear: a faint white tint (agree_tint), so a 94 % lens does not look empty.
	var tinted: Color = GREY.lerp(Color.WHITE, float(RenderingServer.shader_get_parameter_default(overlay.material().shader.get_rid(), "agree_tint")))
	var agree_left := _box_share(image, Rect2i(80, 125, 20, 20), tinted, 0.03)
	var agree_right := _box_share(image, Rect2i(135, 100, 25, 25), tinted, 0.03)
	var bare := _box_share(image, Rect2i(80, 125, 20, 20), GREY, 0.012)
	var outside_a := _box_share(image, Rect2i(8, 100, 20, 20), SeeSawOverlay.PALETTE[0])
	print("disagreement shares: differing %.2f, agreeing left %.2f, agreeing right %.2f, outside A %.2f" % [disagree, agree_left, agree_right, outside_a])
	check(disagree > 0.9, "Where B differs from A the lens must paint B in the matched A color")
	check(agree_left > 0.9 and agree_right > 0.9, "Where B agrees with A the lens shows only the faint tint (%.2f, %.2f)" % [agree_left, agree_right])
	# A bright outline around the disagreeing region: its right edge (A changes, x = 112) and its bottom edge
	# (B changes, y = 100), a few pixels wide.
	var right_edge := _bright_run(image, Vector2i(100, 80), Vector2i(1, 0), 25)
	var bottom_edge := _bright_run(image, Vector2i(88, 88), Vector2i(0, 1), 25)
	check(right_edge >= 2 and right_edge <= 5, "The disagreeing region's edge against agreeing A is outlined (%d bright pixels)" % right_edge)
	check(bottom_edge >= 2 and bottom_edge <= 5, "The disagreeing region's edge against agreeing B is outlined (%d bright pixels)" % bottom_edge)
	check(_bright_run(image, Vector2i(80, 125), Vector2i(1, 0), 20) == 0, "Inside the agreeing part there is no outline")
	check(_bright_run(image, Vector2i(100, 125), Vector2i(1, 0), 25) == 0, "Where A and B change group at the same place and agree on both sides, no outline")
	check(bare < 0.1, "The agreeing part is not fully clear (%.2f bare)" % bare)
	check(outside_a > 0.9, "Outside the lens model A must be unchanged")
	# Mode off: the lens shows B in its own colors again.
	overlay.set_disagreement(false)
	var normal := await _render(pose)
	check(_box_share(normal, Rect2i(80, 125, 20, 20), SeeSawOverlay.PALETTE[5]) > 0.9, "With the mode off the lens must show B's own colors")
	overlay.set_lens(lens_center, lens_normal, lens_radius, false)


# --- helpers -----------------------------------------------------------------------------------

## Near-white pixels along a line of `steps` pixels from `start` in `step` direction.
func _bright_run(image: Image, start: Vector2i, step: Vector2i, steps: int) -> int:
	var count := 0
	for i in range(steps):
		var at := start + step * i
		if image.get_pixel(at.x, at.y).get_luminance() > 0.85:
			count += 1
	return count


func _box_share(image: Image, box: Rect2i, color: Color, tolerance := 0.03) -> float:
	var hits := 0
	for y in range(box.position.y, box.end.y):
		for x in range(box.position.x, box.end.x):
			if _close(image.get_pixel(x, y), color, tolerance):
				hits += 1
	return float(hits) / float(box.get_area())


func _capture_camera(pose: Transform3D) -> Camera3D:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(224, 224)
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	world.add_child(viewport)
	return Support.capture_camera(viewport, pose)


func _capture_depth(camera: Camera3D, probe_id: String) -> Image:
	provider.begin_capture(camera, probe_id)
	await RenderingServer.frame_post_draw
	return provider.finish_capture(probe_id).get("image")


func _render(pose: Transform3D) -> Image:
	if _simulated_multiview:
		var offset := Vector3(-IPD * 0.5 if pose.origin.x < 0 else IPD * 0.5, 0, 0)
		var shared_view := Transform3D(pose.basis, pose.origin - pose.basis * offset)
		overlay.material().set_shader_parameter("test_head", Projection(shared_view))
		overlay.material().set_shader_parameter("test_eye", offset)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(224, 224)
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


func _close(a: Color, b: Color, tolerance: float) -> bool:
	return absf(a.r - b.r) <= tolerance and absf(a.g - b.g) <= tolerance and absf(a.b - b.b) <= tolerance


func _count_color(image: Image, color: Color) -> int:
	var count := 0
	for y in range(224):
		for x in range(224):
			if _close(image.get_pixel(x, y), color, 0.03):
				count += 1
	return count


func _save(image: Image, name: String) -> void:
	if evidence.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(evidence)
	image.save_png(evidence.path_join(name + ".png"))
