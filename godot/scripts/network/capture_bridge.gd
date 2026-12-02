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


func is_busy() -> bool:
    return client != null and client.state != "idle"


func reset_session() -> void:
    client.reset_session()
    if is_instance_valid(overlay):
        overlay.reset()
    preview.texture = null


func submit_capture(snapshot: CaptureSnapshot) -> void:
    if is_busy():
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
        "aim_hit": snapshot.aim_hit
    }

    var models: Array[String] = [MODEL_A]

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
