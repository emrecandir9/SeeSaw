extends Node3D
## Runnable preview of the whole client loop with the Y1 HUD and the Y2 lens (owner: Yernur). Not the
## release assembly (that is MainXR, Gloria's G3): like Biswarup's DemoWorldViewer it puts DemoWorld in
## MainXR's WorldSlot, but every capture goes through the real ProbeClient to a running sidecar, and the
## response is painted on the room.
##
## Start a sidecar first, from sidecar/: `python server.py --mock` (fixture maps, labeled MOCK on the HUD)
## or `python server.py` (the real model). Then open scenes/UIPreview.tscn and press F6. The endpoint is
## http://127.0.0.1:8765/probe unless SEESAW_ENDPOINT says otherwise. In a headset, run the same scene
## with --xr-mode on (see docs/ui.md).
##
## The room is the one picked in the start menu (SeeSawLauncher.room), the test room by default.
##
## Desktop: WASD move, hold right mouse to look, click or Space capture, L lens, F pin the lens,
## B lens disagreement mode, mouse wheel lens distance, [ ] lens size, R reset, Backspace room picker,
## M start menu; the < Rooms and < Menu buttons at the top right do the same.
## Headset: right trigger captures; the left controller holds the lens (trigger toggles, X pins,
## Y disagreement mode, thumbstick moves and resizes); its menu button returns to the room picker, and
## the < Rooms / < Menu buttons above it (touch them with the right controller) to the picker / start menu.

const ProbeClient = preload("res://scripts/network/probe_client.gd")
const MODEL_A := "dino_vits16"

var main: Node3D
var demo: SeeSawDemoWorld
var client
var hud: SeeSawLatencyHUD
var lens: SeeSawComparisonLens
var backend_models: Array = []
var _health: HTTPRequest


func _ready() -> void:
	main = load("res://scenes/MainXR.tscn").instantiate()
	main.calibration_enabled = false
	add_child(main)
	demo = load("res://scenes/DemoWorld.tscn").instantiate()
	if SeeSawSceneBuilder.NAMES.has(SeeSawLauncher.room):
		demo.scenario = SeeSawLauncher.room
	main.get_node("WorldSlot").add_child(demo)
	_go_to_start()
	demo.attach_capture_rig(main.get_node("CaptureRig"))
	demo.attach_aim_source(main)

	client = ProbeClient.new()
	client.allow_mock = true # the HUD labels every mock result as MOCK
	client.endpoint = SeeSawLauncher.backend_endpoint()
	client.fallback_endpoint = SeeSawLauncher.fallback_endpoint()
	add_child(client)
	client.result_ready.connect(_on_result)
	main.capture_completed.connect(_on_capture)

	var head: Node3D = main.get_node("XROrigin3D/XRCamera3D") if main.xr_active else main.get_node("DesktopHead")
	hud = load("res://scenes/LatencyHUD.tscn").instantiate()
	add_child(hud)
	hud.follow = head
	hud.bind_client(client)
	lens = load("res://scenes/ComparisonLens.tscn").instantiate()
	add_child(lens)
	lens.attach(demo.overlay, MODEL_A, "")
	if main.xr_active:
		var left: XRController3D = main.get_node("XROrigin3D/LeftHand")
		lens.holder = left
		lens.bind_controller(left)
		left.button_pressed.connect(func(action: String) -> void:
			if action == "menu_button":
				SeeSawLauncher.open(get_tree(), "rooms"))
		# Visible ways back: touch < Rooms or < Menu above the left controller with the right one.
		var right: XRController3D = main.get_node("XROrigin3D/RightHand")
		SeeSawMenuButton.attach(left, right, "< Rooms", "rooms", -0.05)
		SeeSawMenuButton.attach(left, right, "< Menu", "home", 0.05)
	else:
		lens.holder = head
		lens.set_distance(1.3)
		lens.set_radius(0.4)
		SeeSawMenuButton.add_desktop_buttons(self, [{"text": "< Rooms", "page": "rooms"}, {"text": "< Menu", "page": "home"}])
	main.get_node("Debug/Instructions").text = "Virtual room: %s | WASD move | hold right mouse to look | click / Space capture\nL lens | F pin lens | B lens disagreement | wheel lens distance | [ ] lens size | R reset | Backspace rooms | M menu | backend %s" % [demo.scenario.capitalize(), client.endpoint]
	_fetch_models()


## Puts the user at the room's start position, facing its start direction.
func _go_to_start() -> void:
	var facing := Basis(Vector3.UP, deg_to_rad(demo.start_yaw_deg))
	if main.xr_active:
		main.get_node("XROrigin3D").global_transform = Transform3D(facing, Vector3(demo.start_position.x, 0.0, demo.start_position.z))
		return
	var head: Camera3D = main.get_node("DesktopHead")
	head.global_transform = Transform3D(facing, demo.start_position)
	main.set("_pitch", 0.0)


## Asks the sidecar which models it serves: model B is the first one that is not model A.
func _fetch_models(base: String = client.endpoint) -> void:
	if is_instance_valid(_health):
		return
	_health = HTTPRequest.new()
	_health.timeout = 3.0
	add_child(_health)
	_health.request_completed.connect(_on_health.bind(base))
	if _health.request(base.trim_suffix("/probe") + "/health") != OK:
		_on_health(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray(), base)


func _on_health(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray, base: String = client.endpoint) -> void:
	_health.queue_free()
	_health = null
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8()) if result == HTTPRequest.RESULT_SUCCESS and code == 200 else null
	if (not parsed is Dictionary or not parsed.get("models") is Array) and base != client.fallback_endpoint and not client.fallback_endpoint.is_empty():
		_fetch_models(client.fallback_endpoint)
		return
	if not parsed is Dictionary or not parsed.get("models") is Array:
		hud.set_status("error", "Error: no sidecar at %s\nStart it in sidecar/, then capture to retry" % client.endpoint)
		return
	backend_models = parsed.models
	var model_b := ""
	for model: Variant in backend_models:
		if model is String and model != MODEL_A:
			model_b = model
			break
	lens.set_model_ids(MODEL_A, model_b)
	hud.set_model_ids(MODEL_A, model_b)
	hud.set_status("ready", "Ready | %s backend, %s | trigger to probe" % [parsed.get("mode", "?"), parsed.get("device", "?")])


func _on_capture(snapshot: CaptureSnapshot) -> void:
	if backend_models.is_empty():
		_fetch_models()
		return
	if client.state != "idle":
		return # the HUD already shows busy
	var context := {
		"capture_id": snapshot.probe_id, "captured_usec": snapshot.captured_usec,
		"camera_transform": snapshot.camera_transform, "view": snapshot.view, "projection": snapshot.projection,
		"depth": snapshot.depth, "depth_available": snapshot.projection_ready(), "aim_hit": snapshot.aim_hit,
	}
	if client.submit(snapshot.rgb_png, context, lens.requested_models()).is_empty():
		hud.set_status("error", "Error: the client refused the probe")


func _on_result(probe_id: String, response: Dictionary, context: Dictionary) -> void:
	var reason: String = demo.overlay.apply_response(response, context)
	if not reason.is_empty():
		push_warning("Overlay refused probe %s: %s" % [probe_id, reason])
	# Acknowledge only what is really on screen, so matching follows it (docs/api.md).
	client.acknowledge(probe_id, reason.is_empty())


func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.keycode == KEY_R:
		demo.overlay.reset()
		client.reset_session()
	elif event.keycode == KEY_M:
		SeeSawLauncher.open(get_tree())
	elif event.keycode == KEY_BACKSPACE:
		SeeSawLauncher.open(get_tree(), "rooms")
