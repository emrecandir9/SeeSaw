class_name SeeSawComparisonLens
extends Node3D
## Y2 comparison lens controls (owner: Yernur). A disc held in front of a holder (the left controller in
## the headset, the camera on the desktop): model B is shown inside it, model A outside. Biswarup's overlay
## does the drawing; this scene owns the controls, the rim, the A/B labels and the interface values
## (plan p.4): lens centre (world), plane normal, radius, enabled flag, model A/B IDs.
##
## Wiring (whoever assembles the scene):
##   var lens: SeeSawComparisonLens = preload("res://scenes/ComparisonLens.tscn").instantiate()
##   add_child(lens)
##   lens.attach(overlay, model_a, model_b) # SeeSawOverlay; sets its model IDs, then set_lens every frame
##   lens.holder = left_controller          # or the desktop camera
##   lens.bind_controller(left_controller)  # headset buttons (desktop keys work without this)
##   client.submit(png, context, lens.requested_models())  # [A] while off, [A, B] while on
##
## Headset (left controller): trigger toggles, X pins the lens in the world or picks it back up,
## Y switches the optional disagreement mode, thumbstick up/down moves it further/nearer, left/right
## shrinks/grows it.
## Desktop: L toggles, F pins, B switches disagreement mode, mouse wheel moves it further/nearer,
## [ and ] shrink/grow it.
##
## Disagreement mode (optional, off by default): inside the lens B is painted only where its grouping
## differs from A's, in the color of the A group it was matched to, and the label shows how much of the
## capture the two models agree on. It needs A and B from the same capture, which every probe taken
## while the lens is on gives.
## The rim and labels are on render layer 2, which the capture camera (cull mask 1) does not see.

signal toggled(enabled: bool)
signal disagreement_toggled(enabled: bool)

const MIN_RADIUS := 0.05
const MAX_RADIUS := 0.8
const MIN_DISTANCE := 0.15
const MAX_DISTANCE := 3.0
const RIM_WIDTH := 0.006
const DEADZONE := 0.2
const COLOR_HELD := Color(0.95, 0.97, 1.0)
const COLOR_PINNED := Color(0.4, 0.85, 1.0)
## Names shown on the label instead of the backend's model IDs; any other ID is shown as it is.
const MODEL_NAMES := {"dino_vits16": "DINO v1", "dinov2_vits14": "DINOv2"}

## The lens hangs `distance` metres in front of this node (along its -Z) unless pinned.
@export var holder: Node3D
@export_range(MIN_DISTANCE, MAX_DISTANCE) var distance := 0.35
@export_range(MIN_RADIUS, MAX_RADIUS) var radius := 0.15
## L, F, mouse wheel, [ and ] on the desktop. Turn off if another script owns those keys.
@export var desktop_controls := true

var enabled := false
var pinned := false
var disagreement := false
var model_a := ""
var model_b := ""
var overlay: SeeSawOverlay
var _controller: XRController3D

@onready var _rim: MeshInstance3D = $Rim
@onready var _label: Label3D = $Label
var _pill: MeshInstance3D


func _ready() -> void:
	# A dark pill behind the label, so it reads over any painted surface.
	_pill = SeeSawInfoCard.rounded_panel(Vector2(0.1, 0.05), Color(0.05, 0.06, 0.09, 0.8), 0.012, 9)
	_pill.name = "Pill"
	_label.add_child(_pill)
	_refresh()


## Connects the lens to the overlay and sets which model is drawn outside (A) and inside (B).
func attach(target: SeeSawOverlay, a: String, b: String) -> void:
	overlay = target
	overlay.set_disagreement(disagreement)
	set_model_ids(a, b)


func set_model_ids(a: String, b: String) -> void:
	model_a = a
	model_b = b
	if overlay != null:
		overlay.set_model_ids(a, b)
	_refresh()


## Models to request for the next probe: model B only while the lens is on (docs/api.md).
func requested_models() -> Array[String]:
	var models: Array[String] = [model_a]
	if enabled and not model_b.is_empty() and model_b != model_a:
		models.append(model_b)
	return models


func set_enabled(value: bool) -> void:
	if value == enabled:
		return
	enabled = value
	# Off hides B but keeps it: it belongs to the capture on screen, so switching back on shows it at once.
	# The caller discards it when a newer A-only result arrives, so a stale B never reappears.
	_push()
	_refresh()
	toggled.emit(enabled)


func toggle() -> void:
	set_enabled(not enabled)


## Optional mode: show B only where it disagrees with A. Kept while the lens is switched off and on.
func set_disagreement(value: bool) -> void:
	if value == disagreement:
		return
	disagreement = value
	if overlay != null:
		overlay.set_disagreement(value)
	_refresh()
	disagreement_toggled.emit(disagreement)


func toggle_disagreement() -> void:
	set_disagreement(not disagreement)


## Pinned: the lens stays where it is in the world, so the user can walk around it. Unpinned: it follows
## the holder again.
func set_pinned(value: bool) -> void:
	pinned = value
	_refresh()


func set_radius(value: float) -> void:
	radius = clampf(value, MIN_RADIUS, MAX_RADIUS)
	_refresh()


func set_distance(value: float) -> void:
	distance = clampf(value, MIN_DISTANCE, MAX_DISTANCE)
	_refresh()


func bind_controller(controller: XRController3D) -> void:
	if is_instance_valid(_controller):
		_controller.button_pressed.disconnect(_on_button)
	_controller = controller
	if controller != null:
		controller.button_pressed.connect(_on_button)
	_refresh() # the disagreement hint names the button


## The value set handed to the overlay; also what the tests compare against.
func lens_values() -> Dictionary:
	return {"center": global_position, "normal": global_basis.z, "radius": radius, "enabled": _active()}


func _on_button(action: String) -> void:
	match action:
		"trigger_click":
			toggle()
		"ax_button":
			set_pinned(not pinned)
		"by_button":
			toggle_disagreement()


func _unhandled_input(event: InputEvent) -> void:
	if not desktop_controls:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_L:
				toggle()
			KEY_F:
				set_pinned(not pinned)
			KEY_B:
				toggle_disagreement()
			KEY_BRACKETLEFT:
				set_radius(radius / 1.15)
			KEY_BRACKETRIGHT:
				set_radius(radius * 1.15)
	elif event is InputEventMouseButton and event.pressed and not pinned:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			set_distance(distance * 1.1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			set_distance(distance / 1.1)


func _process(delta: float) -> void:
	if is_instance_valid(_controller) and _controller.get_has_tracking_data():
		var stick := _controller.get_vector2("primary")
		if absf(stick.y) > DEADZONE and not pinned:
			set_distance(distance * exp(stick.y * delta))
		if absf(stick.x) > DEADZONE:
			set_radius(radius * exp(stick.x * delta))
	if not pinned and is_instance_valid(holder):
		global_transform = holder.global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -distance))
	_keep_label_upright()
	_push()
	var b_ready := overlay == null or overlay.has_layer(SeeSawOverlay.SLOT_A) or overlay.has_layer(SeeSawOverlay.SLOT_B)
	var agreement := _agreement_text()
	if b_ready != _label.get_meta("b_ready", true) or agreement != _label.get_meta("agreement", ""):
		_label.set_meta("b_ready", b_ready)
		_label.set_meta("agreement", agreement)
		_refresh()


## The label (and its pill) stays upright and turns to face the viewer, instead of rolling with the wrist.
func _keep_label_upright() -> void:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	var toward := (camera.global_position - _label.global_position) if camera != null else global_basis.z
	toward.y = 0.0
	if toward.length() < 0.001:
		toward = Vector3.BACK
	_label.global_basis = Basis.looking_at(-toward.normalized(), Vector3.UP)


## Sizes the pill to the label text (the text grows with distance, see _refresh).
func _fit_pill() -> void:
	var box := _label.get_aabb()
	var size := Vector2(box.size.x + 0.03 * distance, box.size.y + 0.02 * distance)
	(_pill.mesh as QuadMesh).size = size
	_pill.material_override.set_shader_parameter("size", size)
	_pill.material_override.set_shader_parameter("radius", 0.012 * distance / 0.35)
	_pill.position = box.get_center() + Vector3(0, 0, -0.001)


## The disagreement line of the label: a hint naming the button while the mode is off.
func _agreement_text() -> String:
	if not disagreement:
		return "%s: show only where the models disagree" % ("Y" if is_instance_valid(_controller) else "B key")
	if overlay == null or not overlay.alignment().ready:
		return "Disagreement: probe to compare the models"
	return "Disagreement: shown where the models differ (%d%% agree)" % roundi(overlay.alignment().agreement * 100.0)


## An XR holder that lost tracking hides the lens, so B is never shown at a stale position.
func _active() -> bool:
	if not enabled:
		return false
	if not pinned and holder is XRController3D:
		return (holder as XRController3D).get_has_tracking_data()
	return true


func _push() -> void:
	if overlay != null:
		var values := lens_values()
		overlay.set_lens(values.center, values.normal, values.radius, values.enabled)
	if is_node_ready():
		_rim.visible = _active()
		_label.visible = _active()


func _refresh() -> void:
	if not is_node_ready():
		return
	var torus: TorusMesh = _rim.mesh
	torus.inner_radius = radius - RIM_WIDTH * 0.5
	torus.outer_radius = radius + RIM_WIDTH * 0.5
	(_rim.material_override as StandardMaterial3D).albedo_color = COLOR_PINNED if pinned else COLOR_HELD
	# Same angular text size at any distance: the label grows with the distance it is held at.
	_label.pixel_size = 0.0012 * distance
	_label.position = Vector3(0.0, radius + 0.03 * distance, 0.0)
	var lines := PackedStringArray()
	if model_b.is_empty():
		lines.append("Inside: no model B on this backend")
	else:
		lines.append("Inside: " + MODEL_NAMES.get(model_b, model_b))
		if overlay != null and not overlay.has_layer(SeeSawOverlay.SLOT_A) and not overlay.has_layer(SeeSawOverlay.SLOT_B):
			lines.append("Probe first, then the lens shows " + MODEL_NAMES.get(model_b, model_b))
	lines.append("Outside: " + MODEL_NAMES.get(model_a, model_a))
	if not model_b.is_empty():
		lines.append(_agreement_text())
	if pinned:
		lines.append("pinned")
	_label.text = "\n".join(lines)
	_label.modulate = COLOR_PINNED if pinned else COLOR_HELD
	_fit_pill.call_deferred() # after Label3D rebuilt its mesh
	_push()
