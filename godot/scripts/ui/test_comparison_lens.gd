extends SceneTree
## Y2 checks: toggle, positioning (held, pinned, distance), resizing, A/B labels and the optional
## disagreement mode work, and the lens
## hands the overlay the interface values (centre, normal, radius, enabled, model IDs) every frame.
## Runs headless. Exits nonzero on failure.
##   godot --headless --path godot --script res://scripts/ui/test_comparison_lens.gd

const A := "dino_vits16"
const B := "dinov2_vits14"

var errors := 0


func check(condition: bool, description: String) -> void:
	if not condition:
		errors += 1
		push_error("FAIL: " + description)


func _initialize() -> void:
	_run.call_deferred()


func _key(lens: SeeSawComparisonLens, keycode: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	lens._unhandled_input(event)


func _frames(count := 2) -> void:
	for _i in range(count):
		await process_frame


func _run() -> void:
	var overlay := SeeSawOverlay.new()
	root.add_child(overlay)
	var holder := Node3D.new()
	root.add_child(holder)
	holder.global_transform = Transform3D(Basis(Vector3.UP, 0.5), Vector3(0.3, 1.5, 2.0))
	var lens: SeeSawComparisonLens = load("res://scenes/ComparisonLens.tscn").instantiate()
	root.add_child(lens)
	lens.attach(overlay, A, B)
	lens.holder = holder
	var label: Label3D = lens.get_node("Label")
	var rim: MeshInstance3D = lens.get_node("Rim")

	check(overlay.model_a_id == A and overlay.model_b_id == B, "Model IDs reach the overlay")
	check(rim.layers == 2 and label.layers == 2, "Rim and labels are on layer 2, so captures do not see them")
	var pill: MeshInstance3D = lens.get_node_or_null("Label/Pill")
	check(pill != null and pill.layers == 2, "The label has a dark pill behind it, on layer 2")
	check(lens.requested_models() == [A], "Lens off: only model A is requested")
	await _frames()
	check(not overlay.lens_state().enabled and not rim.visible, "Starts off")

	# Toggle on: the overlay gets the disc in front of the holder, facing along it.
	_key(lens, KEY_L)
	await _frames()
	var state := overlay.lens_state()
	var expected := holder.global_transform * Vector3(0, 0, -lens.distance)
	check(state.enabled and rim.visible and label.visible, "L switches the lens on")
	check(state.center.is_equal_approx(expected), "Centre is %s m in front of the holder" % lens.distance)
	check(state.normal.is_equal_approx(holder.global_basis.z.normalized()), "Normal is the holder's forward axis")
	check(is_equal_approx(state.radius, lens.radius), "Radius reaches the overlay")
	check(lens.requested_models() == [A, B], "Lens on: models A and B are requested")
	check(label.text.contains("Inside: DINOv2") and label.text.contains("Outside: DINO v1"), "Labels name both models:\n" + label.text)
	check(label.text.contains("Probe first, then the lens shows DINOv2"), "With nothing captured, the label says to probe first:\n" + label.text)
	check(not label.text.contains("no B result yet"), "No 'probe to fill' line: the lens fills itself")

	# A B result fills the lens; the hint goes away.
	var labels := Image.create(224, 224, false, Image.FORMAT_L8)
	var depth := Image.create(224, 224, false, Image.FORMAT_RF)
	depth.fill(Color(5, 0, 0))
	var context := {"view": Transform3D.IDENTITY, "projection": Projection.create_perspective(60, 1, 0.05, 50), "depth": depth, "depth_available": true}
	overlay.apply_labels(SeeSawOverlay.SLOT_B, labels, [1, 1, 1, 1, 1, 1, 1, 1], context, "p-1", B)
	await _frames()
	check(overlay.has_layer(SeeSawOverlay.SLOT_B), "Test B layer applied")
	check(not label.text.contains("no B result yet"), "Hint disappears once B is shown")

	# Optional disagreement mode: off by default, B toggles it, the overlay and the label follow.
	check(not lens.disagreement and not overlay.disagreement_enabled(), "Disagreement mode starts off")
	check(not label.text.contains("Disagreement") and label.text.contains("B key: show only where the models disagree"), "While the mode is off the label hints at the B key:\n" + label.text)
	_key(lens, KEY_B)
	await _frames()
	check(lens.disagreement and overlay.disagreement_enabled(), "B switches disagreement mode on in the lens and the overlay")
	check(label.text.contains("probe to compare the models"), "Without A and B of one capture the label asks for a probe:\n" + label.text)
	context["capture_id"] = "c-2"
	var left_right := Image.create(224, 224, false, Image.FORMAT_L8)
	left_right.fill_rect(Rect2i(112, 0, 112, 224), Color(1.0 / 255.0, 0, 0))
	overlay.apply_labels(SeeSawOverlay.SLOT_A, labels, [1, 1, 1, 1, 1, 1, 1, 1], context, "p-2", A)
	overlay.apply_labels(SeeSawOverlay.SLOT_B, left_right, [1, 1, 1, 1, 1, 1, 1, 1], context, "p-2", B)
	await _frames()
	check(label.text.contains("50% agree"), "With A and B of one capture the label shows the agreement:\n" + label.text)
	_key(lens, KEY_B)
	await _frames()
	check(not lens.disagreement and not overlay.disagreement_enabled() and not label.text.contains("Disagreement") and label.text.contains("B key:"), "B switches it off again and the hint returns")

	# Moving the holder moves the lens; pinning keeps it where it is.
	holder.global_position += Vector3(1, 0, 0)
	await _frames()
	check(overlay.lens_state().center.is_equal_approx(holder.global_transform * Vector3(0, 0, -lens.distance)), "Held lens follows the holder")
	_key(lens, KEY_F)
	var pinned_at: Vector3 = overlay.lens_state().center
	holder.global_position += Vector3(0, 0, -2)
	holder.rotate_y(1.0)
	await _frames()
	check(lens.pinned and overlay.lens_state().center.is_equal_approx(pinned_at), "Pinned lens stays in the world")
	check(label.text.contains("pinned"), "Label shows pinned")
	_key(lens, KEY_F)
	await _frames()
	# The label stays upright when the hand rolls (it does not tilt with the wrist).
	holder.rotate_object_local(Vector3.FORWARD, deg_to_rad(40.0))
	await _frames()
	check(label.global_basis.y.normalized().dot(Vector3.UP) > 0.99, "The label stays upright when the hand rolls: %s" % label.global_basis.y)
	holder.rotate_object_local(Vector3.FORWARD, deg_to_rad(-40.0))
	check(not lens.pinned and overlay.lens_state().center.is_equal_approx(holder.global_transform * Vector3(0, 0, -lens.distance)), "Unpinned lens returns to the holder")

	# Resize and distance, clamped.
	var before := lens.radius
	_key(lens, KEY_BRACKETRIGHT)
	await _frames()
	check(lens.radius > before and is_equal_approx(overlay.lens_state().radius, lens.radius), "] grows the lens and the overlay follows")
	for _i in range(60):
		_key(lens, KEY_BRACKETLEFT)
	check(is_equal_approx(lens.radius, SeeSawComparisonLens.MIN_RADIUS), "Radius is clamped")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	var near := lens.distance
	lens._unhandled_input(wheel)
	check(lens.distance > near, "Mouse wheel moves the lens further")

	# Toggle off hides B but keeps it (the caller discards it when a newer A arrives); A only is requested again.
	_key(lens, KEY_L)
	await _frames()
	check(not overlay.lens_state().enabled and not rim.visible, "L switches the lens off")
	check(overlay.has_layer(SeeSawOverlay.SLOT_B), "Switching off keeps model B's layer for this capture")
	check(lens.requested_models() == [A], "Lens off again: only A")

	# Headset: buttons on the left controller, and no lens while that controller is not tracked.
	var hand := XRController3D.new()
	root.add_child(hand)
	lens.holder = hand
	lens.bind_controller(hand)
	hand.button_pressed.emit("trigger_click")
	await _frames()
	check(lens.enabled, "Left trigger toggles the lens on")
	check(not overlay.lens_state().enabled and not rim.visible, "An untracked controller hides the lens instead of leaving it at a stale pose")
	hand.button_pressed.emit("ax_button")
	await _frames()
	check(lens.pinned and overlay.lens_state().enabled, "X pins the lens; a pinned lens stays shown without tracking")
	check(label.text.contains("Y: show only where the models disagree"), "With a controller bound the hint names Y:\n" + label.text)
	hand.button_pressed.emit("by_button")
	await _frames()
	check(lens.disagreement and overlay.disagreement_enabled(), "Y switches disagreement mode on")
	hand.button_pressed.emit("by_button")
	check(not lens.disagreement, "Y switches it off")
	hand.button_pressed.emit("ax_button")
	hand.button_pressed.emit("trigger_click")
	await _frames()
	check(not lens.enabled, "Left trigger toggles it off")

	# No model B available (real backend before the 1 Dec choice): the lens says so and requests A only.
	lens.set_model_ids(A, "")
	lens.set_enabled(true)
	check(lens.requested_models() == [A], "Without model B only A is requested")
	check(label.text.contains("no model B"), "Label says there is no model B")
	check(not label.text.contains("disagree"), "Without model B there is no disagreement hint")

	print("ComparisonLens checks: %s" % ("PASS" if errors == 0 else "FAIL (%d)" % errors))
	quit(0 if errors == 0 else 1)
