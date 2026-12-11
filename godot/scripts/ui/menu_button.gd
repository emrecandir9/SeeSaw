class_name SeeSawMenuButton
extends RefCounted
## Desktop navigation (owner: Yernur): clickable buttons at the top right of the window, "< Menu" back to the
## start menu (Virtual room / Real world), "< Rooms" to the room picker. In the headset the same ways back are
## tabs on the info card (SeeSawInfoCard.set_tabs), picked by pointing with the right controller.


## Buttons at the top right of the window, each {"text": ..., "page": ...}. Returns the row.
static func add_desktop_buttons(parent: Node, buttons: Array[Dictionary]) -> HBoxContainer:
	var layer := CanvasLayer.new()
	layer.layer = 10
	parent.add_child(layer)
	var row := HBoxContainer.new()
	row.name = "NavigationButtons"
	row.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 12)
	row.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	row.add_theme_constant_override("separation", 8)
	layer.add_child(row)
	for entry in buttons:
		var button := Button.new()
		button.text = entry.text
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(110, 36)
		var to_page: String = entry.page
		button.pressed.connect(func() -> void: SeeSawLauncher.open(parent.get_tree(), to_page))
		row.add_child(button)
	return row
