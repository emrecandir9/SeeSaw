class_name SeeSawMenuButton
extends Node3D
## A "Menu" button floating above the left controller (owner: Yernur). Touch it with the right controller to go
## back to the start menu (Launcher: Virtual room / Real world). Touching instead of pointing + trigger, because the
## right trigger already probes / captures in both modes. The left menu button and M (desktop) still work too.

const TOUCH := 0.04 # metres between the right controller and the button that count as a press
const HOVER := 0.12
const IDLE := Color(0.12, 0.14, 0.2, 0.85)
const NEAR := Color(0.25, 0.45, 0.85, 0.95)

var _right: XRController3D
var _background: MeshInstance3D
var _material: StandardMaterial3D
var _label: Label3D
var _armed := true


## Adds the button to `left` and watches `right`. Returns null without controllers (desktop).
static func attach(left: XRController3D, right: XRController3D) -> SeeSawMenuButton:
	if left == null or right == null:
		return null
	var button := SeeSawMenuButton.new()
	button.name = "MenuButton"
	button._right = right
	left.add_child(button)
	button.position = Vector3(0, 0.06, 0.05) # above the controller, towards the wrist
	return button


func _ready() -> void:
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_material.no_depth_test = true
	_material.render_priority = 5
	_material.albedo_color = IDLE
	var quad := QuadMesh.new()
	quad.size = Vector2(0.075, 0.032)
	_background = MeshInstance3D.new()
	_background.mesh = quad
	_background.material_override = _material
	add_child(_background)
	_label = Label3D.new()
	_label.text = "< Menu"
	_label.font_size = 40
	_label.pixel_size = 0.0005
	_label.outline_size = 0
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.render_priority = 6
	_label.position = Vector3(0, 0, 0.001)
	add_child(_label)


func _process(_delta: float) -> void:
	if not is_instance_valid(_right) or not _right.get_has_tracking_data() or not is_visible_in_tree():
		return
	var distance := _right.global_position.distance_to(global_position)
	_material.albedo_color = IDLE.lerp(NEAR, clampf((HOVER - distance) / (HOVER - TOUCH), 0.0, 1.0))
	if distance > TOUCH * 2.0:
		_armed = true # pressed again only after moving away
	elif _armed and distance < TOUCH:
		_armed = false
		_right.trigger_haptic_pulse("haptic", 0.0, 0.6, 0.08, 0.0)
		SeeSawLauncher.open(get_tree())
