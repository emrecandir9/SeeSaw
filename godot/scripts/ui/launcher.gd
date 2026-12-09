class_name SeeSawLauncher
extends Node3D
## Start menu (owner: Yernur): choose the virtual room or the real world. It is the first scene of the
## SeeSaw Quest app and works on the desktop and over Link too. Every mode returns here with the left
## controller's menu button or M (`SeeSawLauncher.open(get_tree())`).
##
## Headset: point at a card with the right controller and pull the trigger; B recentres the cards.
## Desktop: click a card, or press 1 / 2.

signal selected(scene: String)

const PATH := "res://scenes/Launcher.tscn"
const MODES: Array[Dictionary] = [
	{"title": "Virtual room", "scene": "res://scenes/UIPreview.tscn",
		"detail": "Probe the demo room: groups painted on\nits surfaces, comparison lens, latency HUD"},
	{"title": "Real world", "scene": "res://scenes/CameraProbe.tscn",
		"detail": "Probe the Quest camera: live frame,\ngroups x attention panel, latency HUD"},
]
const CARD := Vector2(0.52, 0.34)
const COLOR_CARD := Color(0.12, 0.14, 0.19)
const COLOR_HOVER := Color(0.2, 0.36, 0.55)

## False keeps the scene (tests); true switches to the chosen mode.
@export var change_scene := true

var cards: Array[MeshInstance3D] = []
var hovered := -1
var xr_active := false
var _head: Node3D
var _hand: XRController3D
var _beam: MeshInstance3D
var _status: Label3D
var _menu: Node3D
var _placed := false
const BACKEND_FILE := "user://seesaw_backend.txt"
const DEFAULT_ENDPOINT := "http://127.0.0.1:8765/probe"


## The sidecar's /probe URL for every mode: SEESAW_ENDPOINT, else the first line of user://seesaw_backend.txt
## (on the Quest: `tools/quest.sh backend http://<PC address>:8765/probe`, for Wi-Fi without the cable), else
## 127.0.0.1:8765, which the Quest reaches over USB through `adb reverse tcp:8765 tcp:8765`.
static func backend_endpoint() -> String:
	var endpoint := OS.get_environment("SEESAW_ENDPOINT")
	if endpoint.is_empty() and FileAccess.file_exists(BACKEND_FILE):
		endpoint = FileAccess.get_file_as_string(BACKEND_FILE).strip_edges().get_slice("\n", 0).strip_edges()
	return endpoint if not endpoint.is_empty() else DEFAULT_ENDPOINT


## Where probes go when backend_endpoint() does not answer: the second line of user://seesaw_backend.txt, for
## example the PC's Wi-Fi address while the first line keeps the cable (127.0.0.1 through adb reverse).
static func fallback_endpoint() -> String:
	if not OS.get_environment("SEESAW_ENDPOINT").is_empty() or not FileAccess.file_exists(BACKEND_FILE):
		return ""
	var lines := FileAccess.get_file_as_string(BACKEND_FILE).strip_edges().split("\n")
	return lines[1].strip_edges() if lines.size() > 1 else ""


## Returns to the start menu from any mode.
static func open(tree: SceneTree) -> void:
	tree.change_scene_to_file.call_deferred(PATH)


func _ready() -> void:
	var origin := XROrigin3D.new()
	add_child(origin)
	var xr := XRServer.find_interface("OpenXR")
	xr_active = xr != null and xr.is_initialized()
	get_viewport().use_xr = xr_active
	get_viewport().transparent_bg = false
	if xr_active:
		xr.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_OPAQUE
		_head = XRCamera3D.new()
		origin.add_child(_head)
		_hand = XRController3D.new()
		_hand.tracker = "right_hand"
		_hand.pose = "aim"
		origin.add_child(_hand)
		_hand.button_pressed.connect(_on_button)
		_beam = MeshInstance3D.new()
		var beam := BoxMesh.new()
		beam.size = Vector3(0.004, 0.004, 2.0)
		_beam.mesh = beam
		_beam.position = Vector3(0, 0, -1.0)
		_beam.material_override = _unshaded(Color(0.9, 0.95, 1.0))
		_hand.add_child(_beam)
	else:
		var camera := Camera3D.new()
		camera.position = Vector3(0, 1.6, 0)
		origin.add_child(camera)
		_head = camera
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.035, 0.045, 0.065)
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	_build_menu()
	_check_backend()
	if not xr_active:
		recenter()


func _build_menu() -> void:
	_menu = Node3D.new()
	add_child(_menu)
	var title := _label("SeeSaw: probe a vision transformer", 40, Vector3(0, CARD.y * 0.5 + 0.12, 0))
	title.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	for index in range(MODES.size()):
		var mode: Dictionary = MODES[index]
		var quad := QuadMesh.new()
		quad.size = CARD
		var card := MeshInstance3D.new()
		card.mesh = quad
		card.material_override = _unshaded(COLOR_CARD)
		card.position = Vector3((index - 0.5) * (CARD.x + 0.06), 0, 0)
		_menu.add_child(card)
		cards.append(card)
		var heading := _label("%d  %s" % [index + 1, mode.title], 44, card.position + Vector3(0, 0.07, 0.002))
		heading.modulate = Color(1, 1, 1)
		_label(mode.detail, 30, card.position + Vector3(0, -0.06, 0.002))
	_status = _label("", 30, Vector3(0, -CARD.y * 0.5 - 0.05, 0))
	_status.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_status.text = ("Point with the right controller, trigger to choose | B recentres" if xr_active else "Click a card or press 1 / 2") + "\nBackend: checking"


func _label(text: String, size: int, at: Vector3) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font_size = size
	label.pixel_size = 0.0008
	label.outline_size = 6
	label.position = at
	_menu.add_child(label)
	return label


static func _unshaded(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	return material


## Cards 1.2 m in front of the head, level, at eye height.
func recenter() -> void:
	var forward := -_head.global_basis.z
	forward.y = 0.0
	forward = forward.normalized() if forward.length() > 0.01 else Vector3.FORWARD
	_menu.global_transform = Transform3D(Basis.looking_at(forward, Vector3.UP), _head.global_position + forward * 1.2)
	_placed = true


## Index of the card a ray hits, or -1. Pure geometry: no physics bodies needed.
func card_at(origin: Vector3, direction: Vector3) -> int:
	for index in range(cards.size()):
		var card := cards[index]
		var normal := card.global_basis.z
		var facing := direction.dot(normal)
		if absf(facing) < 0.0001:
			continue
		var distance := (card.global_position - origin).dot(normal) / facing
		if distance <= 0.0:
			continue
		var local := card.global_transform.affine_inverse() * (origin + direction * distance)
		if absf(local.x) <= CARD.x * 0.5 and absf(local.y) <= CARD.y * 0.5:
			return index
	return -1


func _set_hovered(index: int) -> void:
	if index == hovered:
		return
	hovered = index
	for i in range(cards.size()):
		(cards[i].material_override as StandardMaterial3D).albedo_color = COLOR_HOVER if i == hovered else COLOR_CARD


func select(index: int) -> void:
	if index < 0 or index >= MODES.size():
		return
	var scene: String = MODES[index].scene
	selected.emit(scene)
	if change_scene:
		get_tree().change_scene_to_file.call_deferred(scene)


func _process(_delta: float) -> void:
	if not xr_active:
		return
	# The head pose arrives a few frames after start on the Quest: place the cards once it does.
	if not _placed and _head.global_position.length() > 0.01:
		recenter()
	if _hand.get_has_tracking_data():
		_set_hovered(card_at(_hand.global_position, -_hand.global_basis.z))
	_beam.visible = _hand.get_has_tracking_data()


func _on_button(action: String) -> void:
	if action == "trigger_click":
		select(hovered)
	elif action == "by_button":
		recenter()


func _unhandled_input(event: InputEvent) -> void:
	if xr_active:
		return
	if event is InputEventMouseMotion or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		var camera := _head as Camera3D
		_set_hovered(card_at(camera.project_ray_origin(event.position), camera.project_ray_normal(event.position)))
		if event is InputEventMouseButton:
			select(hovered)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_1:
			select(0)
		elif event.keycode == KEY_2:
			select(1)


## Shows whether the sidecar answers, and in which mode, before a mode is chosen.
func _check_backend(base: String = backend_endpoint()) -> void:
	var request := HTTPRequest.new()
	request.timeout = 3.0
	add_child(request)
	request.request_completed.connect(func(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
		request.queue_free()
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8()) if result == HTTPRequest.RESULT_SUCCESS and code == 200 else null
		var lines := _status.text.split("\n")
		if parsed is Dictionary:
			lines[1] = "Backend: %s, %s, models %s (%s)" % [parsed.get("mode", "?"), parsed.get("device", "?"), ", ".join(PackedStringArray(parsed.get("models", []))), base.get_slice("/", 2)]
		elif base != fallback_endpoint() and not fallback_endpoint().is_empty():
			_check_backend(fallback_endpoint())
			return
		else:
			lines[1] = "Backend: not reachable at %s (start sidecar/server.py; on the Quest: adb reverse tcp:8765 tcp:8765)" % _health_url(base)
		_status.text = "\n".join(lines))
	request.request(_health_url(base))


static func _health_url(base: String) -> String:
	return base.trim_suffix("/probe") + "/health"
