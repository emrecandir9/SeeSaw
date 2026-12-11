class_name SeeSawInfoCard
extends Node3D
## The info card of both modes (owner: Yernur): what is happening, the current settings, one hint, the lens
## models, the attention per group, and the backend, on a dark rounded card below the line of sight. It drifts
## after the head (lazy follow) instead of being fixed to it, which is easier on the eyes. With help on, the
## latency HUD (stage times) hangs to its right and the controllers carry labels.
##
##   var card := SeeSawInfoCard.new()
##   add_child(card)
##   card.head = camera                   # XRCamera3D or the desktop camera
##   card.bind_client(client)             # backend rows and the HUD follow every probe
##   card.set_state("Ready", SeeSawInfoCard.COLOR_TEXT, "Pull the trigger to probe")
##
## Every visual is on render layer 2, which the virtual room's capture camera (cull mask 1) does not see.

const SIZE := Vector2(0.74, 0.335)
const PAD := 0.03
const DISTANCE := 0.85
const DROP := -0.27
const TILT_DEGREES := 18.0
const COLUMN := 0.47 # x of the right column (lens models, attention bars)
const BAR_WIDTH := 0.017
const BAR_HEIGHT := 0.08
const BAR_BASELINE := -0.15
const LAYER := 2
const COLOR_TEXT := Color(0.92, 0.95, 1.0)
const COLOR_DIM := Color(0.72, 0.76, 0.84)
const COLOR_BUSY := Color(1.0, 0.85, 0.35)
const COLOR_OK := Color(0.55, 0.95, 0.6)
const COLOR_ERROR := Color(1.0, 0.55, 0.5)
const COLOR_MOCK := Color(1.0, 0.65, 0.25)
const MODEL_NAMES := {"dino_vits16": "DINO v1", "dinov2_vits14": "DINOv2"}
const SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;
uniform vec2 size = vec2(0.74, 0.32);
uniform float radius = 0.025;
uniform vec4 color : source_color = vec4(0.05, 0.06, 0.09, 0.82);

void fragment() {
	vec2 q = abs((UV - 0.5) * size) - size * 0.5 + radius;
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
	ALBEDO = color.rgb;
	ALPHA = color.a * (1.0 - smoothstep(-0.002, 0.0, d));
}
"""

## A dark rounded panel (the card's look) of `size` metres, centred on its node, on layer 2.
static func rounded_panel(size: Vector2, color := Color(0.05, 0.06, 0.09, 0.82), corner := 0.025, priority := 3) -> MeshInstance3D:
	var panel := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = size
	panel.mesh = quad
	var shader := Shader.new()
	shader.code = SHADER
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("size", size)
	material.set_shader_parameter("radius", corner)
	material.set_shader_parameter("color", color)
	material.render_priority = priority
	panel.material_override = material
	panel.layers = LAYER
	return panel


## The card follows this node (the head camera).
var head: Node3D
var title: Label3D
var chips: Label3D
var help: Label3D
var lens_label: Label3D
var bars_caption: Label3D
var backend: Label3D
var backend_detail: Label3D
var details: Label3D
var bars: Array[MeshInstance3D] = []
var hud: SeeSawLatencyHUD
var help_on := true
var _hints: Array[Label3D] = []
var _health := "" # what /health said: mode, device, models
var _endpoint := ""


func _init() -> void:
	name = "InfoCard"
	var background := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = SIZE
	background.mesh = quad
	var shader := Shader.new()
	shader.code = SHADER
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("size", SIZE)
	material.render_priority = 3
	background.material_override = material
	background.position = Vector3(SIZE.x * 0.5 - PAD, -SIZE.y * 0.5 + PAD, -0.001)
	background.layers = LAYER
	add_child(background)
	title = _label(34, Vector3(0, 0, 0), 0.42)
	chips = _label(18, Vector3(0, -0.05, 0), 0.43, COLOR_DIM)
	help = _label(20, Vector3(0, -0.085, 0), 0.43)
	lens_label = _label(17, Vector3(COLUMN, 0, 0), 0.21)
	lens_label.visible = false
	bars_caption = _label(15, Vector3(COLUMN, BAR_BASELINE - 0.006, 0), 0.21, COLOR_DIM)
	bars_caption.text = "attention per group"
	bars_caption.visible = false
	# A thin line between what the probe shows and where it comes from.
	var rule := MeshInstance3D.new()
	var line := QuadMesh.new()
	line.size = Vector2(SIZE.x - 2.0 * PAD, 0.0015)
	rule.mesh = line
	rule.material_override = _unshaded(Color(1, 1, 1, 0.18))
	rule.position = Vector3(line.size.x * 0.5, -0.185, 0)
	rule.layers = LAYER
	add_child(rule)
	backend = _label(21, Vector3(0, -0.198, 0), SIZE.x - 2.0 * PAD)
	backend.text = "Backend: checking"
	backend_detail = _label(18, Vector3(0, -0.228, 0), SIZE.x - 2.0 * PAD, COLOR_DIM)
	details = _label(16, Vector3(0, -0.254, 0), SIZE.x - 2.0 * PAD, COLOR_DIM)
	for group in range(SeeSawOverlay.GROUPS):
		var bar := MeshInstance3D.new()
		var box := QuadMesh.new()
		box.size = Vector2(BAR_WIDTH, 1.0)
		bar.mesh = box
		bar.material_override = _unshaded(SeeSawOverlay.PALETTE[group])
		bar.visible = false
		bar.layers = LAYER
		add_child(bar)
		bars.append(bar)
	hud = load("res://scenes/LatencyHUD.tscn").instantiate()
	add_child(hud)
	hud.position = Vector3(SIZE.x - PAD + 0.025, PAD, 0)


func _ready() -> void:
	for node in hud.find_children("*", "VisualInstance3D", true, false):
		(node as VisualInstance3D).layers = LAYER
	set_help(help_on)


func _label(size: int, at: Vector3, width: float, color := COLOR_TEXT) -> Label3D:
	var label := Label3D.new()
	label.font_size = size
	label.pixel_size = 0.0008
	label.outline_size = 8
	label.position = at
	label.modulate = color
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.width = width / label.pixel_size
	label.no_depth_test = true
	label.render_priority = 4
	label.outline_render_priority = 3
	label.layers = LAYER
	add_child(label)
	return label


static func _unshaded(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	material.no_depth_test = true
	material.render_priority = 4
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material


## The headline (with its color) and the hint below it.
func set_state(headline: String, color: Color, hint: String, hint_color := COLOR_TEXT) -> void:
	title.text = headline
	title.modulate = color
	help.text = hint
	help.modulate = hint_color


## The current settings in one line, joined with dots.
func set_chips(items: Array[String]) -> void:
	chips.text = "  ·  ".join(items)


## The lens models (and the disagreement line); empty hides it.
func set_lens_text(text: String) -> void:
	lens_label.text = text
	lens_label.visible = not text.is_empty()


## One bar per group used, as tall as its attention; an empty `used` hides them.
func show_bars(attention: Array, used: PackedInt32Array) -> void:
	for group in range(bars.size()):
		var bar := bars[group]
		bar.visible = group in used
		var height := maxf(0.004, BAR_HEIGHT * clampf(float(attention[group]) if group < attention.size() else 0.0, 0.0, 1.0))
		bar.scale = Vector3(1, height, 1)
		bar.position = Vector3(COLUMN + group * (BAR_WIDTH + 0.004) + BAR_WIDTH * 0.5, BAR_BASELINE + height * 0.5, 0)
	bars_caption.visible = not used.is_empty()


func hide_bars() -> void:
	show_bars([], PackedInt32Array())


## Help on: the controller labels and the latency HUD beside the card.
func set_help(on: bool) -> void:
	help_on = on
	for hint in _hints:
		hint.visible = on
	if hud != null:
		hud.visible = on


## Writes what each button does next to the controllers (shown while help is on).
func add_hints(left: XRController3D, left_text: String, right: XRController3D, right_text: String) -> void:
	for pair: Array in [[left, left_text], [right, right_text]]:
		var hand: XRController3D = pair[0]
		if hand == null:
			continue
		var label := Label3D.new()
		label.name = "Hints"
		label.text = pair[1]
		label.font_size = 20
		label.pixel_size = 0.00045
		label.outline_size = 8
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.render_priority = 4
		label.outline_render_priority = 3
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		label.position = Vector3(0, 0.1, 0.03) # above the < Menu / < Rooms buttons
		label.layers = LAYER
		label.visible = help_on
		hand.add_child(label)
		_hints.append(label)


## The backend's answer to /health (null: not reachable) and the address asked.
func set_health(parsed: Variant, endpoint: String) -> void:
	_endpoint = endpoint
	if parsed is Dictionary:
		var models := PackedStringArray()
		for model: Variant in parsed.get("models", []):
			models.append(MODEL_NAMES.get(model, str(model)))
		var mode := str(parsed.get("mode", "?"))
		_health = "%s · %s · %s" % [mode.to_upper(), parsed.get("device", "?"), ", ".join(models)]
		backend.text = "Backend: %s  (%s)" % [_health, host(endpoint)]
		backend.modulate = COLOR_MOCK if mode == "mock" else COLOR_OK
	else:
		backend.text = "Backend: not reachable at %s" % host(endpoint)
		backend.modulate = COLOR_ERROR
		backend_detail.text = "Start sidecar/server.py on the PC; with the cable: tools/quest.sh connect"


## The backend check failed: `message` names every address tried (SeeSawBackendCheck.failure_message).
func set_health_failed(message: String) -> void:
	_health = ""
	backend.text = message
	backend.modulate = COLOR_ERROR
	backend_detail.text = "Start sidecar/server.py on the PC; with the cable: tools/quest.sh connect"


## "127.0.0.1:8765" from "http://127.0.0.1:8765/probe".
static func host(endpoint: String) -> String:
	return endpoint.get_slice("/", 2) if endpoint.count("/") >= 2 else endpoint


## Connects the backend rows and the HUD to a ProbeClient.
func bind_client(client: Node) -> void:
	hud.bind_client(client)
	client.result_ready.connect(_on_result)
	client.state_changed.connect(_on_state)


func _on_result(_probe_id: String, response: Dictionary, _context: Dictionary) -> void:
	var mock: bool = response.get("mode") == "mock"
	if mock:
		backend.text = "Backend: MOCK, fixture maps, not a model  (%s)" % host(_endpoint)
		backend.modulate = COLOR_MOCK
	elif not _health.is_empty():
		backend.text = "Backend: %s  (%s)" % [_health, host(_endpoint)]
		backend.modulate = COLOR_OK
	var upsamplers := PackedStringArray()
	for item: Dictionary in response.get("results", []):
		var upsampler: String = item.get("upsampler", "?")
		var name_text: String = MODEL_NAMES.get(item.get("model_id", "?"), str(item.get("model_id", "?")))
		upsamplers.append("%s %s" % [name_text, "FeatUp" if upsampler == "featup_jbu" else upsampler])
	backend_detail.text = "Last probe %s total, %s on the server  ·  %s" % [
		_seconds(response.get("client_total_ms")), _seconds(response.get("server_total_ms")), ", ".join(upsamplers)]
	backend_detail.modulate = COLOR_DIM


func _on_state(state: String, detail: String) -> void:
	if state != "idle" or detail.is_empty() or detail.begins_with("Applied") or detail.begins_with("Scene/session reset"):
		return
	var lower := detail.to_lower()
	if "transport" in lower or "connect" in lower or "timeout" in lower or "timed out" in lower:
		backend.text = "Backend: did not answer at %s" % host(_endpoint)
		backend.modulate = COLOR_ERROR


static func _seconds(ms: Variant) -> String:
	if typeof(ms) not in [TYPE_INT, TYPE_FLOAT]:
		return "n/a"
	return "%.2f s" % (float(ms) / 1000.0)


## Places the card below the line of sight, level, facing the user; `snap` jumps there, else it drifts.
func follow(delta: float, snap := false) -> void:
	if not is_instance_valid(head):
		return
	var forward := -head.global_basis.z
	forward.y = 0.0
	forward = forward.normalized() if forward.length() > 0.01 else Vector3.FORWARD
	var centre := head.global_position + forward * DISTANCE + Vector3(0, DROP, 0)
	var basis := Basis.looking_at(centre - head.global_position, Vector3.UP) # +Z (the text) faces the user
	basis = basis * Basis(Vector3.RIGHT, deg_to_rad(TILT_DEGREES)) # tilted up towards the eyes
	var target := Transform3D(basis, centre + basis * Vector3(-SIZE.x * 0.5 + PAD, SIZE.y * 0.5 - PAD, 0))
	if snap:
		global_transform = target
	else:
		var weight := 1.0 - exp(-3.0 * delta)
		var current := global_transform
		global_transform = Transform3D(current.basis.orthonormalized().slerp(target.basis, weight), current.origin.lerp(target.origin, weight))


func _process(delta: float) -> void:
	follow(delta)
