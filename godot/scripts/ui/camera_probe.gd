class_name SeeSawCameraProbe
extends Node3D
## Y5 / CAM stage 1, "Real world" mode (owner: Yernur). Reads a frame from the Quest 3 passthrough camera,
## crops its centre square to 224 x 224, sends it to the unchanged /probe API and paints the returned groups
## and attention back onto that same frame (plan p.12, CAM row p.11). No room geometry: painting the real
## room (stage 2) is future work.
##
## One panel, three states: LIVE (the square that will be sent), PROBING (that frame, frozen, while the model
## runs), RESULT (the frame with its 8 groups painted on it, brighter = more attention, plus a bar per group).
##
## The camera image exists only for an app running on the headset, so this is the "Real world" mode of the
## SeeSaw Quest app (docs/camera-probe.md). Without a camera (desktop, Link) it uses a TEST IMAGE, labeled as
## such, so the loop can still be checked.
##
## Headset: right trigger probes, A live / result, B recentres, right thumbstick up/down paint strength,
## X next camera, left trigger flips the image, left menu button returns to the start menu.
## Desktop: Space or click probes, Tab live / result, Up/Down paint strength, N next camera, V flip,
## C recentre, M start menu.

signal view_changed(view: String)

const ProbeClient = preload("res://scripts/network/probe_client.gd")
const MODEL_A := "dino_vits16"
const SIZE := 224
const MIN_BRIGHTNESS := 0.3 # same floor as the overlay's attention brightness
const TEST_IMAGE := "../sidecar/fixtures/images/image1.png"
const MAX_FEED_WIDTH := 1280
const PANEL := 0.5
const BAR_WIDTH := 0.03
const BAR_HEIGHT := 0.3
const LIVE := "live"
const PROBING := "probing"
const RESULT := "result"

const CROP_SHADER := """
shader_type canvas_item;
// 0: RGB image (camera or test image), 1: separate Y and CbCr planes.
uniform int mode = 0;
uniform sampler2D rgb_tex : filter_linear;
uniform sampler2D y_tex : filter_linear;
uniform sampler2D cbcr_tex : filter_linear;
// Centre square of the frame: uv offset (xy) and scale (zw).
uniform vec4 crop = vec4(0.0, 0.0, 1.0, 1.0);
uniform bool flip_y = false;
// CameraFeed.feed_transform, applied to the cropped uv.
uniform vec2 xform_x = vec2(1.0, 0.0);
uniform vec2 xform_y = vec2(0.0, 1.0);
uniform vec2 xform_origin = vec2(0.0, 0.0);

void fragment() {
	vec2 uv = crop.xy + UV * crop.zw;
	if (flip_y) {
		uv.y = 1.0 - uv.y;
	}
	uv = xform_x * uv.x + xform_y * uv.y + xform_origin;
	vec3 color;
	if (mode == 1) {
		float y = texture(y_tex, uv).r;
		vec2 cbcr = texture(cbcr_tex, uv).rg - vec2(0.5);
		color = vec3(y + 1.402 * cbcr.y, y - 0.344136 * cbcr.x - 0.714136 * cbcr.y, y + 1.772 * cbcr.x);
	} else {
		color = texture(rgb_tex, uv).rgb;
	}
	COLOR = vec4(clamp(color, 0.0, 1.0), 1.0);
}
"""

# The main panel: the live square, or the probed frame with the groups painted over it.
const PANEL_SHADER := """
shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;
uniform sampler2D live_tex : source_color, filter_linear;
uniform sampler2D frame_tex : source_color, filter_linear;
uniform sampler2D groups_tex : source_color, filter_nearest;
uniform bool show_result = false;
uniform bool has_groups = false;
uniform float strength : hint_range(0.0, 1.0) = 0.6;

void fragment() {
	if (!show_result) {
		ALBEDO = texture(live_tex, UV).rgb;
	} else {
		vec3 frame = texture(frame_tex, UV).rgb;
		ALBEDO = has_groups ? mix(frame, texture(groups_tex, UV).rgb, strength) : frame * 0.6;
	}
}
"""

## Sidecar endpoint. Empty: SEESAW_ENDPOINT on the desktop, else http://127.0.0.1:8765/probe, which on the
## Quest reaches the PC through `adb reverse tcp:8765 tcp:8765`. Over Wi-Fi put the PC's address here.
@export var endpoint := ""

var client
var hud: SeeSawLatencyHUD
var source_name := ""
var source_ready := false
var view := LIVE
var strength := 0.6
var last_input: Image
var last_groups: Image
var last_attention: Array = []
var xr_active := false
var _feed: CameraFeed
var _feed_index := -1
var _flip := false
var _crop_material: ShaderMaterial
var _crop_viewport: SubViewport
var _panel_material: ShaderMaterial
var _head: Node3D
var _board: Node3D
var _title: Label3D
var _help: Label3D
var _source_label: Label3D
var _bars: Array[MeshInstance3D] = []
var _right: XRController3D
var _probe_started_usec := 0


func _ready() -> void:
	_setup_xr()
	_build_crop_viewport()
	_build_board()
	client = ProbeClient.new()
	client.allow_mock = true # the HUD labels mock results as MOCK
	var override := OS.get_environment("SEESAW_ENDPOINT")
	if not override.is_empty():
		client.endpoint = override
	elif not endpoint.is_empty():
		client.endpoint = endpoint
	add_child(client)
	client.result_ready.connect(_on_result)
	client.state_changed.connect(_on_state)
	# The HUD sits on the board, right of the panel under the bars, so it never covers the image.
	hud = load("res://scenes/LatencyHUD.tscn").instantiate()
	_board.add_child(hud)
	hud.position = Vector3(PANEL * 0.5 + 0.03, -PANEL * 0.5 + 0.08, 0)
	hud.scale = Vector3.ONE * 1.2
	hud.bind_client(client)
	hud.set_model_ids(MODEL_A, "")
	_set_view(LIVE)
	recenter.call_deferred()
	if OS.has_feature("android"):
		get_tree().on_request_permissions_result.connect(_on_permission)
		# Requests every dangerous permission in the manifest: CAMERA and horizonos HEADSET_CAMERA.
		# It returns false while any of them is denied (the plugin's eye tracking too), and an already
		# granted camera sends no result, so check the camera permissions themselves.
		var granted := OS.get_granted_permissions()
		var camera_granted := "android.permission.CAMERA" in granted and "horizonos.permission.HEADSET_CAMERA" in granted
		if OS.request_permissions() or camera_granted:
			_start_camera()
		else:
			_set_source_text("Waiting for camera permission: answer the prompt in the headset")
	else:
		_start_camera()


func _setup_xr() -> void:
	var origin := XROrigin3D.new()
	add_child(origin)
	var xr := XRServer.find_interface("OpenXR")
	xr_active = xr != null and xr.is_initialized()
	if xr_active:
		get_viewport().use_xr = true
		var camera := XRCamera3D.new()
		origin.add_child(camera)
		_head = camera
		# Passthrough around the panel, so the room stays visible.
		if XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND in xr.get_supported_environment_blend_modes():
			get_viewport().transparent_bg = true
			xr.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND
		for side: String in ["left", "right"]:
			var hand := XRController3D.new()
			hand.name = side.capitalize() + "Hand"
			hand.tracker = side + "_hand"
			hand.pose = "aim"
			origin.add_child(hand)
			hand.button_pressed.connect(_on_button.bind(side))
			if side == "right":
				_right = hand
	else:
		var camera := Camera3D.new()
		camera.position = Vector3(0, 1.6, 0)
		origin.add_child(camera)
		_head = camera
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0, 0, 0, 0) if get_viewport().transparent_bg else Color(0.05, 0.06, 0.08)
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)


## A 224 x 224 2D viewport that draws the centre square of the camera frame: the exact pixels sent.
func _build_crop_viewport() -> void:
	_crop_viewport = SubViewport.new()
	_crop_viewport.size = Vector2i(SIZE, SIZE)
	_crop_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_crop_viewport.disable_3d = true
	add_child(_crop_viewport)
	var shader := Shader.new()
	shader.code = CROP_SHADER
	_crop_material = ShaderMaterial.new()
	_crop_material.shader = shader
	var rect := ColorRect.new()
	rect.size = Vector2(SIZE, SIZE)
	rect.material = _crop_material
	_crop_viewport.add_child(rect)


func _build_board() -> void:
	_board = Node3D.new()
	add_child(_board)
	var shader := Shader.new()
	shader.code = PANEL_SHADER
	_panel_material = ShaderMaterial.new()
	_panel_material.shader = shader
	_panel_material.set_shader_parameter("live_tex", _crop_viewport.get_texture())
	_panel_material.set_shader_parameter("strength", strength)
	var quad := QuadMesh.new()
	quad.size = Vector2(PANEL, PANEL)
	var panel := MeshInstance3D.new()
	panel.mesh = quad
	panel.material_override = _panel_material
	_board.add_child(panel)
	var frame := MeshInstance3D.new()
	var border := QuadMesh.new()
	border.size = Vector2(PANEL + 0.012, PANEL + 0.012)
	frame.mesh = border
	frame.material_override = _unshaded(Color(0.9, 0.92, 0.95))
	frame.position = Vector3(0, 0, -0.002)
	_board.add_child(frame)
	_title = _label(36, Vector3(-PANEL * 0.5, PANEL * 0.5 + 0.015, 0), VERTICAL_ALIGNMENT_BOTTOM)
	_title.width = (PANEL + 0.4) / _title.pixel_size
	_help = _label(24, Vector3(-PANEL * 0.5, -PANEL * 0.5 - 0.015, 0), VERTICAL_ALIGNMENT_TOP)
	_source_label = _label(20, Vector3(-PANEL * 0.5, -PANEL * 0.5 - 0.1, 0), VERTICAL_ALIGNMENT_TOP)
	_source_label.modulate = Color(0.75, 0.78, 0.85)
	# Attention per group: one bar per group in its paint color, to the right of the panel.
	var legend := _label(20, Vector3(PANEL * 0.5 + 0.03, PANEL * 0.5 - 0.07 - BAR_HEIGHT, 0), VERTICAL_ALIGNMENT_TOP)
	legend.text = "attention per group"
	legend.width = 0.3 / legend.pixel_size
	for group in range(SeeSawOverlay.GROUPS):
		var bar := MeshInstance3D.new()
		var box := QuadMesh.new()
		box.size = Vector2(BAR_WIDTH, 1.0)
		bar.mesh = box
		bar.material_override = _unshaded(SeeSawOverlay.PALETTE[group])
		bar.visible = false
		_board.add_child(bar)
		_bars.append(bar)
	_set_source_text("Starting camera")


func _label(size: int, at: Vector3, vertical: VerticalAlignment) -> Label3D:
	var label := Label3D.new()
	label.font_size = size
	label.pixel_size = 0.0007
	label.outline_size = 6
	label.position = at
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.vertical_alignment = vertical
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.width = PANEL / label.pixel_size
	_board.add_child(label)
	return label


static func _unshaded(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	return material


## Puts the panel 0.8 m in front of the head, level, at eye height.
func recenter() -> void:
	var forward := -_head.global_basis.z
	forward.y = 0.0
	forward = forward.normalized() if forward.length() > 0.01 else Vector3.FORWARD
	_board.global_transform = Transform3D(Basis.looking_at(forward, Vector3.UP), _head.global_position + forward * 0.8) # +Z (the panel's front) faces the user


func _set_view(value: String) -> void:
	view = value
	_panel_material.set_shader_parameter("show_result", view != LIVE)
	_panel_material.set_shader_parameter("has_groups", view == RESULT)
	match view:
		LIVE:
			_title.text = "LIVE  this square is what gets probed"
			_title.modulate = Color(0.9, 0.95, 1.0)
		PROBING:
			_title.text = "PROBING  %.1f s" % ((Time.get_ticks_usec() - _probe_started_usec) / 1000000.0)
			_title.modulate = Color(1.0, 0.85, 0.35)
		RESULT:
			_title.text = "RESULT  8 groups, brighter = more attention"
			_title.modulate = Color(0.55, 0.95, 0.6)
	for bar in _bars:
		bar.visible = view == RESULT
	var keys := "trigger" if xr_active else "Space"
	var toggle := "A" if xr_active else "Tab"
	var stick := "thumbstick" if xr_active else "Up/Down"
	if view == RESULT:
		_help.text = "%s: probe again   %s: back to live   %s: paint strength %d%%" % [keys, toggle, stick, roundi(strength * 100)]
	elif view == PROBING:
		_help.text = "The model is grouping this frame"
	else:
		_help.text = "%s: probe" % keys + ("   %s: last result" % toggle if last_groups != null else "")
	view_changed.emit(view)


func _on_permission(permission: String, granted: bool) -> void:
	if "CAMERA" not in permission:
		return
	if granted:
		_start_camera()
	else:
		_set_source_text("Camera permission denied: allow it in Settings > Apps > SeeSaw > Permissions, then restart")


func _start_camera() -> void:
	if not CameraServer.camera_feeds_updated.is_connected(_on_feeds_updated):
		CameraServer.camera_feeds_updated.connect(_on_feeds_updated)
	CameraServer.monitoring_feeds = true
	_on_feeds_updated()
	# Feeds can arrive late; without one after 3 s, the desktop falls back to the test image.
	get_tree().create_timer(3.0).timeout.connect(func() -> void:
		if not source_ready:
			_use_test_image())


func _on_feeds_updated() -> void:
	if _feed == null and CameraServer.get_feed_count() > 0:
		next_camera()


## Switches to the next camera feed (the Quest exposes the left and right passthrough cameras).
func next_camera() -> void:
	var feeds := CameraServer.feeds()
	if feeds.is_empty():
		return
	if _feed != null:
		_feed.feed_is_active = false
		if _feed.frame_changed.is_connected(_configure_feed):
			_feed.frame_changed.disconnect(_configure_feed)
	_feed_index = (_feed_index + 1) % feeds.size()
	_feed = feeds[_feed_index]
	source_ready = false
	var format := _pick_format(_feed.formats)
	if format >= 0:
		_feed.set_format(format, {})
	_feed.frame_changed.connect(_configure_feed, CONNECT_ONE_SHOT)
	_feed.feed_is_active = true
	_set_source_text("Opening camera %d/%d: %s" % [_feed_index + 1, feeds.size(), _feed.get_name()])


## The largest format up to MAX_FEED_WIDTH wide; -1 lets the feed keep its default.
static func _pick_format(formats: Array) -> int:
	var best := -1
	var best_pixels := 0
	for index in range(formats.size()):
		var format: Dictionary = formats[index]
		var width := int(format.get("width", 0))
		var pixels := width * int(format.get("height", 0))
		if width <= MAX_FEED_WIDTH and pixels > best_pixels:
			best = index
			best_pixels = pixels
	return best


## Centre square of a width x height frame, as uv offset (xy) and scale (zw).
static func centre_crop(width: float, height: float) -> Vector4:
	if width <= 0.0 or height <= 0.0:
		return Vector4(0, 0, 1, 1)
	if width > height:
		var scale := height / width
		return Vector4((1.0 - scale) * 0.5, 0.0, scale, 1.0)
	var scale := width / height
	return Vector4(0.0, (1.0 - scale) * 0.5, 1.0, scale)


## Runs on the feed's first frame, when its data type and size are known.
func _configure_feed() -> void:
	var id := _feed.get_id()
	var datatype := _feed.get_datatype()
	if datatype == CameraFeed.FEED_RGB:
		_crop_material.set_shader_parameter("mode", 0)
		_crop_material.set_shader_parameter("rgb_tex", _camera_texture(id, CameraServer.FEED_RGBA_IMAGE))
	elif datatype == CameraFeed.FEED_YCBCR_SEP:
		_crop_material.set_shader_parameter("mode", 1)
		_crop_material.set_shader_parameter("y_tex", _camera_texture(id, CameraServer.FEED_Y_IMAGE))
		_crop_material.set_shader_parameter("cbcr_tex", _camera_texture(id, CameraServer.FEED_CBCR_IMAGE))
	else:
		_set_source_text("Camera %s: unsupported image type %d, press X / N for the next camera" % [_feed.get_name(), datatype])
		return
	var size := _feed_size()
	var xform := _feed.feed_transform
	_crop_material.set_shader_parameter("crop", centre_crop(size.x, size.y))
	_crop_material.set_shader_parameter("xform_x", xform.x)
	_crop_material.set_shader_parameter("xform_y", xform.y)
	_crop_material.set_shader_parameter("xform_origin", xform.origin)
	source_name = "camera %s" % _feed.get_name()
	source_ready = true
	_set_source_text("Camera %d: %s, %d x %d, %s" % [_feed_index + 1, _feed.get_name(), size.x, size.y, "RGB" if datatype == CameraFeed.FEED_RGB else "YCbCr"])


func _feed_size() -> Vector2i:
	var formats := _feed.formats
	var format := _pick_format(formats)
	if format >= 0:
		return Vector2i(int(formats[format].get("width", 0)), int(formats[format].get("height", 0)))
	var texture := _camera_texture(_feed.get_id(), CameraServer.FEED_Y_IMAGE if _feed.get_datatype() == CameraFeed.FEED_YCBCR_SEP else CameraServer.FEED_RGBA_IMAGE)
	return Vector2i(texture.get_width(), texture.get_height())


static func _camera_texture(feed_id: int, which: CameraServer.FeedImage) -> CameraTexture:
	var texture := CameraTexture.new()
	texture.camera_feed_id = feed_id
	texture.which_feed = which
	return texture


## No camera (desktop, Link, or none found): a fixture photo, clearly labeled, so the loop can be checked.
func _use_test_image() -> void:
	if OS.has_feature("android"):
		_set_source_text("No camera feed found: needs a Quest 3/3S with Horizon OS v74+ and the camera permission")
		return
	var image := Image.load_from_file(ProjectSettings.globalize_path("res://").path_join(TEST_IMAGE))
	if image == null or image.is_empty():
		_set_source_text("No camera and no test image")
		return
	_crop_material.set_shader_parameter("mode", 0)
	_crop_material.set_shader_parameter("rgb_tex", ImageTexture.create_from_image(image))
	_crop_material.set_shader_parameter("crop", centre_crop(image.get_width(), image.get_height()))
	source_name = "TEST IMAGE"
	source_ready = true
	_set_source_text("TEST IMAGE, not a camera: this computer has no camera. The Quest camera works only in the SeeSaw app installed on the headset.")


func _set_source_text(text: String) -> void:
	_source_label.text = text + "\nBackend " + (client.endpoint if client != null else "")


## Captures the centre square as it is drawn now and sends it. Returns false if nothing was sent.
func probe() -> bool:
	if not source_ready or client.state != "idle":
		if not source_ready:
			hud.set_status("error", "Error: no camera image yet")
		return false
	await RenderingServer.frame_post_draw
	var image := _crop_viewport.get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	var models: Array[String] = [MODEL_A]
	var id: String = client.submit(image.save_png_to_buffer(), {"captured_usec": Time.get_ticks_usec(), "source": source_name}, models)
	if id.is_empty():
		hud.set_status("error", "Error: the client refused the probe")
		return false
	last_input = image
	_panel_material.set_shader_parameter("frame_tex", ImageTexture.create_from_image(image))
	_probe_started_usec = Time.get_ticks_usec()
	_set_view(PROBING)
	return true


func _on_result(probe_id: String, response: Dictionary, _context: Dictionary) -> void:
	var result: Dictionary = response.results[0]
	last_attention = result.attention_norm
	last_groups = colorize(result.labels, last_attention)
	_panel_material.set_shader_parameter("groups_tex", ImageTexture.create_from_image(last_groups))
	for group in range(_bars.size()):
		var height := maxf(0.005, BAR_HEIGHT * clampf(float(last_attention[group]), 0.0, 1.0))
		_bars[group].scale = Vector3(1, height, 1)
		var baseline := PANEL * 0.5 - 0.06 - BAR_HEIGHT
		_bars[group].position = Vector3(PANEL * 0.5 + 0.03 + BAR_WIDTH * 0.5 + group * (BAR_WIDTH + 0.006), baseline + height * 0.5, 0)
	client.acknowledge(probe_id, true) # shown on the panel = applied
	_set_view(RESULT)


## A probe that ends without a result: back to live, the HUD says why.
func _on_state(state: String, _detail: String) -> void:
	if state == "idle" and view == PROBING:
		_set_view(LIVE)


## Group colors from the overlay palette, darker where the group's attention is lower.
static func colorize(labels: Image, attention_norm: Array) -> Image:
	var lut := PackedByteArray()
	for group in range(SeeSawOverlay.GROUPS):
		var weight := lerpf(MIN_BRIGHTNESS, 1.0, clampf(float(attention_norm[group]), 0.0, 1.0))
		var color: Color = SeeSawOverlay.PALETTE[group] * weight
		lut.append_array([color.r8, color.g8, color.b8])
	var groups := labels.get_data()
	var rgb := PackedByteArray()
	rgb.resize(groups.size() * 3)
	for i in range(groups.size()):
		var g := mini(groups[i], SeeSawOverlay.GROUPS - 1) * 3
		rgb[i * 3] = lut[g]
		rgb[i * 3 + 1] = lut[g + 1]
		rgb[i * 3 + 2] = lut[g + 2]
	return Image.create_from_data(labels.get_width(), labels.get_height(), false, Image.FORMAT_RGB8, rgb)


func toggle_view() -> void:
	if view == RESULT:
		_set_view(LIVE)
	elif view == LIVE and last_groups != null:
		_set_view(RESULT)


func set_strength(value: float) -> void:
	strength = clampf(value, 0.0, 1.0)
	_panel_material.set_shader_parameter("strength", strength)
	if view == RESULT:
		_set_view(RESULT)


func _process(delta: float) -> void:
	if view == PROBING:
		_title.text = "PROBING  %.1f s" % ((Time.get_ticks_usec() - _probe_started_usec) / 1000000.0)
	if is_instance_valid(_right) and _right.get_has_tracking_data() and view == RESULT:
		var stick := _right.get_vector2("primary").y
		if absf(stick) > 0.3:
			set_strength(strength + stick * delta)


func _on_button(action: String, side: String) -> void:
	if side == "right":
		match action:
			"trigger_click":
				probe()
			"ax_button":
				toggle_view()
			"by_button":
				recenter()
	else:
		match action:
			"trigger_click":
				_toggle_flip()
			"ax_button":
				next_camera()
			"menu_button":
				SeeSawLauncher.open(get_tree())


func _toggle_flip() -> void:
	_flip = not _flip
	_crop_material.set_shader_parameter("flip_y", _flip)


func _unhandled_input(event: InputEvent) -> void:
	if xr_active:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		probe()
	elif event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_UP:
				set_strength(strength + 0.1)
			KEY_DOWN:
				set_strength(strength - 0.1)
		if event.echo:
			return
		match event.keycode:
			KEY_SPACE:
				probe()
			KEY_TAB:
				toggle_view()
			KEY_N:
				next_camera()
			KEY_C:
				recenter()
			KEY_V:
				_toggle_flip()
			KEY_M:
				SeeSawLauncher.open(get_tree())


## Leaving for another mode: turn passthrough off again, so a virtual scene is not drawn over the room.
func _exit_tree() -> void:
	if _feed != null:
		_feed.feed_is_active = false
	if xr_active:
		get_viewport().transparent_bg = false
		XRServer.find_interface("OpenXR").environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_OPAQUE
