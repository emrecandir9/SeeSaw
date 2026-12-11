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

const SIZE := Vector2(0.58, 0.24) # width; the height is nominal: the card fits its content (card_size)
const PAD := 0.026
const DISTANCE := 0.85
const DROP := -0.27
const TILT_DEGREES := 18.0
const COLUMN := 0.33 # x of the right column (lens models, attention bars); the left column ends 2 cm before it
const BAR_WIDTH := 0.02
const BAR_GAP := 0.004
const BAR_HEIGHT := 0.065
const BAR_BASELINE := -0.12 # below the lens models' three lines
const ROW_GAP := 0.006 # between stacked rows
const BOTTOM_GAP := 0.012 # below the last row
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
# Pointing: a fresh hit counts this far past a tab's edge; a hovered tab stays hovered while the ray is within
# TAB_HOLD_MARGIN of it, and for HOVER_GRACE seconds after it slips off (pulling the trigger moves the hand).
const TAB_HIT_MARGIN := 0.015
const TAB_HOLD_MARGIN := 0.03
const HOVER_GRACE := 0.3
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

## Navigation tabs centred under the card's bottom edge, in the order given (the last one rightmost). They are
## children of the card, so they move and tilt with it and never cover it; they follow its height (_layout).
func set_tabs(names: Array) -> void:
	for tab in _tabs:
		tab.panel.queue_free()
	_tabs.clear()
	var row := names.size() * TAB_SIZE.x + (names.size() - 1) * TAB_GAP
	var x := SIZE.x * 0.5 - PAD - row * 0.5 + TAB_SIZE.x * 0.5
	for tab_name in names:
		var panel := rounded_panel(TAB_SIZE, COLOR_TAB, 0.018, 3)
		panel.name = tab_name + "Tab"
		panel.position = Vector3(x, _tab_row_y(), -0.001)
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
		_pointer.visible = false
		_pointer.layers = LAYER
		add_child(_pointer)
		_dot = MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 0.006
		sphere.height = 0.012
		_dot.mesh = sphere
		_dot.material_override = _unshaded(Color(1, 1, 1))
		_dot.visible = false
		_dot.layers = LAYER
		add_child(_dot)


## The divider's height on the card (card-local y): below the left column and the bars, whichever is lower.
func rule_y() -> float:
	return _rule.position.y


## The card's current size in metres: SIZE.x wide, as tall as its content.
func card_size() -> Vector2:
	return _size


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


## The tab a ray hits in the card's current transform (up to `margin` past its edge), or "".
func tab_at(origin: Vector3, direction: Vector3, margin := TAB_HIT_MARGIN) -> String:
	var hit := _plane_hit(origin, direction)
	if hit.is_empty():
		return ""
	for tab in _tabs:
		if _near_tab(tab, hit.local, margin):
			return tab.name
	return ""


## Right controller ray, every frame (`delta` = frame time): highlights the tab it points at, holding the hover
## through small slips (TAB_HOLD_MARGIN, HOVER_GRACE), and while the ray meets the card or a tab draws a line to
## that point with a dot at its end; returns the hovered tab or "". The mode presses the tab with the trigger
## instead of probing. While pointed at, the card holds still (follow).
func point_at(origin: Vector3, direction: Vector3, delta := 0.0) -> String:
	var hit := _plane_hit(origin, direction)
	var tab_name := tab_at(origin, direction)
	if not tab_name.is_empty():
		_grace_left = HOVER_GRACE
	elif not hovered_tab.is_empty():
		var held := _tab_named(hovered_tab)
		if not hit.is_empty() and not held.is_empty() and _near_tab(held, hit.local, TAB_HOLD_MARGIN):
			tab_name = hovered_tab
			_grace_left = HOVER_GRACE
		else:
			_grace_left -= delta
			if _grace_left > 0.0:
				tab_name = hovered_tab
	set_hovered_tab(tab_name)
	pointing = not hit.is_empty() and (_on_card(hit.local) or not tab_at(origin, direction, TAB_HOLD_MARGIN).is_empty())
	if _pointer != null:
		_pointer.visible = pointing
		_dot.visible = pointing
		if pointing:
			var at: Vector3 = hit.world
			var length := origin.distance_to(at)
			if is_instance_valid(hand):
				# Under the hand, along its -Z (the ray): it moves with the controller's latest pose, which the
				# headset updates just before drawing, so the line stays on the controller.
				if _pointer.get_parent() != hand:
					_pointer.reparent(hand, false)
				_pointer.top_level = false
				_pointer.transform = Transform3D(Basis().scaled(Vector3(1, 1, length)), Vector3(0, 0, -length * 0.5))
			else:
				if _pointer.get_parent() != self:
					_pointer.reparent(self, false)
				_pointer.top_level = true
				_pointer.global_transform = Transform3D(Basis.looking_at(at - origin, Vector3.UP).scaled(Vector3(1, 1, length)), (origin + at) * 0.5)
			_dot.position = hit.local + Vector3(0, 0, 0.002) # on the card, so it moves with it
	return tab_name


func pointer_visible() -> bool:
	return _pointer != null and _pointer.visible


func pointer_line() -> MeshInstance3D:
	return _pointer


func pointer_dot() -> MeshInstance3D:
	return _dot


## The tabs' row: centred under the card's bottom edge.
func _tab_row_y() -> float:
	return -(_size.y - PAD) - TAB_GAP - TAB_SIZE.y * 0.5


func _exit_tree() -> void:
	if is_instance_valid(_pointer) and _pointer.get_parent() != self:
		_pointer.queue_free() # it hangs from the controller while pointing


func _tab_named(tab_name: String) -> Dictionary:
	for tab in _tabs:
		if tab.name == tab_name:
			return tab
	return {}


func _near_tab(tab: Dictionary, local: Vector3, margin: float) -> bool:
	var centre: Vector3 = (tab.panel as Node3D).position
	return absf(local.x - centre.x) <= TAB_SIZE.x * 0.5 + margin and absf(local.y - centre.y) <= TAB_SIZE.y * 0.5 + margin


func _on_card(local: Vector3) -> bool:
	return local.x >= -PAD and local.x <= _size.x - PAD and local.y <= PAD and local.y >= -(_size.y - PAD)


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
## The right controller: the pointer line hangs from it, so it stays attached (point_at casts from it).
var hand: Node3D
var _dot: MeshInstance3D # where the pointer meets the card
var _grace_left := 0.0
## True while the right controller ray meets the card or a tab (point_at): the card holds still.
var pointing := false
var _size := SIZE
var _background: MeshInstance3D
var _rule: MeshInstance3D
var _health := "" # what /health said: mode, device, models
var _endpoint := ""


func _init() -> void:
	name = "InfoCard"
	_background = MeshInstance3D.new()
	_background.mesh = QuadMesh.new()
	var shader := Shader.new()
	shader.code = SHADER
	var material := ShaderMaterial.new()
	material.shader = shader
	material.render_priority = 3
	_background.material_override = material
	_background.layers = LAYER
	add_child(_background)
	title = _label(30, Vector3(0, 0, 0), COLUMN - 0.02)
	chips = _label(16, Vector3.ZERO, COLUMN - 0.02, COLOR_DIM)
	help = _label(18, Vector3.ZERO, COLUMN - 0.02)
	lens_label = _label(15, Vector3(COLUMN, 0, 0), SIZE.x - 2.0 * PAD - COLUMN)
	lens_label.visible = false
	bars_caption = _label(16, Vector3(COLUMN, BAR_BASELINE - 0.004, 0), SIZE.x - 2.0 * PAD - COLUMN, COLOR_DIM)
	bars_caption.text = "attention per group"
	bars_caption.visible = false
	# A thin line between what the probe shows and where it comes from.
	_rule = MeshInstance3D.new()
	var line := QuadMesh.new()
	line.size = Vector2(SIZE.x - 2.0 * PAD, 0.0015)
	_rule.mesh = line
	_rule.material_override = _unshaded(Color(1, 1, 1, 0.18))
	_rule.position = Vector3(line.size.x * 0.5, 0, 0)
	_rule.layers = LAYER
	add_child(_rule)
	backend = _label(18, Vector3.ZERO, SIZE.x - 2.0 * PAD)
	backend.text = "Backend: checking"
	backend_detail = _label(15, Vector3.ZERO, SIZE.x - 2.0 * PAD, COLOR_DIM)
	details = _label(14, Vector3.ZERO, SIZE.x - 2.0 * PAD, COLOR_DIM)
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


## Stacks the rows from their real text heights (a hint or a chip line may wrap) and fits the card around them:
## left column (title, chips, hint) beside the right column (lens models, bars), the divider below both, then
## the backend rows; the card ends BOTTOM_GAP below the last row that has text.
func _layout() -> void:
	chips.position.y = _bottom(title, 0.0) - ROW_GAP
	help.position.y = _bottom(chips, chips.position.y) - ROW_GAP
	var above := minf(_bottom(help, help.position.y), _bottom(lens_label, 0.0) if lens_label.visible else 0.0)
	if bars_caption.visible:
		above = minf(above, _bottom(bars_caption, bars_caption.position.y))
	_rule.position.y = above - ROW_GAP - 0.002
	var y := _rule.position.y - ROW_GAP - 0.002
	var lowest := y
	for row: Label3D in [backend, backend_detail, details]:
		row.position.y = y
		if not row.text.is_empty():
			lowest = _bottom(row, y)
			y = lowest - ROW_GAP * 0.5
	var height := PAD - (lowest - BOTTOM_GAP)
	if not is_equal_approx(height, _size.y):
		_size = Vector2(SIZE.x, height)
		(_background.mesh as QuadMesh).size = _size
		(_background.material_override as ShaderMaterial).set_shader_parameter("size", _size)
		_background.position = Vector3(_size.x * 0.5 - PAD, -_size.y * 0.5 + PAD, -0.001)
		for tab in _tabs:
			(tab.panel as Node3D).position.y = _tab_row_y()


## The lowest point of a label's text (card-local y), or `fallback` when it has none.
func _bottom(label: Label3D, fallback: float) -> float:
	if label.text.is_empty():
		return fallback
	return label.position.y + label.get_aabb().position.y


func _ready() -> void:
	for node in hud.find_children("*", "VisualInstance3D", true, false):
		(node as VisualInstance3D).layers = LAYER
	set_details(details_on)
	_size = Vector2.ZERO
	_layout()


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
		bar.position = Vector3(COLUMN + group * (BAR_WIDTH + BAR_GAP) + BAR_WIDTH * 0.5, BAR_BASELINE + height * 0.5, 0)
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
	elif pointing or not hovered_tab.is_empty():
		return # hold still under the pointer
	else:
		var weight := 1.0 - exp(-3.0 * delta)
		var current := global_transform
		global_transform = Transform3D(current.basis.orthonormalized().slerp(target.basis, weight), current.origin.lerp(target.origin, weight))


func _process(delta: float) -> void:
	_layout()
	follow(delta)
	if hud.visible:
		# Above the card's top edge, left-aligned with it; the HUD grows down from its origin.
		var plate: MeshInstance3D = hud.get_node("Panel/Background")
		hud.position = Vector3(-PAD + 0.012, PAD + 0.015 + (plate.mesh as QuadMesh).size.y - 0.012, 0)
