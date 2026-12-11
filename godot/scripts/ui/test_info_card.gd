extends SceneTree
## The info card's layout, filled with its longest real content (both models, a three-line lens text, all
## eight attention bars, the real world's camera note): every text fits inside the card, the left column does
## not run into the lens models or the bars, the rows do not overlap, and the card is compact: at most 0.60 m
## wide, its height follows the content (no empty band at the bottom when the last row is empty), the attention
## bars and their caption are easy to read.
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
	await _frames(3) # labels measure new text at the end of a frame; the card stacks the rows the frame after
	_check_layout(card, "with the camera note")
	var full_height := card.card_size().y
	card.details.text = "" # the virtual room has no camera note
	await _frames(3)
	_check_layout(card, "without the camera note")
	check(card.card_size().y < full_height - 0.015, "Without the last row the card is shorter: %.3f vs %.3f m" % [card.card_size().y, full_height])
	check(SeeSawInfoCard.BAR_WIDTH >= 0.02 and SeeSawInfoCard.BAR_HEIGHT >= 0.06 and card.bars_caption.font_size >= 16,
		"Bigger attention bars and caption: %.3f x %.3f m, caption %d" % [SeeSawInfoCard.BAR_WIDTH, SeeSawInfoCard.BAR_HEIGHT, card.bars_caption.font_size])
	print("Info card checks: %s" % ("PASS" if errors == 0 else "FAIL (%d)" % errors))
	quit(0 if errors == 0 else 1)


func _check_layout(card: SeeSawInfoCard, case: String) -> void:
	var size := card.card_size()
	check(size.x <= 0.60, "%s: the card is at most 0.60 m wide: %.3f" % [case, size.x])
	var pad := SeeSawInfoCard.PAD
	var inside := Rect2(-pad + 0.008, -(size.y - pad) + 0.008, size.x - 0.016, size.y - 0.016) # x right, y up
	var rects := {}
	for name: String in ["title", "chips", "help", "lens_label", "bars_caption", "backend", "backend_detail", "details"]:
		var label: Label3D = card.get(name)
		rects[name] = _rect(label)
		check(inside.encloses(rects[name]), "%s: %s fits inside the card: %s in %s" % [case, name, rects[name], inside])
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
	var left_end := maxf(rects["title"].end.x, maxf(rects["chips"].end.x, rects["help"].end.x))
	check(left_end <= 0.33, "%s: the left column is narrow: ends at %.3f m" % [case, left_end])
	var lowest := bars.position.y
	for name: String in rects:
		if (card.get(name) as Label3D).visible and not (card.get(name) as Label3D).text.is_empty():
			lowest = minf(lowest, rects[name].position.y)
	var bottom := -(size.y - pad)
	check(lowest - bottom <= 0.022, "%s: no empty band at the bottom: %.3f m between the last text and the edge" % [case, lowest - bottom])
	var rule_y := card.rule_y()
	for above in [rects["help"], rects["bars_caption"], bars]:
		check(above.position.y > rule_y, "Above the divider: %s (divider at %.3f)" % [above, rule_y])
	var rows := ["backend", "backend_detail", "details"]
	for i in range(rows.size()):
		if not (card.get(rows[i]) as Label3D).text.is_empty():
			check(rects[rows[i]].end.y < rule_y, "%s is below the divider" % rows[i])
		if i > 0:
			check(not rects[rows[i]].intersects(rects[rows[i - 1]]), "%s and %s do not overlap" % [rows[i - 1], rows[i]])


func _frames(count: int) -> void:
	for i in range(count):
		await process_frame


## A label's text area in the card's plane (x right, y up), from its mesh.
func _rect(label: Label3D) -> Rect2:
	var box := label.get_aabb()
	return Rect2(label.position.x + box.position.x, label.position.y + box.position.y, box.size.x, box.size.y)
