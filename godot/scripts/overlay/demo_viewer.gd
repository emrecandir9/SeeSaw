extends Node3D
## Desktop viewer for the B1/B2 work (owner: Biswarup). Runs Gloria's MainXR with DemoWorld in its
## WorldSlot and answers every capture from the contract fixtures, so the overlay, aimed-group
## highlight and comparison lens can be tried without a headset, a GPU sidecar or a network.
##
## The label maps are fixed pictures (a saloon photo's real DINOv2 output, plus a mirrored stand-in for
## model B), NOT an analysis of this room: this shows the rendering, not the model. The real loop
## is MainXR with --g2-real once the assembly (G3) wires DemoWorld in.
##
## In a headset (godot --path godot res://scenes/DemoWorldViewer.tscn --xr-mode on): the right trigger
## captures (Gloria's MainXR), the LEFT controller holds the lens disc, the left trigger toggles it.
## The VR path is NOT yet verified on hardware.
##
## Desktop controls: WASD move, hold right mouse to look, left click or Space = capture (paints the overlay),
## L = lens on/off (a disc held in front of you: model B inside, model A outside), R = reset overlay,
## N = next scene (test room, living room, saloon, street; the props need `python tools/fetch_props.py`).
## Start in a given scene with the environment variable SEESAW_SCENE=saloon.

const FIXTURE := "../sidecar/fixtures/contract/paired_valid.json"
const MODEL_A := "dinov2_vits14"
const MODEL_B := "mock_model_b"

var main: Node3D
var demo: SeeSawDemoWorld
var lens_on := false
var _response: Dictionary
var _help: Label


func _ready() -> void:
	main = load("res://scenes/MainXR.tscn").instantiate()
	main.calibration_enabled = false
	add_child(main)
	demo = load("res://scenes/DemoWorld.tscn").instantiate()
	main.get_node("WorldSlot").add_child(demo)
	demo.attach_capture_rig(main.get_node("CaptureRig"))
	demo.attach_aim_source(main)
	demo.overlay.set_model_ids(MODEL_A, MODEL_B)
	main.capture_completed.connect(_on_capture)
	if main.xr_active:
		main.get_node("XROrigin3D/LeftHand").button_pressed.connect(_on_left_button)
	_response = _load_fixture()
	_go_to_start()
	_help = Label.new()
	_help.position = Vector2(16, 360)
	main.get_node("Debug").add_child(_help)
	_update_help("Click or press Space to capture")


func _load_fixture() -> Dictionary:
	var file := FileAccess.open(ProjectSettings.globalize_path("res://").path_join(FIXTURE), FileAccess.READ)
	if file == null:
		push_error("Fixture not found: " + FIXTURE)
		return {}
	var parsed: Dictionary = JSON.parse_string(file.get_as_text())
	for entry: Dictionary in parsed["results"]:
		var labels := Image.new()
		labels.load_png_from_buffer(Marshalls.base64_to_raw(entry["cluster_map_png_base64"]))
		entry["labels"] = labels
	return parsed


## Public so tests can trigger a capture without input events.
func capture_now() -> bool:
	var head: Camera3D = main.get_node("DesktopHead")
	return main.get_node("CaptureRig").request_capture(head.global_transform, main.aim_hit)


func _on_capture(snapshot: CaptureSnapshot) -> void:
	if _response.is_empty():
		return
	var context := {
		"capture_id": snapshot.probe_id, "view": snapshot.view, "projection": snapshot.projection,
		"depth": snapshot.depth, "depth_available": snapshot.projection_ready(),
	}
	var reason := demo.overlay.apply_response(_response, context)
	_update_help("Overlay applied to capture %s" % snapshot.probe_id if reason.is_empty() else "Overlay refused: " + reason)


func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.keycode == KEY_L:
		lens_on = not lens_on
		_update_help("Lens %s" % ("on: model B inside, model A outside" if lens_on else "off"))
	elif event.keycode == KEY_R:
		demo.overlay.reset()
		_update_help("Overlay reset")
	elif event.keycode == KEY_N:
		var names := SeeSawSceneBuilder.NAMES
		demo.set_scenario(names[(names.find(demo.scenario) + 1) % names.size()])
		_go_to_start()
		_update_help("Scene: %s (overlay cleared)" % demo.scenario)


## Puts the viewer at the scenario's start position, looking along its start direction.
func _go_to_start() -> void:
	if main.xr_active:
		main.get_node("XROrigin3D").global_position = Vector3(demo.start_position.x, 0.0, demo.start_position.z)
		return
	var head: Camera3D = main.get_node("DesktopHead")
	head.position = demo.start_position
	head.rotation = Vector3(0.0, deg_to_rad(demo.start_yaw_deg), 0.0)
	main.set("_pitch", 0.0)


func _on_left_button(action: String) -> void:
	if action == "trigger_click":
		lens_on = not lens_on
		_update_help("Lens %s" % ("on" if lens_on else "off"))


func _process(_delta: float) -> void:
	if main.xr_active:
		# The disc is held out in front of the left controller, facing along its pointing direction.
		var hand: XRController3D = main.get_node("XROrigin3D/LeftHand")
		var forward := -hand.global_basis.z
		demo.overlay.set_lens(hand.global_position + forward * 0.35, forward, 0.18, lens_on and hand.get_has_tracking_data())
		return
	var head: Camera3D = main.get_node("DesktopHead")
	var forward := -head.global_basis.z
	demo.overlay.set_lens(head.global_position + forward * 1.3, forward, 0.4, lens_on)


func _update_help(message: String) -> void:
	_help.text = "B1/B2 viewer | capture: click / Space | L lens | R reset\n" + message
