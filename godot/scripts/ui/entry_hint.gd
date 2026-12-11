class_name SeeSawEntryHint
extends Node3D
## A small plate shown the first time a mode opens in an app session (SeeSawSession.hint_due): where to find
## help. It sits at eye level about 1 m ahead and fades out after a few seconds, on the first probe or when ☰
## is pressed (dismiss). Render layer 2 only.

const TEXT := "Press ☰ on the left controller for help"
const DESKTOP_TEXT := "Press H for help"
const DISTANCE := 1.0
const FADE := 0.4

var _label: Label3D
var _plate: MeshInstance3D
var _timer: SceneTreeTimer
var _tween: Tween


func _init() -> void:
	name = "EntryHint"
	visible = false
	_plate = SeeSawInfoCard.rounded_panel(Vector2(0.46, 0.075), Color(0.05, 0.06, 0.09, 0.9), 0.025, 6)
	add_child(_plate)
	_label = Label3D.new()
	_label.text = TEXT
	_label.font_size = 28
	_label.pixel_size = 0.0008
	_label.outline_size = 0
	_label.position = Vector3(0, 0, 0.002)
	_label.no_depth_test = true
	_label.render_priority = 8
	_label.layers = SeeSawInfoCard.LAYER
	add_child(_label)


func text() -> String:
	return _label.text


## Shows the hint in front of `head` for `seconds`, then fades it out. `xr` false names the desktop's H key.
func show_for(head: Node3D, seconds := 5.0, xr := true) -> void:
	_label.text = TEXT if xr else DESKTOP_TEXT
	var forward := -head.global_basis.z
	forward.y = 0.0
	forward = forward.normalized() if forward.length() > 0.01 else Vector3.FORWARD
	global_transform = Transform3D(Basis.looking_at(forward, Vector3.UP), head.global_position + forward * DISTANCE)
	_set_alpha(1.0)
	visible = true
	_timer = get_tree().create_timer(seconds)
	var shown := _timer
	_timer.timeout.connect(func() -> void:
		if shown == _timer:
			dismiss())


## Fades the hint out (no-op when hidden).
func dismiss() -> void:
	_timer = null
	if not visible:
		return
	if _tween != null:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_method(_set_alpha, 1.0, 0.0, FADE)
	_tween.tween_callback(func() -> void: visible = false)


func _set_alpha(alpha: float) -> void:
	_label.modulate.a = alpha
	_plate.material_override.set_shader_parameter("color", Color(0.05, 0.06, 0.09, 0.9 * alpha))
