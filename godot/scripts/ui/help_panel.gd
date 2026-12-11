class_name SeeSawHelpPanel
extends Node3D
## The help of both modes, opened with the left ☰ button: every control on a dark panel 1 m in front of the
## user, the left controller on the left, the right one on the right, related controls grouped. Each mode
## lists only its own controls. It is placed when opened and stays put (no head follow) until closed.
##
##   var help := SeeSawHelpPanel.new("virtual")   # or "real"
##   add_child(help)
##   help.toggle(head)                            # ☰
##
## Every visual is on render layer 2, which the virtual room's capture camera (cull mask 1) does not see.

const SIZE := Vector2(0.95, 0.62)
const DISTANCE := 1.0
const PAD := 0.045
const PIXEL := 0.0008
const ROW := 0.031
const CONTROL_WIDTH := 0.16
const COLOR_HEADER := Color(1, 1, 1)
const COLOR_GROUP := Color(0.72, 0.68, 0.95) # the menu's purple accent, lighter for text on the dark panel
const FOOTER := "Each color is one group, brighter = more attention. Inside the lens DINOv2 (B), outside DINO v1 (A). DINOv2 runs only while the lens is on."

var mode := "virtual"
var is_open := false
var _rows := {"left": [], "right": []} # [group, control, action]
var _labels: Array[Label3D] = []


func _init(for_mode := "virtual") -> void:
	mode = for_mode
	name = "HelpPanel"
	visible = false
	_rows.left = [
		["Comparison lens", "Trigger", "lens on / off"],
		["Comparison lens", "X", "pin / pick up"],
		["Comparison lens", "Y", "only where models differ"],
		["Comparison lens", "Stick ←→", "lens size"],
	]
	if mode == "virtual":
		_rows.left.append(["Comparison lens", "Stick ↑↓", "lens distance"])
	_rows.left.append_array([
		["Panels", "Stick click", "timings on / off"],
		["Panels", "☰", "this help"],
	])
	_rows.right = [
		["Probe", "Trigger", "probe what you look at"],
		["Probe", "Grip", "number of groups (auto, 2–8)"],
	]
	if mode == "virtual":
		_rows.right.append(["Move", "Stick", "walk"])
	else:
		_rows.right.append_array([
			["Result window", "A", "show / hide result"],
			["Result window", "B", "pinned / follows you"],
			["Result window", "Stick ↑↓", "paint strength"],
			["Result window", "Stick click", "camera image"],
		])
	_rows.right.append(["Card buttons", "Trigger on a tab", "Rooms or Menu" if mode == "virtual" else "Menu"])
	_build()


## The rows of one side ("left" or "right"): [group, control, action], in display order.
func rows(side: String) -> Array:
	return _rows[side]


## All the panel's text, for tests and logs.
func text() -> String:
	return "\n".join(_labels.map(func(label: Label3D) -> String: return label.text))


## Places the panel DISTANCE ahead of `head` at eye height, level, facing it, and shows it.
func open(head: Node3D) -> void:
	var forward := -head.global_basis.z
	forward.y = 0.0
	forward = forward.normalized() if forward.length() > 0.01 else Vector3.FORWARD
	var at := head.global_position + forward * DISTANCE
	global_transform = Transform3D(Basis.looking_at(forward, Vector3.UP), at)
	visible = true
	is_open = true


func close() -> void:
	visible = false
	is_open = false


func toggle(head: Node3D) -> void:
	if is_open:
		close()
	else:
		open(head)


func _build() -> void:
	# Nearly opaque: the info card behind it must not show through.
	add_child(SeeSawInfoCard.rounded_panel(SIZE, Color(0.05, 0.06, 0.09, 0.985), 0.03, 6))
	var left := -SIZE.x * 0.5 + PAD
	var top := SIZE.y * 0.5 - PAD
	_text("Help", 40, Vector3(left, top, 0), COLOR_HEADER, 12)
	_text("☰ close", 24, Vector3(SIZE.x * 0.5 - PAD - 0.12, top - 0.008, 0), SeeSawInfoCard.COLOR_DIM)
	var column_top := top - 0.075
	var column_width := SIZE.x * 0.5 - PAD
	_column("Left controller", rows("left"), Vector3(left, column_top, 0))
	_column("Right controller", rows("right"), Vector3(left + column_width, column_top, 0))
	var footer := _text(FOOTER, 22, Vector3(left, -SIZE.y * 0.5 + PAD + 0.05, 0), SeeSawInfoCard.COLOR_DIM)
	footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	footer.width = (SIZE.x - 2.0 * PAD) / PIXEL


func _column(header: String, entries: Array, at: Vector3) -> void:
	_text(header, 30, at, COLOR_HEADER, 12) # the heavier weight: bigger, with a thicker outline
	var y := at.y - ROW * 1.5
	var group := ""
	for entry: Array in entries:
		if entry[0] != group:
			group = entry[0]
			y -= ROW * 0.35
			_text(group, 22, Vector3(at.x, y, 0), COLOR_GROUP)
			y -= ROW
		_text(entry[1], 24, Vector3(at.x + 0.015, y, 0), COLOR_HEADER, 10)
		_text(entry[2], 24, Vector3(at.x + 0.015 + CONTROL_WIDTH, y, 0), SeeSawInfoCard.COLOR_TEXT)
		y -= ROW


func _text(value: String, size: int, at: Vector3, color: Color, outline := 8) -> Label3D:
	var label := Label3D.new()
	label.text = value
	label.font_size = size
	label.pixel_size = PIXEL
	label.outline_size = outline
	label.outline_modulate = Color(0.05, 0.06, 0.09)
	label.position = at + Vector3(0, 0, 0.002)
	label.modulate = color
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	label.no_depth_test = true
	label.render_priority = 8
	label.outline_render_priority = 7
	label.layers = SeeSawInfoCard.LAYER
	add_child(label)
	_labels.append(label)
	return label
