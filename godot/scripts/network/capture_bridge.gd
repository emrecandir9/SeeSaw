extends Node
signal feedback_changed(message: String)
## G2 capture transport and G3 overlay handoff, shared by desktop and native XR.
## Without an overlay target, diagnostic previews never advance matching history.

const ProbeClient = preload(
    "res://scripts/network/probe_client.gd"
)
const MODEL_A := "dinov2_vits14"

var client
var preview: TextureRect
var status: Label
var expected_mode := "real"
var overlay: SeeSawOverlay
var applied_count := 0
var hud: SeeSawLatencyHUD
var lens: SeeSawComparisonLens
var backend_models: Array[String] = []
var backend_ready := false
var _health: HTTPRequest
var _lens_generation := 0

func configure(debug_layer: CanvasLayer, mock_mode: bool, target: SeeSawOverlay = null) -> void:
    overlay = target
    expected_mode = "mock" if mock_mode else "real"

    client = ProbeClient.new()
    client.allow_mock = mock_mode

    var endpoint: String = ProjectSettings.get_setting_with_override("seesaw/endpoint")
    if not OS.get_environment("SEESAW_ENDPOINT").is_empty():
        endpoint = OS.get_environment("SEESAW_ENDPOINT")
    for argument in OS.get_cmdline_user_args():
        if argument.begins_with("--endpoint="):
            endpoint = argument.trim_prefix("--endpoint=")
    if not endpoint.is_empty():
        client.endpoint = endpoint

    add_child(client)

    preview = TextureRect.new()
    preview.position = Vector2(260, 112)
    preview.size = Vector2(224, 224)
    preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
    preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
    debug_layer.add_child(preview)

    status = Label.new()
    status.position = Vector2(16, 350)
    status.text = "G2 %s | Ready" % expected_mode.to_upper()
    debug_layer.add_child(status)

    client.result_ready.connect(_on_result)
    client.state_changed.connect(_on_state)

    print("G2 endpoint: ", client.endpoint)
    print("G2 expected mode: ", expected_mode)


func attach_ui(panel: SeeSawLatencyHUD, comparison: SeeSawComparisonLens) -> void:
    hud = panel
    lens = comparison
    lens.toggled.connect(_on_lens_toggled)
    refresh_backend()


func _on_lens_toggled(_enabled: bool) -> void:
    # A reply for an old lens state must not repopulate B after it was cleared.
    _lens_generation += 1


func refresh_backend() -> void:
    if is_instance_valid(_health) or is_busy():
        return
    _health = HTTPRequest.new()
    _health.use_threads = true
    _health.timeout = 3.0
    _health.body_size_limit = 65536
    _health.max_redirects = 0
    add_child(_health)
    _health.request_completed.connect(_on_health)
    if _health.request(client.endpoint.trim_suffix("/probe") + "/health") != OK:
        _on_health(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray())


func _on_health(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
    _health.queue_free()
    _health = null
    var data: Variant = JSON.parse_string(body.get_string_from_utf8()) if result == HTTPRequest.RESULT_SUCCESS and code == 200 else null
    if not data is Dictionary or data.get("status") != "ok" or data.get("mode") != expected_mode or not data.get("models") is Array or MODEL_A not in data.models:
        backend_ready = false
        hud.set_status("error", "Backend unavailable or wrong mode | capture to retry")
        feedback_changed.emit("Backend unavailable\nCapture to retry")
        return
    var models: Array[String] = []
    for model: Variant in data.models:
        if not model is String or model.is_empty() or model in models:
            backend_ready = false
            hud.set_status("error", "Invalid backend model list")
            return
        models.append(model)
    if not backend_models.is_empty() and models != backend_models:
        reset_session()
    backend_models = models
    var candidates: Array[String] = []
    for model in models:
        if model != MODEL_A:
            candidates.append(model)
    # One advertised alternative is the backend's choice; never choose among candidates silently.
    var model_b := candidates[0] if candidates.size() == 1 else ""
    lens.set_model_ids(MODEL_A, model_b)
    hud.set_model_ids(MODEL_A, model_b)
    backend_ready = true
    hud.set_status("ready", "Ready | %s backend | %s" % [expected_mode, "A only; no selected B" if model_b.is_empty() else "A + " + model_b])
    print("G3 backend models: ", backend_models)


func is_busy() -> bool:
    return client != null and client.state != "idle"


func reset_session() -> void:
    _lens_generation += 1
    client.reset_session()
    if is_instance_valid(overlay):
        overlay.reset()
    preview.texture = null
    if is_instance_valid(lens):
        lens.set_enabled(false)


func submit_capture(snapshot: CaptureSnapshot) -> void:
    if is_busy():
        return
    if is_instance_valid(lens) and not backend_ready:
        refresh_backend()
        return

    # Preserve the G1 identity and exact frozen camera state.
    # The ProbeClient generates a separate transport identity.
    var context := {
        "capture_id": snapshot.probe_id,
        "captured_usec": snapshot.captured_usec,
        "camera_transform": snapshot.camera_transform,
        "view": snapshot.view,
        "projection": snapshot.projection,
        "depth": snapshot.depth,
        "depth_available": snapshot.projection_ready(),
        "aim_hit": snapshot.aim_hit,
        "lens_generation": _lens_generation
    }

    var models: Array[String] = [MODEL_A]
    if is_instance_valid(lens):
        models = lens.requested_models()

    var transport_id: String = client.submit(
        snapshot.rgb_png,
        context,
        models
    )

    if transport_id.is_empty():
        print("G2 submit rejected")
    else:
        print(
            "G2 submit: capture=%s transport=%s"
            % [snapshot.probe_id, transport_id]
        )


func _on_state(state: String, detail: String) -> void:
    status.text = "G2 %s | %s" % [state, detail]
    print("G2 state: ", state, " | ", detail)
    feedback_changed.emit("Processing..." if state != "idle" else detail)


func _on_result(
    probe_id: String,
    response: Dictionary,
    context: Dictionary
) -> void:
    if response.get("mode") != expected_mode:
        client.acknowledge(probe_id, false)
        status.text = "G2 rejected: unexpected backend mode"
        return
    if context.get("lens_generation", _lens_generation) != _lens_generation:
        client.acknowledge(probe_id, false)
        feedback_changed.emit("Lens changed\nCapture again")
        return

    var result: Dictionary = response["results"][0]
    var labels: Image = result["labels"]

    # Display group IDs 0..7 as eight grayscale levels.
    # Only the preview copy is modified.
    var pixels := labels.get_data()

    for i in range(pixels.size()):
        pixels[i] = pixels[i] * 32

    var display_image := Image.create_from_data(
        224, 224, false, Image.FORMAT_L8, pixels
    )

    preview.texture = ImageTexture.create_from_image(
        display_image
    )

    var elapsed_ms: float = (
        Time.get_ticks_usec() - int(context["captured_usec"])
    ) / 1000.0

    var summary := "%s | %s | %s" % [
        response["mode"].to_upper(),
        result["model_id"],
        result["upsampler"]
    ]

    print("G2 validated result: ", summary)
    print("G2 capture ID: ", context["capture_id"])
    print("G2 transport ID: ", probe_id)
    print("G2 frozen view: ", context["view"])
    print("G2 depth available: ", context["depth_available"])
    print("G2 server ms: ", response["server_total_ms"])
    print("G2 client ms: ", response["client_total_ms"])
    print("G2 capture-to-preview-update ms: ", elapsed_ms)
    print("G2 stages ms: ", result["timings_ms"])

    var reason := "Diagnostic preview only; spatial overlay pending"
    if is_instance_valid(overlay):
        reason = overlay.apply_response(response, context)
    var applied := reason.is_empty()
    client.acknowledge(probe_id, applied)
    if applied:
        applied_count += 1
    feedback_changed.emit("Applied #%d\nRight trigger: new capture" % applied_count if applied else "Not applied: " + reason)

    status.text = (
        "G2 %s | Server %.1f ms | Client %.1f ms\n"
        % [
            summary,
            float(response["server_total_ms"]),
            float(response["client_total_ms"])
        ]
        + ("Spatial overlay applied" if applied else reason)
    )

    print("G3 overlay applied=%s | capture=%s | history=%s | reason=%s" % [
        applied, context["capture_id"], client.last_applied, reason])
