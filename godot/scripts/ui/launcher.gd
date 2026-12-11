class_name SeeSawLauncher
extends Node3D
## Start menu (owner: Yernur): choose the virtual room or the real world; the virtual room then opens a second
## page to pick one of the DemoWorld rooms, each shown with a preview picture. It is the first scene of the SeeSaw
## Quest app and works on the desktop and over Link too. Every mode comes back here: `SeeSawLauncher.open(tree)`
## opens the first page, `SeeSawLauncher.open(tree, "rooms")` the room picker.
##
## Headset: point at a card with the right controller and pull the trigger; B recenters the cards.
## Desktop: click a card, or press its number; Backspace or Esc goes back a page.

signal selected(scene: String)

const PATH := "res://scenes/Launcher.tscn"
const ROOM_SCENE := "res://scenes/UIPreview.tscn"
const BEAM_LENGTH := 2.0 # the controller line when it points at no card
const MODES: Array[Dictionary] = [
	{"title": "Virtual room", "scene": ROOM_SCENE,
		"detail": "Pick one of 4 rooms and probe it: groups painted on its surfaces, comparison lens"},
	{"title": "Real world", "scene": "res://scenes/CameraProbe.tscn",
		"detail": "Probe what the Quest camera sees: groups painted on a window over the camera view, comparison lens"},
]
## The rooms of the second page, in SeeSawSceneBuilder.NAMES order. Previews: scripts/ui/render_room_previews.gd.
const ROOMS: Array[Dictionary] = [
	{"scenario": "test_room", "title": "Test room", "detail": "Simple shapes, clear colors"},
	{"scenario": "living_room", "title": "Living room", "detail": "Sofa, armchairs, shelves, TV"},
	{"scenario": "saloon", "title": "Saloon", "detail": "Wooden bar, chairs, barrels"},
	{"scenario": "street", "title": "Street", "detail": "Outdoor alley, pipes, barriers"},
]
const PREVIEWS := "res://assets/previews/%s.png"
# Sizes and gaps on a 2 cm grid (the menu stands 1.2 m away).
const CARD := Vector2(0.52, 0.24)
const ROOM_CARD := Vector2(0.46, 0.36)
const BACK_CARD := Vector2(0.14, 0.06)
const GAP := 0.04
const PAD := 0.04
const PIXEL := 0.0008
## Refined dark cards with a purple cast; the one accent (dark purple) marks hover as an outline.
const COLOR_BACKGROUND := Color(0.035, 0.035, 0.055)
const COLOR_CARD := Color(0.11, 0.10, 0.17)
const COLOR_PILL := Color(0.09, 0.085, 0.14)
const COLOR_ACCENT := Color(0.47, 0.34, 0.82)
const COLOR_TITLE := Color(0.96, 0.95, 0.99)
const COLOR_BODY := Color(0.74, 0.72, 0.82)
const COLOR_MUTED := Color(0.55, 0.53, 0.63)
const LIFT := 0.01
const LIFT_SECONDS := 0.15
## Rounded rectangle with an optional outline and picture; depth-tested so the controller beam stays in front.
const MENU_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
uniform vec2 size = vec2(0.5, 0.3);
uniform float radius = 0.02;
uniform vec4 fill : source_color = vec4(0.11, 0.10, 0.17, 1.0);
uniform bool outline = false;
uniform vec4 outline_color : source_color = vec4(0.47, 0.34, 0.82, 1.0);
uniform float outline_width = 0.004;
uniform sampler2D picture : source_color, filter_linear_mipmap;
uniform bool has_picture = false;

void fragment() {
	vec2 q = abs((UV - 0.5) * size) - size * 0.5 + radius;
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
	vec4 color = has_picture ? vec4(texture(picture, UV).rgb, 1.0) : fill;
	if (outline && d > -outline_width) {
		color = outline_color;
	}
	ALBEDO = color.rgb;
	ALPHA = color.a * (1.0 - smoothstep(-0.0015, 0.0, d));
}
"""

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
var _rest: Array[Vector3] = []
var _tweens: Array[Tween] = []
var _page_root: Node3D
var hovered := -1
var xr_active := false
var _head: Node3D
var _hand: XRController3D
var _beam: MeshInstance3D
var _dot: MeshInstance3D # where the ray meets a card
var _status: Label3D
## The backend pill under the subtitle: a colored dot (green ready, orange mock, red not reachable) and a line.
var backend_label: Label3D
var _backend_pill: MeshInstance3D
var _backend_dot: MeshInstance3D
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


## How the modes upload the capture: the third line of user://seesaw_backend.txt ("png" or "jpeg"), else JPEG.
## JPEG is the default since the headset run of 11 Dec 2026: press to result 143 ms vs 199 ms for PNG (upload
## 15 vs 61 KB, encode 1 vs 35 ms), and it moves fewer pixels between groups (1–5 %) than a 2-pixel head shift.
static func upload_format() -> String:
	if not FileAccess.file_exists(BACKEND_FILE):
		return "jpeg"
	return upload_format_from(FileAccess.get_file_as_string(BACKEND_FILE))


static func upload_format_from(text: String) -> String:
	var lines := text.strip_edges().split("\n")
	return "png" if lines.size() > 2 and lines[2].strip_edges() == "png" else "jpeg"


## Returns to the start menu from any mode: page "home" (virtual room / real world) or "rooms" (the room picker).
static func open(tree: SceneTree, to_page := "home") -> void:
	_next_page = to_page
	tree.change_scene_to_file.call_deferred(PATH)


func _ready() -> void:
	SeeSawLabLog.ensure(get_tree()) # lab session log for the whole run (docs/lab-session.md)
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
		attach_pointer(_hand)
	else:
		var camera := Camera3D.new()
		camera.position = Vector3(0, 1.6, 0)
		origin.add_child(camera)
		_head = camera
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = COLOR_BACKGROUND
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
	_status = _label("", 26, Vector3.ZERO, _menu, COLOR_MUTED)
	_status.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_backend_pill = _rounded(Vector2(0.4, 0.04), 0.02, COLOR_PILL)
	_menu.add_child(_backend_pill)
	_backend_dot = _rounded(Vector2(0.012, 0.012), 0.006, COLOR_MUTED)
	_backend_dot.position = Vector3(0, 0, 0.001)
	(_backend_dot.material_override as ShaderMaterial).render_priority = 1 # sorted by priority, not by distance
	_backend_pill.add_child(_backend_dot)
	backend_label = _label("Checking the backend…", 26, Vector3(0, 0, 0.002), _backend_pill, COLOR_BODY)
	backend_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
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
	for tween in _tweens:
		if tween != null:
			tween.kill()
	cards.clear()
	_actions.clear()
	_rest.clear()
	_tweens.clear()
	hovered = -1
	var top: float # the top edge of the cards
	var bottom: float
	if page == "home":
		top = CARD.y * 0.5
		for index in range(MODES.size()):
			var mode: Dictionary = MODES[index]
			var action: Callable = show_page.bind("rooms") if mode.scene == ROOM_SCENE else _open_scene.bind(mode.scene)
			var card := _add_card(Vector3((index - 0.5) * (CARD.x + GAP), 0, 0), CARD, action)
			var left := -CARD.x * 0.5 + PAD
			var title := _label(mode.title, 40, Vector3(left, CARD.y * 0.5 - PAD, 0.002), card, COLOR_TITLE)
			title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			title.vertical_alignment = VERTICAL_ALIGNMENT_TOP
			var body := _label(mode.detail, 26, Vector3(left, CARD.y * 0.5 - PAD - 0.06, 0.002), card, COLOR_BODY)
			body.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			body.vertical_alignment = VERTICAL_ALIGNMENT_TOP
			body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			body.width = (CARD.x - 2.0 * PAD) / PIXEL
			body.line_spacing = 6.0
		var heading := _label("SeeSaw", 56, Vector3(0, top + 0.16, 0), null, COLOR_TITLE)
		heading.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		var subtitle := _label("See how vision transformers group a scene", 26, Vector3(0, top + 0.12, 0), null, COLOR_BODY)
		subtitle.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		bottom = -CARD.y * 0.5 - 0.06
	else:
		top = ROOM_CARD.y + GAP * 0.5
		for index in range(ROOMS.size()):
			var info: Dictionary = ROOMS[index]
			var at := Vector3((index % 2 - 0.5) * (ROOM_CARD.x + GAP), (0.5 - index / 2) * (ROOM_CARD.y + GAP), 0)
			var card := _add_card(at, ROOM_CARD, choose_room.bind(info.scenario))
			var inner := ROOM_CARD.x - 2.0 * 0.02
			var picture_height := inner * 9.0 / 16.0
			_add_preview(info.scenario, Vector2(inner, picture_height), Vector3(0, ROOM_CARD.y * 0.5 - 0.02 - picture_height * 0.5, 0.001), card)
			var left := -ROOM_CARD.x * 0.5 + 0.02
			var name_top := ROOM_CARD.y * 0.5 - 0.02 - picture_height - 0.014
			var name_label := _label(info.title, 34, Vector3(left, name_top, 0.002), card, COLOR_TITLE)
			name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			name_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
			var detail := _label(info.detail, 26, Vector3(left, name_top - 0.036, 0.002), card, COLOR_BODY)
			detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			detail.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		var heading := _label("Choose a room", 44, Vector3(0, top + 0.12, 0), null, COLOR_TITLE)
		heading.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		# Back to the first page: a small pill at the top left, level with the title.
		var back := _add_card(Vector3(-ROOM_CARD.x - GAP * 0.5 + BACK_CARD.x * 0.5, top + 0.12 + BACK_CARD.y * 0.5, 0), BACK_CARD, show_page.bind("home"), BACK_CARD.y * 0.5)
		_label("Back", 26, Vector3(0, 0, 0.002), back, COLOR_TITLE)
		bottom = -top - 0.04
	_status.position = Vector3(0, bottom, 0)
	_status.text = _hint()
	# The backend pill sits under the subtitle (home) or the title (rooms), above the cards.
	_backend_pill.position = Vector3(0, top + 0.06, -0.001)
	_fit_backend_pill.call_deferred()


func _hint() -> String:
	if page == "rooms":
		return "Point with the right controller and pull the trigger · B recenters" if xr_active else "Click a room or press 1–4 · Backspace goes back"
	return "Point with the right controller and pull the trigger · B recenters" if xr_active else "Click a card or press 1 or 2"


func _add_card(at: Vector3, size: Vector2, action: Callable, corner := 0.02) -> MeshInstance3D:
	var card := _rounded(size, corner, COLOR_CARD)
	card.position = at
	_page_root.add_child(card)
	cards.append(card)
	_actions.append(action)
	_rest.append(at)
	_tweens.append(null)
	return card


## A rounded quad drawn with MENU_SHADER.
static func _rounded(size: Vector2, corner: float, color: Color) -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = size
	var mesh := MeshInstance3D.new()
	mesh.mesh = quad
	var shader := Shader.new()
	shader.code = MENU_SHADER
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("size", size)
	material.set_shader_parameter("radius", corner)
	material.set_shader_parameter("fill", color)
	material.set_shader_parameter("outline", false)
	material.set_shader_parameter("outline_color", COLOR_ACCENT)
	mesh.material_override = material
	return mesh


## The room's preview picture, 16:9 with rounded corners, or a placeholder when it has not been rendered.
func _add_preview(scenario: String, size: Vector2, at: Vector3, card: Node3D) -> void:
	var picture := _rounded(size, 0.012, Color(0.06, 0.06, 0.09))
	var material := picture.material_override as ShaderMaterial
	material.render_priority = 1
	var path := PREVIEWS % scenario
	if ResourceLoader.exists(path):
		material.set_shader_parameter("picture", load(path))
		material.set_shader_parameter("has_picture", true)
	else:
		_label("no preview", 26, at + Vector3(0, 0, 0.001), card, COLOR_MUTED)
	picture.position = at
	card.add_child(picture)


func _label(text: String, size: int, at: Vector3, parent: Node3D = null, color := COLOR_BODY) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font_size = size
	label.pixel_size = PIXEL
	label.outline_size = 0
	label.modulate = color
	label.render_priority = 2
	label.position = at
	(parent if parent != null else _page_root).add_child(label)
	return label


## Sizes the backend pill to its line: dot, gap, text, with even padding.
func _fit_backend_pill() -> void:
	var text_width := backend_label.get_aabb().size.x
	var size := Vector2(snappedf(text_width + 0.07, 0.02), 0.04)
	(_backend_pill.mesh as QuadMesh).size = size
	(_backend_pill.material_override as ShaderMaterial).set_shader_parameter("size", size)
	_backend_dot.position = Vector3(-size.x * 0.5 + 0.025, 0, 0.001)
	backend_label.position = Vector3(-size.x * 0.5 + 0.045, 0, 0.002)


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
## The controller ray: a line hanging from `hand` along its -Z (so it stays on the controller, whose pose the
## headset updates just before drawing) and a dot where it meets a card.
func attach_pointer(hand: Node3D) -> void:
	_beam = MeshInstance3D.new()
	var beam := BoxMesh.new()
	beam.size = Vector3(0.004, 0.004, BEAM_LENGTH)
	_beam.mesh = beam
	_beam.position = Vector3(0, 0, -BEAM_LENGTH * 0.5)
	_beam.material_override = _unshaded(Color(0.9, 0.95, 1.0))
	hand.add_child(_beam)
	_dot = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.007
	sphere.height = 0.014
	_dot.mesh = sphere
	_dot.material_override = _unshaded(Color(1, 1, 1))
	_dot.top_level = true
	_dot.visible = false
	add_child(_dot)


## Hovers the card the ray points at; the line stops at that card with the dot on it, or runs BEAM_LENGTH.
func point_with(origin: Vector3, direction: Vector3) -> void:
	var hit := _ray_hit(origin, direction)
	_set_hovered(hit.get("index", -1))
	if _beam == null:
		return
	var length: float = hit.get("distance", BEAM_LENGTH)
	_beam.scale.z = length / BEAM_LENGTH
	_beam.position.z = -length * 0.5
	_dot.visible = not hit.is_empty()
	if _dot.visible:
		var card := cards[hit.index]
		_dot.global_position = hit.point + card.global_basis.z * 0.003 # just in front of the card


func pointer_beam() -> MeshInstance3D:
	return _beam


func pointer_dot() -> MeshInstance3D:
	return _dot


func card_at(origin: Vector3, direction: Vector3) -> int:
	return _ray_hit(origin, direction).get("index", -1)


## The card a ray hits: {index, point, distance}, or {}.
func _ray_hit(origin: Vector3, direction: Vector3) -> Dictionary:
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
			return {"index": index, "point": origin + direction * distance, "distance": distance * direction.length()}
	return {}


func _set_hovered(index: int) -> void:
	if index == hovered:
		return
	hovered = index
	for i in range(cards.size()):
		var on := i == hovered
		(cards[i].material_override as ShaderMaterial).set_shader_parameter("outline", on)
		if _tweens[i] != null:
			_tweens[i].kill()
		var tween := create_tween().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
		tween.tween_property(cards[i], "position:z", _rest[i].z + (LIFT if on else 0.0), LIFT_SECONDS)
		_tweens[i] = tween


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
		point_with(_hand.global_position, -_hand.global_basis.z)
	_beam.visible = _hand.get_has_tracking_data()
	_dot.visible = _dot.visible and _beam.visible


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
## (SeeSawSession) so the chosen mode knows its backend at once. Coming back from a mode, a recent answer shows
## at once while the check runs again.
func _check_backend() -> void:
	var recent := SeeSawSession.fresh_health()
	if not recent.is_empty():
		show_backend(true, recent.parsed, recent.endpoint)
	var check := SeeSawBackendCheck.new()
	add_child(check)
	check.finished.connect(func(ok: bool, parsed: Dictionary, endpoint: String) -> void:
		check.queue_free()
		if ok:
			SeeSawSession.remember_health(parsed, endpoint)
		show_backend(ok, parsed, endpoint))
	check.start(backend_endpoint(), fallback_endpoint(), 5.0)


## The pill's line: "Backend ready · cuda · DINO v1, DINOv2" (orange dot and "(mock)" for the mock), or the
## addresses tried, with a red dot.
func show_backend(ok: bool, parsed: Dictionary, _endpoint: String) -> void:
	var dot := SeeSawInfoCard.COLOR_ERROR
	if ok:
		var models := PackedStringArray()
		for model: Variant in parsed.get("models", []):
			models.append(SeeSawInfoCard.MODEL_NAMES.get(model, str(model)))
		var mock := str(parsed.get("mode", "")) == "mock"
		backend_label.text = "Backend ready%s · %s · %s" % [" (mock)" if mock else "", parsed.get("device", "?"), ", ".join(models)]
		dot = SeeSawInfoCard.COLOR_MOCK if mock else SeeSawInfoCard.COLOR_OK
	else:
		backend_label.text = SeeSawBackendCheck.failure_message(backend_endpoint(), fallback_endpoint())
	(_backend_dot.material_override as ShaderMaterial).set_shader_parameter("fill", dot)
	_fit_backend_pill.call_deferred()
