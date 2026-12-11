class_name SeeSawLauncher
extends Node3D
## Start menu (owner: Yernur): choose the virtual room or the real world; the virtual room then opens a second
## page to pick one of the DemoWorld rooms, each shown with a preview picture. It is the first scene of the SeeSaw
## Quest app and works on the desktop and over Link too. Every mode comes back here: `SeeSawLauncher.open(tree)`
## opens the first page, `SeeSawLauncher.open(tree, "rooms")` the room picker.
##
## Headset: point at a card with the right controller and pull the trigger; B recentres the cards.
## Desktop: click a card, or press its number; Backspace or Esc goes back a page.

signal selected(scene: String)

const PATH := "res://scenes/Launcher.tscn"
const ROOM_SCENE := "res://scenes/UIPreview.tscn"
const MODES: Array[Dictionary] = [
	{"title": "Virtual room", "scene": ROOM_SCENE,
		"detail": "Pick one of 4 rooms and probe it: groups\npainted on its surfaces, comparison lens"},
	{"title": "Real world", "scene": "res://scenes/CameraProbe.tscn",
		"detail": "Probe what the Quest camera sees:\ngroups painted on the room, comparison lens"},
]
## The rooms of the second page, in SeeSawSceneBuilder.NAMES order. Previews: scripts/ui/render_room_previews.gd.
const ROOMS: Array[Dictionary] = [
	{"scenario": "test_room", "title": "Test room", "detail": "Simple shapes, clear colours"},
	{"scenario": "living_room", "title": "Living room", "detail": "Sofa, armchairs, shelves, TV"},
	{"scenario": "saloon", "title": "Saloon", "detail": "Wooden bar, chairs, barrels"},
	{"scenario": "street", "title": "Street", "detail": "Outdoor alley, pipes, barriers"},
]
const PREVIEWS := "res://assets/previews/%s.png"
const CARD := Vector2(0.52, 0.34)
const ROOM_CARD := Vector2(0.46, 0.34)
const BACK_CARD := Vector2(0.2, 0.07)
const COLOR_CARD := Color(0.12, 0.14, 0.19)
const COLOR_HOVER := Color(0.2, 0.36, 0.55)
const COLOR_BACK := Color(0.2, 0.22, 0.28)

## The room the virtual room opens (a SeeSawSceneBuilder name); set by the room picker, kept between scenes.
static var room := ""
## The page the next launcher opens on ("home" or "rooms"), set by open().
static var _next_page := "home"

## False keeps the scene (tests); true switches to the chosen mode.
@export var change_scene := true

## "home" (virtual room / real world) or "rooms" (the room picker).
var page := "home"
## The clickable quads of the current page, and what each one does.
var cards: Array[MeshInstance3D] = []
var _actions: Array[Callable] = []
var _colors: Array[Color] = []
var _page_root: Node3D
var hovered := -1
var xr_active := false
var _head: Node3D
var _hand: XRController3D
var _beam: MeshInstance3D
var _status: Label3D
## The backend line: on its own plate above the title, large and colored (green ready, orange mock, red
## not reachable), so it can be read at a glance.
var backend_label: Label3D
var _backend_plate: MeshInstance3D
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


## How the modes upload the capture: the third line of user://seesaw_backend.txt ("png" or "jpeg"), else PNG.
static func upload_format() -> String:
	if not FileAccess.file_exists(BACKEND_FILE):
		return "png"
	return upload_format_from(FileAccess.get_file_as_string(BACKEND_FILE))


static func upload_format_from(text: String) -> String:
	var lines := text.strip_edges().split("\n")
	return "jpeg" if lines.size() > 2 and lines[2].strip_edges() == "jpeg" else "png"


## Returns to the start menu from any mode: page "home" (virtual room / real world) or "rooms" (the room picker).
static func open(tree: SceneTree, to_page := "home") -> void:
	_next_page = to_page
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
	_status = _label("", 30, Vector3.ZERO, _menu)
	_status.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	var plate := QuadMesh.new()
	plate.size = Vector2(1.15, 0.075)
	_backend_plate = MeshInstance3D.new()
	_backend_plate.mesh = plate
	_backend_plate.material_override = _unshaded(Color(0.08, 0.1, 0.14))
	_menu.add_child(_backend_plate)
	backend_label = _label("Backend: checking...", 34, Vector3.ZERO, _menu)
	backend_label.modulate = Color(0.85, 0.88, 0.95)
	var first := _next_page
	_next_page = "home"
	show_page(first)


## Replaces the cards with those of `to_page`: "home" or "rooms".
func show_page(to_page: String) -> void:
	page = to_page if to_page == "rooms" else "home"
	if is_instance_valid(_page_root):
		_menu.remove_child(_page_root)
		_page_root.queue_free()
	_page_root = Node3D.new()
	_menu.add_child(_page_root)
	cards.clear()
	_actions.clear()
	_colors.clear()
	hovered = -1
	var bottom: float
	if page == "home":
		var title := _label("SeeSaw: probe a vision transformer", 40, Vector3(0, CARD.y * 0.5 + 0.12, 0))
		title.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		for index in range(MODES.size()):
			var mode: Dictionary = MODES[index]
			var at := Vector3((index - 0.5) * (CARD.x + 0.06), 0, 0)
			var action: Callable = show_page.bind("rooms") if mode.scene == ROOM_SCENE else _open_scene.bind(mode.scene)
			_add_card(at, CARD, COLOR_CARD, action)
			_label("%d  %s" % [index + 1, mode.title], 44, at + Vector3(0, 0.07, 0.002)).modulate = Color(1, 1, 1)
			_label(mode.detail, 30, at + Vector3(0, -0.06, 0.002))
		bottom = -CARD.y * 0.5 - 0.05
	else:
		var gap := 0.04
		var top := ROOM_CARD.y + gap * 0.5
		var title := _label("Choose a room", 44, Vector3(0, top + 0.1, 0))
		title.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		for index in range(ROOMS.size()):
			var info: Dictionary = ROOMS[index]
			var at := Vector3((index % 2 - 0.5) * (ROOM_CARD.x + gap), (0.5 - index / 2) * (ROOM_CARD.y + gap), 0)
			_add_card(at, ROOM_CARD, COLOR_CARD, choose_room.bind(info.scenario))
			_add_preview(info.scenario, at + Vector3(0, 0.04, 0.002))
			var name_label := _label("%d  %s" % [index + 1, info.title], 36, at + Vector3(-ROOM_CARD.x * 0.5 + 0.02, -0.115, 0.002))
			name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			name_label.modulate = Color(1, 1, 1)
			var detail := _label(info.detail, 26, at + Vector3(-ROOM_CARD.x * 0.5 + 0.02, -0.148, 0.002))
			detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		# Back to the first page: top left, beside the title.
		var back_at := Vector3(-ROOM_CARD.x - gap * 0.5 + BACK_CARD.x * 0.5, top + 0.1 + BACK_CARD.y * 0.5, 0)
		_add_card(back_at, BACK_CARD, COLOR_BACK, show_page.bind("home"))
		_label("< Back", 36, back_at + Vector3(0, 0, 0.002)).modulate = Color(1, 1, 1)
		bottom = -top - 0.04
	_status.position = Vector3(0, bottom, 0)
	_status.text = _hint()
	# The backend plate sits just above the page title.
	var top := CARD.y * 0.5 + 0.12 if page == "home" else ROOM_CARD.y + 0.02 + 0.1
	_backend_plate.position = Vector3(0, top + 0.12, -0.001)
	backend_label.position = Vector3(0, top + 0.12, 0.001)


func _hint() -> String:
	if page == "rooms":
		return "Point with the right controller, trigger to choose | B recentres" if xr_active else "Click a room or press 1-4 | Backspace: back"
	return "Point with the right controller, trigger to choose | B recentres" if xr_active else "Click a card or press 1 / 2"


func _add_card(at: Vector3, size: Vector2, color: Color, action: Callable) -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = size
	var card := MeshInstance3D.new()
	card.mesh = quad
	card.material_override = _unshaded(color)
	card.position = at
	_page_root.add_child(card)
	cards.append(card)
	_actions.append(action)
	_colors.append(color)
	return card


## The room's preview picture, 16:9, or a placeholder when it has not been rendered.
func _add_preview(scenario: String, at: Vector3) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(ROOM_CARD.x - 0.04, (ROOM_CARD.x - 0.04) * 9.0 / 16.0)
	var picture := MeshInstance3D.new()
	picture.mesh = quad
	var material := _unshaded(Color(0.06, 0.07, 0.1))
	var path := PREVIEWS % scenario
	if ResourceLoader.exists(path):
		material.albedo_color = Color(1, 1, 1)
		material.albedo_texture = load(path)
	else:
		_label("no preview", 28, at + Vector3(0, 0, 0.002))
	picture.material_override = material
	picture.position = at
	_page_root.add_child(picture)


func _label(text: String, size: int, at: Vector3, parent: Node3D = null) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font_size = size
	label.pixel_size = 0.0008
	label.outline_size = 6
	label.position = at
	(parent if parent != null else _page_root).add_child(label)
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
		var size := (card.mesh as QuadMesh).size
		if absf(local.x) <= size.x * 0.5 and absf(local.y) <= size.y * 0.5:
			return index
	return -1


func _set_hovered(index: int) -> void:
	if index == hovered:
		return
	hovered = index
	for i in range(cards.size()):
		(cards[i].material_override as StandardMaterial3D).albedo_color = COLOR_HOVER if i == hovered else _colors[i]


## Does what card `index` of the current page does (rooms page: 0-3 are the rooms, 4 is Back).
func select(index: int) -> void:
	if index < 0 or index >= _actions.size():
		return
	_actions[index].call()


## Opens the virtual room in `scenario` (a SeeSawSceneBuilder name).
func choose_room(scenario: String) -> void:
	room = scenario
	_open_scene(ROOM_SCENE)


func _open_scene(scene: String) -> void:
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
		var number: int = event.keycode - KEY_1
		var choices := ROOMS.size() if page == "rooms" else MODES.size()
		if number >= 0 and number < choices:
			select(number)
		elif page == "rooms" and (event.keycode == KEY_BACKSPACE or event.keycode == KEY_ESCAPE):
			show_page("home")


## Shows whether the sidecar answers, and in which mode, before a mode is chosen; the answer is kept
## (SeeSawSession) so the chosen mode knows its backend at once.
func _check_backend() -> void:
	var check := SeeSawBackendCheck.new()
	add_child(check)
	check.finished.connect(func(ok: bool, parsed: Dictionary, endpoint: String) -> void:
		check.queue_free()
		if ok:
			SeeSawSession.remember_health(parsed, endpoint)
			var models := PackedStringArray()
			for model: Variant in parsed.get("models", []):
				models.append(SeeSawInfoCard.MODEL_NAMES.get(model, str(model)))
			var mode := str(parsed.get("mode", "?"))
			backend_label.text = "Backend ready: %s · %s · %s  (%s)" % [mode.to_upper(), parsed.get("device", "?"), ", ".join(models), SeeSawInfoCard.host(endpoint)]
			backend_label.modulate = SeeSawInfoCard.COLOR_MOCK if mode == "mock" else SeeSawInfoCard.COLOR_OK
		else:
			backend_label.text = SeeSawBackendCheck.failure_message(backend_endpoint(), fallback_endpoint()) + ": start sidecar/server.py on the PC"
			backend_label.modulate = SeeSawInfoCard.COLOR_ERROR)
	check.start(backend_endpoint(), fallback_endpoint(), 5.0)
