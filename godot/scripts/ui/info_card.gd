class_name SeeSawInfoCard
extends Node3D
## The info card of both modes (owner: Yernur): what is happening, the current settings, one hint, the lens
## models, the attention per group, and the backend, on a dark rounded card below the line of sight. It drifts
## after the head (lazy follow) instead of being fixed to it, which is easier on the eyes. With details on, the
## latency HUD (stage times) sits above it.
##
##   var card := SeeSawInfoCard.new()
##   add_child(card)
##   card.head = camera                   # XRCamera3D or the desktop camera
##   card.bind_client(client)             # backend rows and the HUD follow every probe
##   card.set_state("Ready", SeeSawInfoCard.COLOR_TEXT, "Pull the trigger to probe")
##
## Every visual is on render layer 2, which the virtual room's capture camera (cull mask 1) does not see.

const SIZE := Vector2(0.65, 0.262)
const PAD := 0.026
const DISTANCE := 0.85
const DROP := -0.27
const TILT_DEGREES := 18.0
const COLUMN := 0.41 # x of the right column (lens models, attention bars)
const BAR_WIDTH := 0.016
const BAR_HEIGHT := 0.05
const BAR_BASELINE := -0.106
const RULE_Y := -0.132 # the divider between what the probe shows and where it comes from
const LAYER := 2
const COLOR_TEXT := Color(0.92, 0.95, 1.0)
const COLOR_DIM := Color(0.72, 0.76, 0.84)
const COLOR_BUSY := Color(1.0, 0.85, 0.35)
const COLOR_OK := Color(0.55, 0.95, 0.6)
const COLOR_ERROR := Color(1.0, 0.55, 0.5)
const COLOR_MOCK := Color(1.0, 0.65, 0.25)
const MODEL_NAMES := {"dino_vits16": "DINO v1", "dinov2_vits14": "DINOv2"}
const TAB_SIZE := Vector2(0.12, 0.045)
const TAB_GAP := 0.012
const COLOR_TAB := Color(0.12, 0.13, 0.19, 0.92)
const COLOR_TAB_HOVER := Color(0.33, 0.24, 0.58, 0.97) # the menu's dark purple accent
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

## Navigation tabs on the card's top edge, right end, in the order given (the last one rightmost). They are
## children of the card, so they move and tilt with it and never cover it.
func set_tabs(names: Array) -> void:
	for tab in _tabs:
		tab.panel.queue_free()
	_tabs.clear()
	var x := SIZE.x - PAD - 0.01 - TAB_SIZE.x * 0.5 - (names.size() - 1) * (TAB_SIZE.x + TAB_GAP)
	for tab_name in names:
		var panel := rounded_panel(TAB_SIZE, COLOR_TAB, 0.018, 3)
		panel.name = tab_name + "Tab"
		panel.position = Vector3(x, PAD + TAB_GAP + TAB_SIZE.y * 0.5, -0.001)
		add_child(panel)
		var label := Label3D.new()
		label.text = tab_name
		label.font_size = 22
		label.pixel_size = 0.0008
		label.outline_size = 0
		label.position = Vector3(0, 0, 0.002)
		label.no_depth_test = true
		label.render_priority = 4
		label.layers = LAYER
		panel.add_child(label)
		_tabs.append({"name": tab_name, "panel": panel})
		x += TAB_SIZE.x + TAB_GAP
	if _pointer == null:
		_pointer = MeshInstance3D.new()
		var beam := BoxMesh.new()
		beam.size = Vector3(0.003, 0.003, 1.0)
		_pointer.mesh = beam
		_pointer.material_override = _unshaded(Color(0.85, 0.82, 1.0, 0.9))
		_pointer.top_level = true
		_pointer.visible = false
		_pointer.layers = LAYER
		add_child(_pointer)


## The divider's height on the card (card-local y).
func rule_y() -> float:
	return RULE_Y


func tab_names() -> Array[String]:
	var names: Array[String] = []
	for tab in _tabs:
		names.append(tab.name)
	return names


## A tab's centre in world space.
func tab_position(tab_name: String) -> Vector3:
	for tab in _tabs:
		if tab.name == tab_name:
			return (tab.panel as Node3D).global_position
	return Vector3.ZERO


## The tab a ray hits in the card's current transform, or "".
func tab_at(origin: Vector3, direction: Vector3) -> String:
	var hit := _plane_hit(origin, direction)
	if hit.is_empty():
		return ""
	for tab in _tabs:
		var local: Vector3 = (tab.panel as Node3D).position
		if absf(hit.local.x - local.x) <= TAB_SIZE.x * 0.5 and absf(hit.local.y - local.y) <= TAB_SIZE.y * 0.5:
			return tab.name
	return ""


## Right controller ray, every frame: highlights the tab it points at and draws a short line to it; returns
## the tab name or "" (then no line). The mode presses the tab with the trigger instead of probing.
func point_at(origin: Vector3, direction: Vector3) -> String:
	var tab_name := tab_at(origin, direction)
	set_hovered_tab(tab_name)
	if _pointer != null:
		_pointer.visible = not tab_name.is_empty()
		if _pointer.visible:
			var hit: Vector3 = _plane_hit(origin, direction).world
			var length := origin.distance_to(hit)
			_pointer.global_transform = Transform3D(Basis.looking_at(hit - origin, Vector3.UP).scaled(Vector3(1, 1, length)), (origin + hit) * 0.5)
	return tab_name


func pointer_visible() -> bool:
	return _pointer != null and _pointer.visible


func set_hovered_tab(tab_name: String) -> void:
	hovered_tab = tab_name
	for tab in _tabs:
		(tab.panel as MeshInstance3D).material_override.set_shader_parameter("color", COLOR_TAB_HOVER if tab.name == tab_name else COLOR_TAB)


## Presses the hovered tab (emits tab_pressed); false if none is hovered.
func press_hovered() -> bool:
	if hovered_tab.is_empty():
		return false
	tab_pressed.emit(hovered_tab)
	return true


## Where a ray meets the card plane: {"world", "local"}, or {} when it points away or along it.
func _plane_hit(origin: Vector3, direction: Vector3) -> Dictionary:
	var to_local := global_transform.affine_inverse()
	var local_origin := to_local * origin
	var local_direction := to_local.basis * direction
	if absf(local_direction.z) < 0.0001:
		return {}
	var t := -local_origin.z / local_direction.z
	if t <= 0.0:
		return {}
	var local := local_origin + local_direction * t
	return {"world": global_transform * local, "local": local}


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


## Emitted when the right controller presses a tab ("Rooms", "Menu").
signal tab_pressed(name: String)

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
var details_on := false
var hovered_tab := ""
var _tabs: Array[Dictionary] = [] # {name, panel}
var _pointer: MeshInstance3D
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
	title = _label(30, Vector3(0, 0, 0), COLUMN - 0.02)
	chips = _label(16, Vector3(0, -0.036, 0), COLUMN - 0.02, COLOR_DIM)
	help = _label(18, Vector3(0, -0.062, 0), COLUMN - 0.02)
	lens_label = _label(15, Vector3(COLUMN, 0, 0), SIZE.x - 2.0 * PAD - COLUMN)
	lens_label.visible = false
	bars_caption = _label(13, Vector3(COLUMN, BAR_BASELINE - 0.004, 0), SIZE.x - 2.0 * PAD - COLUMN, COLOR_DIM)
	bars_caption.text = "attention per group"
	bars_caption.visible = false
	# A thin line between what the probe shows and where it comes from.
	var rule := MeshInstance3D.new()
	var line := QuadMesh.new()
	line.size = Vector2(SIZE.x - 2.0 * PAD, 0.0015)
	rule.mesh = line
	rule.material_override = _unshaded(Color(1, 1, 1, 0.18))
	rule.position = Vector3(line.size.x * 0.5, RULE_Y, 0)
	rule.layers = LAYER
	add_child(rule)
	backend = _label(18, Vector3(0, RULE_Y - 0.008, 0), SIZE.x - 2.0 * PAD)
	backend.text = "Backend: checking"
	backend_detail = _label(15, Vector3(0, RULE_Y - 0.032, 0), SIZE.x - 2.0 * PAD, COLOR_DIM)
	details = _label(14, Vector3(0, RULE_Y - 0.054, 0), SIZE.x - 2.0 * PAD, COLOR_DIM)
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
	hud.visible = false


func _ready() -> void:
	for node in hud.find_children("*", "VisualInstance3D", true, false):
		(node as VisualInstance3D).layers = LAYER
	set_details(details_on)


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


## Details on: the latency HUD (stage times), above the card so it stays in view.
func set_details(on: bool) -> void:
	details_on = on
	if hud != null:
		hud.visible = on


## "groups 5" when the shown result used the selected count, "groups 5 (next probe)" when the next one will.
static func groups_chip(selected: Variant, used: Variant) -> String:
	if str(selected) == str(used):
		return "groups %s" % str(selected)
	return "groups %s (next probe)" % str(selected)


## The last item of the settings line: how to open help.
static func help_chip(xr: bool) -> String:
	return "☰ help" if xr else "H: help"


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
	if hud.visible:
		# Above the card's top edge, left-aligned with it; the HUD grows down from its origin.
		var plate: MeshInstance3D = hud.get_node("Panel/Background")
		hud.position = Vector3(-PAD + 0.012, PAD + 0.015 + (plate.mesh as QuadMesh).size.y - 0.012, 0)
