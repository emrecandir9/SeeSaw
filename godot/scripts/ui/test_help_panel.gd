extends SceneTree
## Help panel and first-entry hint: each mode lists only its own controls, grouped per controller; the panel
## opens 1 m ahead at eye height and stays put; the hint shows its text and fades away. Everything is on
## render layer 2. Runs headless. Exits nonzero on failure.
##   godot --headless --path godot --script res://scripts/ui/test_help_panel.gd

var errors := 0


func check(condition: bool, description: String) -> void:
	if not condition:
		errors += 1
		push_error("FAIL: " + description)


func _initialize() -> void:
	create_timer(30.0).timeout.connect(func() -> void:
		push_error("FAIL: help panel test timed out")
		quit(1))
	_run.call_deferred()


func _has(panel: SeeSawHelpPanel, side: String, control: String, action: String) -> bool:
	return panel.rows(side).any(func(row: Array) -> bool: return row[1] == control and row[2] == action)


func _only_layer_2(node: Node) -> bool:
	for child in node.find_children("*", "VisualInstance3D", true, false):
		if (child as VisualInstance3D).layers != 2:
			return false
	return true


func _run() -> void:
	var v := SeeSawHelpPanel.new("virtual")
	root.add_child(v)
	var r := SeeSawHelpPanel.new("real")
	root.add_child(r)
	check(_has(v, "right", "Stick", "walk"), "Virtual right stick walks")
	check(not r.rows("right").any(func(row: Array) -> bool: return row[2] == "walk"), "Real world has no walk row")
	check(_has(r, "right", "A", "show / hide result") and _has(r, "right", "B", "pinned / follows you"), "Real world A and B rows")
	check(_has(r, "right", "Stick ↑↓", "paint strength") and _has(r, "right", "Stick click", "camera image"), "Real world stick rows")
	check(not v.rows("right").any(func(row: Array) -> bool: return row[1] == "A"), "Virtual room has no A row")
	check(_has(v, "left", "Stick ↑↓", "lens distance") and not _has(r, "left", "Stick ↑↓", "lens distance"), "Lens distance only in the virtual room")
	for panel: SeeSawHelpPanel in [v, r]:
		check(_has(panel, "left", "Trigger", "lens on / off") and _has(panel, "left", "X", "pin / pick up"), "Lens rows")
		check(_has(panel, "left", "Y", "only where models differ") and _has(panel, "left", "Stick ←→", "lens size"), "Lens rows 2")
		check(_has(panel, "left", "Stick click", "timings on / off") and _has(panel, "left", "☰", "this help"), "Panel rows")
		check(_has(panel, "right", "Trigger", "probe what you look at") and _has(panel, "right", "Grip", "number of groups (auto, 2–8)"), "Probe rows")
		check(panel.rows("left")[0][0] == "Comparison lens" and panel.rows("right")[0][0] == "Probe", "Groups come first per side")
		check(not panel.visible and not panel.is_open, "Starts closed")
	check(_has(v, "right", "Trigger on a tab", "Rooms or Menu") and _has(r, "right", "Trigger on a tab", "Menu"), "Card tabs per mode")

	var head := Node3D.new()
	root.add_child(head)
	head.position = Vector3(0, 1.6, 0)
	v.open(head)
	check(v.is_open and v.visible, "Opens")
	check(v.global_position.distance_to(Vector3(0, 1.6, -1.0)) < 0.01, "Opens 1 m ahead at eye height: %s" % v.global_position)
	check(v.global_basis.z.dot(head.global_position - v.global_position) > 0.99, "Faces the user")
	check(absf(v.global_basis.x.y) < 0.001, "Level")
	head.rotate_y(1.0)
	await process_frame
	check(v.global_position.distance_to(Vector3(0, 1.6, -1.0)) < 0.01, "Does not follow the head while open")
	v.toggle(head)
	check(not v.is_open and not v.visible, "Toggle closes")
	check(_only_layer_2(v) and _only_layer_2(r), "Help panels only on layer 2")
	check(v.text().contains("DINOv2 runs only while the lens is on"), "Explains when DINOv2 runs")

	var hint := SeeSawEntryHint.new()
	root.add_child(hint)
	head.rotation = Vector3.ZERO
	hint.show_for(head, 0.2)
	check(hint.visible and hint.text() == "Press ☰ on the left controller for help", "Hint text")
	check(_only_layer_2(hint), "Hint only on layer 2")
	for _i in range(120):
		await process_frame
		if not hint.visible:
			break
	await create_timer(0.8).timeout
	check(not hint.visible, "Hint fades away after its time")
	hint.show_for(head)
	hint.dismiss()
	await create_timer(0.6).timeout
	check(not hint.visible, "Dismiss hides it")
	# On the desktop there is no controller: the hint names the H key, like the card's help chip.
	hint.show_for(head, 0.2, false)
	check(hint.text() == "Press H for help", "Desktop hint names the H key: %s" % hint.text())
	hint.dismiss()

	print("Help panel checks: %s" % ("PASS" if errors == 0 else "FAIL (%d)" % errors))
	quit(1 if errors else 0)
