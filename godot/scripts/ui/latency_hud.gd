class_name SeeSawLatencyHUD
extends Node3D
## Y1 latency HUD (owner: Yernur). A world-space panel, so it shows in both eyes in the headset
## (a CanvasLayer is not drawn into the XR view) as well as on the desktop.
##
## Wiring (whoever assembles the scene):
##   var hud: SeeSawLatencyHUD = preload("res://scenes/LatencyHUD.tscn").instantiate()
##   add_child(hud)
##   hud.follow = camera                 # XRCamera3D or DesktopHead; the panel stays at `offset` from it
##   hud.bind_client(probe_client)       # G2 ProbeClient: result_ready + state_changed
##   hud.set_model_ids(model_a, model_b) # optional: labels results "A" / "B" like the lens
##
## Every completed probe shows each model's stage times, the server total and the client total in ms,
## the model IDs, the upsampler and the backend mode. A mock result is labeled MOCK, never shown as real.
## The status line shows ready, busy (with elapsed time), applied, discarded, error and reset.
## Every visual is on render layer 2, which the capture camera (cull mask 1) does not see, so the panel
## never ends up in the image sent to the model.

const RESET_PREFIX := "Scene/session reset" # ProbeClient.reset_session() detail
const STAGES: Array[String] = ["encode", "cluster", "featup", "assign", "match"]
const COLOR_TEXT := Color(0.92, 0.94, 0.97)
const COLOR_BUSY := Color(1.0, 0.85, 0.35)
const COLOR_OK := Color(0.55, 0.95, 0.6)
const COLOR_ERROR := Color(1.0, 0.45, 0.4)
const COLOR_MOCK := Color(1.0, 0.6, 0.15)

## The panel follows this node (the head camera). Unset: the panel stays where it was placed.
@export var follow: Node3D
## Top-left corner of the panel in the followed node's space (metres; -Z is forward). Lower left keeps
## the centre of view free for the overlay. Scale the node to change the text size.
@export var offset := Vector3(-0.32, -0.14, -0.6)

var status_kind := "ready"
var status_text := ""
var probes_shown := 0
var _state := "idle"
var _busy_since_usec := 0
var _model_a := ""
var _model_b := ""
var _client: Node
var _layout_dirty := true

@onready var _panel: Node3D = $Panel
@onready var _mode: Label3D = $Panel/Mode
@onready var _status: Label3D = $Panel/Status
@onready var _timings: Label3D = $Panel/Timings
@onready var _background: MeshInstance3D = $Panel/Background


func _ready() -> void:
	_mode.text = "Backend: no result yet"
	_mode.modulate = COLOR_TEXT
	_timings.text = "No probe yet"
	set_status("ready", "Ready | trigger to probe")


## Connects to a ProbeClient (or anything with its result_ready and state_changed signals).
func bind_client(client: Node) -> void:
	if is_instance_valid(_client):
		_client.result_ready.disconnect(show_result)
		_client.state_changed.disconnect(show_state)
	_client = client
	if client == null:
		return
	client.result_ready.connect(show_result)
	client.state_changed.connect(show_state)


func set_model_ids(a: String, b: String) -> void:
	_model_a = a
	_model_b = b


## ProbeClient.state_changed: "idle", "requesting" or "awaiting_apply", with a detail message.
func show_state(state: String, detail: String) -> void:
	var previous := _state
	_state = state
	if detail.begins_with(RESET_PREFIX):
		set_status("reset", "Session reset | overlay cleared")
	elif state == "requesting":
		_busy_since_usec = Time.get_ticks_usec()
		set_status("busy", _busy_text())
	elif state == "awaiting_apply":
		set_status("busy", "Result received | applying")
	elif previous == "awaiting_apply":
		if detail == "Applied":
			set_status("applied", "Applied | trigger to probe")
		else:
			set_status("discarded", "Result not applied | " + detail)
	elif previous == "requesting":
		# A request that ends without a result is a failure: timeout, transport, HTTP or validation.
		set_status("error", "Error: %s\nPrevious result kept | trigger to retry" % detail)


## ProbeClient.result_ready: a validated response with client_total_ms added by the client.
func show_result(probe_id: String, response: Dictionary, context: Dictionary) -> void:
	probes_shown += 1
	var mock: bool = response.get("mode") == "mock"
	_mode.text = "MOCK BACKEND | fixture maps, not a model" if mock else "REAL BACKEND"
	_mode.modulate = COLOR_MOCK if mock else COLOR_OK
	var lines := PackedStringArray()
	lines.append("Probe %s | client total %s" % [_short_id(probe_id), _ms(response.get("client_total_ms"))])
	if context.has("captured_usec"):
		var age := (Time.get_ticks_usec() - int(context.captured_usec)) / 1000.0
		lines.append("Capture to result %s" % _ms(age))
	lines.append("Server total %s (no upload or network)" % _ms(response.get("server_total_ms")))
	for item: Dictionary in response.get("results", []):
		lines.append(model_line(item.get("model_id", "?"), item.get("upsampler", "?")))
		lines.append(stage_line(item.get("timings_ms", {})))
	_timings.text = "\n".join(lines)
	_layout_dirty = true


## "A · DINO v1 (dino_vits16) · FeatUp": role and readable name as on the card; an unknown model keeps "id | upsampler".
func model_line(model_id: String, upsampler: String) -> String:
	var role := ""
	if not _model_a.is_empty() and model_id == _model_a:
		role = "A"
	elif not _model_b.is_empty() and model_id == _model_b:
		role = "B"
	var upsampled := "FeatUp" if upsampler == "featup_jbu" else "%s (not FeatUp)" % upsampler
	if role.is_empty():
		return "%s | %s" % [model_id, upsampled]
	return "%s · %s (%s) · %s" % [role, SeeSawInfoCard.MODEL_NAMES.get(model_id, model_id), model_id, upsampled]


## One line of stage times in ms; "-" marks a stage that did not run (null in the response).
static func stage_line(timings: Dictionary) -> String:
	var parts := PackedStringArray()
	for stage in STAGES:
		var value: Variant = timings.get(stage)
		parts.append("%s %s" % [stage, "-" if value == null else _number(value)])
	return "  " + "  ".join(parts) + "  (ms)"


static func _ms(value: Variant) -> String:
	if typeof(value) not in [TYPE_INT, TYPE_FLOAT]:
		return "n/a"
	return _number(value) + " ms"


## Small times keep two decimals so a 0.03 ms stage does not read as zero.
static func _number(value: Variant) -> String:
	var number := float(value)
	return "%.2f" % number if number < 10.0 else "%.1f" % number


## Transport IDs are "<session>-<serial>"; the serial is what a person can follow.
static func _short_id(probe_id: String) -> String:
	var parts := probe_id.rsplit("-", true, 1)
	return parts[parts.size() - 1]


func _busy_text() -> String:
	var seconds := (Time.get_ticks_usec() - _busy_since_usec) / 1000000.0
	return "Busy | inference running %.1f s" % seconds


## Kinds: ready, busy, applied, discarded, error, reset. Public so the assembly can report its own
## problems (for example an unreachable backend) in the same place.
func set_status(kind: String, text: String) -> void:
	status_kind = kind
	status_text = text
	_status.text = text
	match kind:
		"busy":
			_status.modulate = COLOR_BUSY
		"applied":
			_status.modulate = COLOR_OK
		"error", "discarded":
			_status.modulate = COLOR_ERROR
		_:
			_status.modulate = COLOR_TEXT
	_layout_dirty = true


func _process(_delta: float) -> void:
	if _state == "requesting" and status_kind == "busy":
		status_text = _busy_text()
		_status.text = status_text
	if is_instance_valid(follow):
		global_transform = follow.global_transform * Transform3D(Basis.IDENTITY, offset)
	if _layout_dirty:
		_layout_dirty = false
		_fit_background.call_deferred()


## Stacks the three labels and sizes the backing plate to the text, after Label3D has rebuilt its mesh.
func _fit_background() -> void:
	var y := 0.0
	var width := 0.0
	for label: Label3D in [_mode, _status, _timings]:
		var box := label.get_aabb()
		label.position = Vector3(0.0, y, 0.0)
		y -= box.size.y + 0.008
		width = maxf(width, box.size.x)
	var margin := 0.012
	var mesh: QuadMesh = _background.mesh
	mesh.size = Vector2(width + 2.0 * margin, -y + 2.0 * margin - 0.008)
	_background.position = Vector3(width * 0.5, (y + 0.008) * 0.5, -0.001)
