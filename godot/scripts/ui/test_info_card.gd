extends SceneTree
## The info card's layout, filled with its longest real content (both models, a three-line lens text, all
## eight attention bars, the real world's camera note): every text fits inside the card, the left column does
## not run into the lens models or the bars, the rows do not overlap, and the card is compact (at least a
## quarter less area than the first layout's 0.74 x 0.335 m).
## `godot --headless --path godot --script res://scripts/ui/test_info_card.gd`

var errors := 0


func check(condition: bool, description: String) -> void:
	if not condition:
		errors += 1
		push_error("FAIL: " + description)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var card := SeeSawInfoCard.new()
	root.add_child(card)
	card.set_state("8 groups found", SeeSawInfoCard.COLOR_OK, "Each color is one group, brighter = more attention. Aim the lens with your left hand.")
	card.set_chips(["groups auto", "paint 60%", "lens on", "follows you", "☰ help"])
	card.set_lens_text("Inside the lens: DINOv2\nOutside: DINO v1\nY: only where they differ")
	card.show_bars([1, 1, 1, 1, 1, 1, 1, 1], PackedInt32Array([0, 1, 2, 3, 4, 5, 6, 7]))
	card.backend.text = "Backend: real · cuda · DINO v1, DINOv2  (192.168.100.200:8765)"
	card.backend_detail.text = "Last probe 0.14 s total, 0.08 s on the server  ·  DINO v1 nearest, DINOv2 nearest"
	card.details.text = "TEST IMAGE, not a camera: this computer has no camera. The Quest camera works only in the SeeSaw app installed on the headset."
	await process_frame

	var size := SeeSawInfoCard.SIZE
	check(size.x * size.y <= 0.75 * 0.74 * 0.335, "The card is compact: %.3f x %.3f m (%.0f %% of the first layout)" % [size.x, size.y, 100.0 * size.x * size.y / (0.74 * 0.335)])
	var pad := SeeSawInfoCard.PAD
	var inside := Rect2(-pad + 0.008, -(size.y - pad) + 0.008, size.x - 0.016, size.y - 0.016) # x right, y up
	var rects := {}
	for name: String in ["title", "chips", "help", "lens_label", "bars_caption", "backend", "backend_detail", "details"]:
		var label: Label3D = card.get(name)
		rects[name] = _rect(label)
		check(inside.encloses(rects[name]), "%s fits inside the card: %s in %s" % [name, rects[name], inside])
	var bars := Rect2()
	for i in range(card.bars.size()):
		var bar := card.bars[i]
		var rect := Rect2(bar.position.x - SeeSawInfoCard.BAR_WIDTH * 0.5, bar.position.y - bar.scale.y * 0.5, SeeSawInfoCard.BAR_WIDTH, bar.scale.y)
		bars = rect if i == 0 else bars.merge(rect)
	check(inside.encloses(bars), "The bars fit inside the card: %s" % bars)
	for left: String in ["title", "chips", "help"]:
		for right in [rects["lens_label"], rects["bars_caption"], bars]:
			check(not rects[left].intersects(right), "%s does not run into the right column: %s vs %s" % [left, rects[left], right])
	check(not rects["lens_label"].intersects(bars), "The lens models sit above the bars: %s vs %s" % [rects["lens_label"], bars])
	var rule_y := card.rule_y()
	for above in [rects["help"], rects["bars_caption"], bars]:
		check(above.position.y > rule_y, "Above the divider: %s (divider at %.3f)" % [above, rule_y])
	var rows := ["backend", "backend_detail", "details"]
	for i in range(rows.size()):
		check(rects[rows[i]].end.y < rule_y, "%s is below the divider" % rows[i])
		if i > 0:
			check(not rects[rows[i]].intersects(rects[rows[i - 1]]), "%s and %s do not overlap" % [rows[i - 1], rows[i]])
	print("Info card checks: %s" % ("PASS" if errors == 0 else "FAIL (%d)" % errors))
	quit(0 if errors == 0 else 1)


## A label's text area in the card's plane (x right, y up), from its mesh.
func _rect(label: Label3D) -> Rect2:
	var box := label.get_aabb()
	return Rect2(label.position.x + box.position.x, label.position.y + box.position.y, box.size.x, box.size.y)
