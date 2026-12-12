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
## The info card (SeeSawInfoCard, the same as in the real world) shows the state, the settings, the lens models,
## the attention per group and the backend, below the line of sight.
##
## Desktop: WASD move, hold right mouse to look, click or Space capture, L lens, F pin the lens,
## B lens disagreement mode, mouse wheel lens distance, [ ] lens size, G groups, H help, R reset,
## Backspace room picker, M start menu; the < Rooms and < Menu buttons at the top right do the same.
## Headset, as in the real world: the left controller holds the lens (trigger toggles, X pins, Y disagreement
## mode, thumbstick moves and resizes, thumbstick click help), the right one probes (trigger) and sets the
## number of groups (grip); the right thumbstick walks. The left menu button returns to the room picker, and
## the < Rooms / < Menu buttons above it (touch them with the right controller) to the picker / start menu.

const ProbeClient = preload("res://scripts/network/probe_client.gd")
const MODEL_A := "dino_vits16"

var main: Node3D
var demo: SeeSawDemoWorld
var client
var hud: SeeSawLatencyHUD
var card: SeeSawInfoCard
var lens: SeeSawComparisonLens
var groups: Variant = "auto" # sent with each probe, as in the real world: "auto" or a fixed count 2..8
var probing := false
var last_group_count := 0
var _used := PackedInt32Array()
var _attention: Array = []
var _problem := ""
var _probe_started_usec := 0
var backend_models: Array = []
## False after a failed backend check: the next successful result checks again, so the card's error clears.
var backend_ok := false
## Card tabs: the right trigger on a pointed tab opens that page; false keeps the scene (tests).
var navigate := true
var last_tab := ""
var help: SeeSawHelpPanel
var _right_hand: XRController3D
var _suppress_next_capture := false # the trigger pressed a card tab: MainXR's capture for it is not sent
var entry_hint: SeeSawEntryHint
var _head: Node3D
var _backend_check: SeeSawBackendCheck
var _queued_snapshot: CaptureSnapshot # one trigger press kept while the backend is being checked
var _sent_capture := {}    # the capture of the probe in flight: {rgb, context, groups}
var _last_capture := {}    # the capture model A shows now: the lens fills B for it
var _filling := false      # a B-only request for the lens is in flight
var _fill_after_flight := false
var _reset_usec := -1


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
	client.upload_format = SeeSawLauncher.upload_format()
	groups = SeeSawSession.groups
	client.groups = groups
	client.log_label = demo.scenario # lab log: the room on every probe line
	add_child(client)
	client.result_ready.connect(_on_result)
	client.state_changed.connect(_on_state)
	main.capture_completed.connect(_on_capture)

	var head: Node3D = main.get_node("XROrigin3D/XRCamera3D") if main.xr_active else main.get_node("DesktopHead")
	_head = head
	help = SeeSawHelpPanel.new("virtual")
	add_child(help)
	entry_hint = SeeSawEntryHint.new()
	add_child(entry_hint)
	card = SeeSawInfoCard.new()
	add_child(card)
	card.head = head
	card.bind_client(client)
	hud = card.hud
	lens = load("res://scenes/ComparisonLens.tscn").instantiate()
	add_child(lens)
	lens.attach(demo.overlay, MODEL_A, "")
	lens.toggled.connect(func(on: bool) -> void:
		if on:
			fill_lens()
		_refresh_card())
	lens.disagreement_toggled.connect(func(_on: bool) -> void: _refresh_card())
	if main.xr_active:
		var left: XRController3D = main.get_node("XROrigin3D/LeftHand")
		lens.holder = left
		lens.bind_controller(left)
		var right: XRController3D = main.get_node("XROrigin3D/RightHand")
		left.button_pressed.connect(_on_left_button)
		_right_hand = right
		card.hand = right
		right.button_pressed.connect(_on_right_button)
		# Ways back: tabs on the card, picked by pointing with the right controller.
		card.set_tabs(["Rooms", "Menu"])
	else:
		lens.holder = head
		lens.set_distance(1.3)
		lens.set_radius(0.4)
		SeeSawMenuButton.add_desktop_buttons(self, [{"text": "< Rooms", "page": "rooms"}, {"text": "< Menu", "page": "home"}])
	# Settings from the last room (the lens itself always starts off).
	if SeeSawSession.lens_radius >= 0.0:
		lens.set_radius(SeeSawSession.lens_radius)
	if SeeSawSession.lens_distance >= 0.0:
		lens.set_distance(SeeSawSession.lens_distance)
	lens.set_disagreement(SeeSawSession.disagreement)
	main.get_node("Debug/Instructions").text = "Virtual room: %s | WASD move | hold right mouse to look | click / Space capture\nL lens | F pin lens | B lens disagreement | wheel lens distance | [ ] lens size | G groups | H help | R reset | Backspace rooms | M menu" % demo.scenario.capitalize()
	card.tab_pressed.connect(_on_tab_pressed)
	card.follow(0.0, true)
	_refresh_card()
	# The start menu's /health answer, if recent, so the room knows its backend at once; a quiet re-check
	# starts once the room is up (not during scene load, where a short timeout gave false errors).
	var cached := SeeSawSession.fresh_health()
	if not cached.is_empty():
		_on_backend_checked(true, cached.parsed, cached.endpoint)
	get_tree().create_timer(1.0).timeout.connect(_fetch_models)
	if SeeSawSession.hint_due("virtual"):
		entry_hint.show_for(head, 5.0, main.xr_active)
	SeeSawLabLog.event("room_ready", {"room": demo.scenario})


## Left controller: ☰ help, stick click timings (the lens handles its own buttons).
func _on_left_button(action: String) -> void:
	if action == "menu_button":
		toggle_help()
	elif action == "primary_click":
		card.set_details(not card.details_on)


## Right controller (MainXR captures on the trigger itself): a pointed card tab takes the trigger.
func _on_right_button(action: String) -> void:
	if action == "trigger_click" and card.press_hovered():
		_suppress_next_capture = true
	elif action == "grip_click":
		cycle_groups(1)


func _on_tab_pressed(tab_name: String) -> void:
	last_tab = tab_name
	if is_instance_valid(_right_hand):
		_right_hand.trigger_haptic_pulse("haptic", 0.0, 0.6, 0.08, 0.0)
	if navigate:
		SeeSawLauncher.open(get_tree(), "rooms" if tab_name == "Rooms" else "home")


## Opens or closes the help panel in front of the user; the first-entry hint goes away.
func toggle_help() -> void:
	entry_hint.dismiss()
	help.toggle(_head)


## Puts the user at the room's start position, facing its start direction.
func _go_to_start() -> void:
	var facing := Basis(Vector3.UP, deg_to_rad(demo.start_yaw_deg))
	if main.xr_active:
		main.get_node("XROrigin3D").global_transform = Transform3D(facing, Vector3(demo.start_position.x, 0.0, demo.start_position.z))
		return
	var head: Camera3D = main.get_node("DesktopHead")
	head.global_transform = Transform3D(facing, demo.start_position)
	main.set("_pitch", 0.0)


## Asks the sidecar which models it serves (primary address, then the fallback): model B is the first one
## that is not model A.
func _fetch_models() -> void:
	if not is_instance_valid(_backend_check):
		_backend_check = SeeSawBackendCheck.new()
		add_child(_backend_check)
		_backend_check.finished.connect(_on_backend_checked)
	_backend_check.start(client.endpoint, client.fallback_endpoint, 5.0)


func _on_backend_checked(ok: bool, parsed: Dictionary, endpoint: String) -> void:
	backend_ok = ok
	if not ok:
		_queued_snapshot = null
		card.set_health_failed(SeeSawBackendCheck.failure_message(client.endpoint, client.fallback_endpoint))
		hud.set_status("error", "Error: %s\nStart the sidecar on the PC, then probe to retry" % SeeSawBackendCheck.failure_message(client.endpoint, client.fallback_endpoint))
		_problem = "The backend did not answer. Start server.py on the PC, then probe again."
		_refresh_card()
		return
	SeeSawSession.remember_health(parsed, endpoint)
	card.set_health(parsed, endpoint)
	_problem = ""
	backend_models = parsed.models
	var model_b := ""
	for model: Variant in backend_models:
		if model is String and model != MODEL_A:
			model_b = model
			break
	lens.set_model_ids(MODEL_A, model_b)
	hud.set_model_ids(MODEL_A, model_b)
	hud.set_status("ready", "Ready | %s backend, %s | trigger to probe" % [parsed.get("mode", "?"), parsed.get("device", "?")])
	_refresh_card()
	if _queued_snapshot != null:
		var snapshot := _queued_snapshot
		_queued_snapshot = null
		_on_capture(snapshot)


func _on_capture(snapshot: CaptureSnapshot) -> void:
	if snapshot.captured_usec <= _reset_usec:
		return # Readback began before reset.
	if _suppress_next_capture:
		_suppress_next_capture = false
		return
	if help.is_open:
		return # reading help: the trigger does not probe
	entry_hint.dismiss()
	if backend_models.is_empty():
		# Not lost: kept and sent as soon as the backend answers.
		_queued_snapshot = snapshot
		_problem = ""
		card.set_state("Checking the backend…", SeeSawInfoCard.COLOR_BUSY, "The probe is sent as soon as the backend answers.")
		_fetch_models()
		return
	if client.state != "idle":
		client.note_ignored("busy")
		return # the HUD already shows busy
	var context := {
		"capture_id": snapshot.probe_id, "captured_usec": snapshot.captured_usec,
		"camera_transform": snapshot.camera_transform, "view": snapshot.view, "projection": snapshot.projection,
		"depth": snapshot.depth, "depth_available": snapshot.projection_ready(), "aim_hit": snapshot.aim_hit,
	}
	if client.submit_image(snapshot.rgb, context, lens.requested_models()).is_empty():
		hud.set_status("error", "Error: the client refused the probe")
		return
	_sent_capture = {"rgb": snapshot.rgb, "context": context, "groups": groups}


## Lens switched on: asks model B alone for the capture model A shows, so A and B come from one picture
## (disagreement works at once). Nothing to do if B already matches it; waits for a probe in flight.
func fill_lens() -> bool:
	if not lens.enabled or lens.model_b.is_empty():
		return false
	if client.state != "idle":
		_fill_after_flight = true # the probe in flight brings a new A: fill for that one
		return false
	if _last_capture.is_empty():
		return false
	var shown_b := demo.overlay.layer_info(SeeSawOverlay.SLOT_B)
	if not shown_b.is_empty() and shown_b.capture_id == str(_last_capture.context.capture_id):
		return false
	var chosen: Variant = client.groups
	client.groups = _last_capture.groups # the same grouping as the A result on screen
	_filling = true
	var models: Array[String] = [lens.model_b]
	var id: String = client.submit_image(_last_capture.rgb, _last_capture.context, models)
	client.groups = chosen
	if id.is_empty():
		_filling = false
		return false
	_refresh_card()
	return true


func _on_result(probe_id: String, response: Dictionary, context: Dictionary) -> void:
	var reason: String = demo.overlay.apply_response(response, context)
	if not backend_ok:
		_fetch_models() # the backend answered after a failed check: refresh the card's backend line
	if not reason.is_empty():
		push_warning("Overlay refused probe %s: %s" % [probe_id, reason])
	var models: Array = response.get("results", []).map(func(item: Dictionary) -> String: return item.get("model_id", ""))
	if reason.is_empty() and MODEL_A in models:
		_last_capture = _sent_capture
		if not lens.model_b in models:
			demo.overlay.clear(SeeSawOverlay.SLOT_B) # B belonged to an older capture
	_filling = false
	probing = false
	for item: Dictionary in response.get("results", []):
		if item.get("model_id") == MODEL_A and item.get("labels") is Image:
			_used = SeeSawCameraProbe.used_groups(item.labels)
			_attention = item.get("attention_norm", [])
			last_group_count = _used.size()
	_problem = "" if reason.is_empty() else "The result could not be painted: %s" % reason
	_refresh_card()
	# Acknowledge only what is really on screen, so matching follows it (docs/api.md).
	client.acknowledge(probe_id, reason.is_empty())
	if _fill_after_flight:
		_fill_after_flight = false
		fill_lens()


## ProbeClient.state_changed: busy while a probe runs; a probe that ends without a result says why.
func _on_state(state: String, detail: String) -> void:
	if state == "requesting" and _filling:
		_problem = ""
	elif state == "requesting":
		probing = true
		_problem = ""
		_probe_started_usec = Time.get_ticks_usec()
	elif state == "idle" and _filling and not detail.begins_with("Applied"):
		_filling = false
		_problem = "The lens could not be filled: %s" % detail
	elif state == "idle" and probing and not detail.begins_with("Applied"):
		probing = false
		var lower := detail.to_lower()
		_problem = "The backend did not answer. Is server.py running on the PC?" if ("transport" in lower or "connect" in lower or "time" in lower) else "The probe failed: %s" % detail
	elif state == "idle":
		probing = false
	_refresh_card()


## Steps through auto, 2, 3, ... 8 (direction +1) or back (-1); applies to the next probe.
func cycle_groups(direction: int) -> void:
	var choices := SeeSawCameraProbe.GROUP_CHOICES
	groups = choices[posmod(choices.find(groups) + direction, choices.size())]
	client.groups = groups
	SeeSawSession.groups = groups
	_refresh_card()


## Keeps the lens settings for the next room (SeeSawSession).
func _exit_tree() -> void:
	if lens != null:
		SeeSawSession.lens_radius = lens.radius
		SeeSawSession.lens_distance = lens.distance
		SeeSawSession.disagreement = lens.disagreement


## The info card, worded as in the real world.
func _refresh_card() -> void:
	var probe_key := "Pull the right trigger" if main.xr_active else "Click or press Space"
	var has_result := last_group_count > 0 and demo.overlay.has_layer(SeeSawOverlay.SLOT_A)
	if _filling:
		card.set_state(card.title.text, card.title.modulate, "Filling the lens with %s…" % SeeSawInfoCard.MODEL_NAMES.get(lens.model_b, lens.model_b))
	elif probing:
		card.set_state("Looking  %.1f s" % ((Time.get_ticks_usec() - _probe_started_usec) / 1000000.0), SeeSawInfoCard.COLOR_BUSY,
			"The transformers are grouping this view.")
	elif has_result:
		var hint := "Each color is one group, brighter = more attention."
		if lens.enabled:
			hint += " Move the lens with your %s." % ("left hand" if main.xr_active else "mouse wheel")
		else:
			hint += " %s turns the lens on." % ("Left trigger" if main.xr_active else "L")
		card.set_state("%d groups found" % last_group_count, SeeSawInfoCard.COLOR_OK, hint)
	else:
		card.set_state("Ready", SeeSawInfoCard.COLOR_TEXT, "%s to see how the transformer groups what you look at." % probe_key)
	if not _problem.is_empty():
		card.help.text = _problem
		card.help.modulate = SeeSawInfoCard.COLOR_ERROR
	var used: Variant = _last_capture.groups if has_result and not _last_capture.is_empty() else groups
	var chips: Array[String] = [SeeSawInfoCard.groups_chip(groups, used), "lens %s%s" % ["on" if lens.enabled else "off", ", pinned" if lens.enabled and lens.pinned else ""]]
	if lens.disagreement:
		chips.append("only differences")
	chips.append(SeeSawInfoCard.help_chip(main.xr_active))
	card.set_chips(chips)
	if has_result:
		card.show_bars(_attention, _used)
	else:
		card.hide_bars()
	var names := SeeSawInfoCard.MODEL_NAMES
	if lens.enabled and not lens.model_b.is_empty():
		card.set_lens_text("Inside the lens: %s\nOutside: %s\n%s" % [names.get(lens.model_b, lens.model_b), names.get(MODEL_A, MODEL_A),
			"Only where they differ" if lens.disagreement else ("Y" if main.xr_active else "B key") + ": only where they differ"])
	else:
		card.set_lens_text("")


func _process(delta: float) -> void:
	if is_instance_valid(_right_hand) and _right_hand.get_has_tracking_data():
		point_with(_right_hand.global_position, -_right_hand.global_basis.z, delta)
	if probing:
		card.title.text = "Looking  %.1f s" % ((Time.get_ticks_usec() - _probe_started_usec) / 1000000.0)


## The right controller ray over the card: highlights the tab it points at and shows the pointer where the ray
## meets the card. The room's own aiming beam (to the surface behind) hides meanwhile, so one line shows.
func point_with(origin: Vector3, direction: Vector3, delta := 0.0) -> void:
	card.point_at(origin, direction, delta)
	main.aim_beam_hidden = card.pointer_visible()


func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.keycode == KEY_G:
		cycle_groups(-1 if event.shift_pressed else 1)
	elif event.keycode == KEY_T:
		card.set_details(not card.details_on)
	elif event.keycode == KEY_H:
		toggle_help()
	elif event.keycode == KEY_R:
		reset_probe()
	elif event.keycode == KEY_M:
		SeeSawLauncher.open(get_tree())
	elif event.keycode == KEY_BACKSPACE:
		SeeSawLauncher.open(get_tree(), "rooms")


func reset_probe() -> void:
	_reset_usec = Time.get_ticks_usec()
	_queued_snapshot = null
	_sent_capture = {}
	_last_capture = {}
	_filling = false
	_fill_after_flight = false
	probing = false
	_problem = ""
	_used = PackedInt32Array()
	_attention = []
	last_group_count = 0
	demo.overlay.reset()
	client.reset_session()
	_refresh_card()
