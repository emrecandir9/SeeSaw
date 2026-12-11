extends SceneTree
## Card tabs: "Rooms" / "Menu" sit centred under the card's bottom edge without covering it, a ray picks them in the card's
## current transform (also after the card moved), pointing highlights the tab and shows a pointer line, and
## pressing emits tab_pressed. Runs headless. Exits nonzero on failure.
##   godot --headless --path godot --script res://scripts/ui/test_card_tabs.gd

var errors := 0


func check(condition: bool, description: String) -> void:
	if not condition:
		errors += 1
		push_error("FAIL: " + description)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	var card := SeeSawInfoCard.new()
	card.set_process(false) # no head: keep it where the test puts it
	holder.add_child(card)
	card.position = Vector3(-0.3, 1.2, -0.8)
	card.set_tabs(["Rooms", "Menu"])
	await process_frame
	check(card.tab_names() == ["Rooms", "Menu"], "Two tabs: %s" % [card.tab_names()])
	var eye := card.global_transform * Vector3(0.35, 0.0, 1.0)
	for name: String in ["Rooms", "Menu"]:
		var at := card.tab_position(name)
		check(card.tab_at(eye, (at - eye).normalized()) == name, "A ray at %s hits it" % name)
		check(card.to_local(at).y < -(card.card_size().y - SeeSawInfoCard.PAD), "%s sits below the card's bottom edge" % name)
	check(card.tab_at(eye, (card.global_transform * Vector3(0.3, -0.15, 0) - eye).normalized()) == "", "A ray at the card body hits no tab")
	check(card.tab_at(eye, Vector3.UP) == "", "A ray away hits nothing")
	check(card.to_local(card.tab_position("Menu")).x > card.to_local(card.tab_position("Rooms")).x, "Menu is the rightmost tab")
	var row_centre := (card.to_local(card.tab_position("Rooms")).x + card.to_local(card.tab_position("Menu")).x) * 0.5
	check(absf(row_centre - (card.card_size().x * 0.5 - SeeSawInfoCard.PAD)) < 0.001, "The tabs are centred under the card: %.3f" % row_centre)

	holder.rotate_y(deg_to_rad(30.0))
	await process_frame
	var moved_eye := card.global_transform * Vector3(0.35, 0.0, 1.0)
	var menu_at := card.tab_position("Menu")
	check(card.tab_at(moved_eye, (menu_at - moved_eye).normalized()) == "Menu", "Tab hit follows the card")

	var pressed: Array[String] = []
	card.tab_pressed.connect(func(name: String) -> void: pressed.append(name))
	check(card.point_at(moved_eye, (menu_at - moved_eye).normalized()) == "Menu", "Pointing hovers Menu")
	check(card.hovered_tab == "Menu" and card.pointer_visible(), "Hover shows the pointer line")
	check(card.press_hovered() and pressed == ["Menu"], "Pressing the hovered tab emits it")
	check(card.point_at(moved_eye, Vector3.UP, 1.0) == "" and card.hovered_tab == "" and not card.pointer_visible(), "Pointing away clears the hover and the line")
	check(not card.press_hovered() and pressed.size() == 1, "Nothing to press without a hover")

	# Easy to hold: a fresh hit counts 1.5 cm past the tab's edge; once hovered, the tab stays hovered while the
	# ray is within 3 cm of it, and for 0.3 s after it slips off (pulling the trigger moves the controller).
	var dir := func(target: Vector3) -> Vector3: return (target - moved_eye).normalized()
	var menu_local := card.to_local(menu_at)
	var past_edge := card.global_transform * (menu_local + Vector3(SeeSawInfoCard.TAB_SIZE.x * 0.5 + 0.01, 0, 0))
	check(card.tab_at(moved_eye, dir.call(past_edge)) == "Menu", "1 cm past the tab's edge still hits it")
	var above := card.global_transform * (menu_local + Vector3(0, SeeSawInfoCard.TAB_SIZE.y * 0.5 + 0.025, 0))
	check(card.tab_at(moved_eye, dir.call(above)) == "", "2.5 cm past the edge is not a fresh hit")
	card.point_at(moved_eye, dir.call(menu_at), 0.016)
	check(card.point_at(moved_eye, dir.call(above), 0.016) == "Menu", "Once hovered, 2.5 cm off keeps the hover")
	var centre_local := Vector3(card.card_size().x * 0.5 - SeeSawInfoCard.PAD, -card.card_size().y * 0.5 + SeeSawInfoCard.PAD, 0)
	var body := card.global_transform * centre_local
	check(card.point_at(moved_eye, dir.call(body), 0.1) == "Menu", "Slipping off a tab: the hover holds for a moment")
	check(card.point_at(moved_eye, dir.call(body), 0.25) == "", "and ends after 0.3 s")
	check(card.pointer_visible() and card.pointing, "On the card body the pointer shows where the ray meets the card")
	check(card.point_at(moved_eye, Vector3.UP, 0.016) == "" and not card.pointing and not card.pointer_visible(), "Off the card: no pointer")

	# Attached: the line hangs from the hand (it moves with the controller's latest pose, which the headset updates
	# just before drawing) and the dot sits on the card, where the ray meets it.
	var hand := Node3D.new()
	holder.add_child(hand)
	hand.global_transform = Transform3D(Basis.looking_at(body - moved_eye, Vector3.UP), moved_eye)
	card.hand = hand
	card.point_at(hand.global_position, -hand.global_basis.z, 0.016)
	var line := card.pointer_line()
	check(line.get_parent() == hand and line.position.x == 0.0 and line.position.y == 0.0 and line.position.z < 0.0, "The line hangs from the hand: %s under %s" % [line.position, line.get_parent()])
	check(absf(-line.position.z * 2.0 - hand.global_position.distance_to(body)) < 0.002, "The line reaches the card")
	var dot := card.pointer_dot()
	check(dot.get_parent() == card and dot.position.distance_to(card.to_local(body)) < 0.002, "The dot sits on the card where the ray meets it")
	hand.global_position += Vector3(0.01, 0, 0) # the late pose update moves the hand before drawing
	check(line.global_position.distance_to(hand.global_transform * Vector3(0, 0, line.position.z)) < 1e-4, "The line moves with the hand")
	card.hand = null

	# The card holds still while it is pointed at, and drifts after the head again afterwards.
	var head := Node3D.new()
	holder.add_child(head)
	head.global_position = card.global_position + Vector3(2, 0, 0)
	card.head = head
	card.point_at(moved_eye, dir.call(body), 0.016)
	var before := card.global_transform
	card.follow(0.5)
	check(card.global_transform.is_equal_approx(before), "Pointed at, the card does not move")
	card.point_at(moved_eye, Vector3.UP, 1.0)
	card.follow(0.5)
	check(not card.global_transform.is_equal_approx(before), "Not pointed at, it follows the head again")

	for node in card.find_children("*", "VisualInstance3D", true, false):
		if (node as VisualInstance3D).layers != 2:
			check(false, "Every card visual is on layer 2: %s" % node.name)
	print("Card tab checks: %s" % ("PASS" if errors == 0 else "FAIL (%d)" % errors))
	quit(1 if errors else 0)
