class_name SeeSawCameraProbe
extends Node3D
## Y5 / CAM stage 1, "Real world" mode (owner: Yernur). Probes what the Quest 3/3S passthrough camera sees and
## paints the model's groups back over the real room (plan p.12, CAM row p.11).
##
## A transparent WINDOW follows the head. It is placed and sized from the passthrough camera's own calibration
## (lens intrinsics and its pose on the headset), so what is inside the window is exactly what the camera sees,
## seen through passthrough at full quality. Probing sends that view (the camera frame, centre square, 224 x 224)
## to the unchanged /probe API with model A (DINO v1) and model B (DINOv2). The result is painted into a copy of
## the window that stays where the capture was taken, so the groups stay on the objects they belong to
## (B switches it to follow the head instead). A LENS on the result, aimed with the right controller, shows model
## B inside and model A outside (as the lens in the virtual room), B's colors aligned to A's.
##
## The window is a flat plane at WINDOW_DISTANCE: things at about that distance line up exactly, nearer or farther
## ones shift by the few centimetres between the camera and the eye. Painting the room's own surfaces needs the room
## mesh (stage 2, future work).
##
## Groups: "auto" by default (the sidecar picks 2..8 per view); left thumbstick left/right (desktop: G) steps
## through auto, 2..8.
##
## Headset: right trigger probes, A shows / hides the result, B result pinned / follows head, right thumbstick
## up/down paint strength and left/right lens size, right grip lens on/off. X shows the camera image in the window
## (to check alignment; left thumbstick then nudges it), Y switches left/right camera, left trigger flips the image,
## left thumbstick click shows / hides help (controller labels, camera and backend details, latency HUD), left menu
## button returns to the start menu.
## Desktop: Space or click probes, Tab show/hide result, Up/Down paint strength, L lens, K camera image, N camera,
## V flip, F pinned/follow, G groups, H help, M start menu.

signal view_changed(view: String)

const ProbeClient = preload("res://scripts/network/probe_client.gd")
const MODEL_A := "dino_vits16"
const MODEL_B := "dinov2_vits14"
const MODEL_NAMES := {"dino_vits16": "DINO v1", "dinov2_vits14": "DINOv2"}
const SIZE := 224
const SUPERSAMPLE := 4 # the crop is drawn at 896 x 896 and downsampled on the CPU: no aliasing
const MIN_BRIGHTNESS := 0.3 # same floor as the overlay's attention brightness
const TEST_IMAGE := "../sidecar/fixtures/images/image1.png"
const MAX_FEED_WIDTH := 1280
const WINDOW_DISTANCE := 1.5 # metres in front of the camera
const BAR_WIDTH := 0.016
const BAR_HEIGHT := 0.085
const SETTINGS := "user://seesaw_camera.cfg"
const BOUNDARY := "OpenXRMetaBoundaryVisibilityExtension"
const GROUP_CHOICES: Array = ["auto", 2, 3, 4, 5, 6, 7, 8]
const LIVE := "live"
const CARD_SIZE := Vector2(0.64, 0.22)
const CARD_PAD := 0.03
const CARD_DISTANCE := 0.85
const CARD_DROP := -0.33
const BAR_BASELINE := -0.17
const CARD_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;
uniform vec2 size = vec2(0.64, 0.22);
uniform float radius = 0.025;
uniform vec4 color : source_color = vec4(0.05, 0.06, 0.09, 0.78);

void fragment() {
	vec2 q = abs((UV - 0.5) * size) - size * 0.5 + radius;
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
	ALBEDO = color.rgb;
	ALPHA = color.a * (1.0 - smoothstep(-0.002, 0.0, d));
}
"""
const PROBING := "probing"
const RESULT := "result"

## Factory calibration of the Quest 3S passthrough cameras (Camera2 characteristics, `adb shell dumpsys
## media.camera`, Horizon OS v210): camera 50 is the left one (meta position 0), 51 the right one (1).
## Intrinsics [fx, fy, cx, cy] are for the full 1728 x 1728 sensor; pose is the lens relative to the headset
## (Android device axes, x right, y up, z back: the same axes as Godot's head), rotation quaternion (x, y, z, w)
## from the camera's own axes (x right, y down, z forward).
const SENSOR := 1728.0
const CALIBRATION := {
	"left": {"intrinsics": [1157.836, 1157.836, 863.341, 867.328],
		"translation": [-0.03185875, -0.01241114, -0.07385778], "rotation": [-0.99874115, -0.00204220, -0.00315164, 0.05001990]},
	"right": {"intrinsics": [1155.997, 1155.997, 864.774, 857.803],
		"translation": [0.03174575, -0.01253459, -0.07375475], "rotation": [-0.99850845, 0.00079322, 0.00449151, 0.05440674]},
}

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

# The window: transparent (passthrough shows through), a thin border, optionally the camera image (alignment
# check), and on the result window the groups: model A outside the lens, model B inside it.
const WINDOW_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;
uniform sampler2D camera_tex : source_color, filter_linear;
uniform sampler2D groups_a : source_color, filter_nearest;
uniform sampler2D groups_b : source_color, filter_nearest;
uniform float camera_alpha = 0.0;
uniform bool has_result = false;
uniform bool has_b = false;
uniform float strength = 0.6;
uniform vec2 lens_center = vec2(0.5);
uniform float lens_radius = 0.0;
uniform vec4 border_color : source_color = vec4(1.0, 1.0, 1.0, 0.9);
uniform float border = 0.003;

void fragment() {
	vec2 uv = UV;
	vec3 color = vec3(0.0);
	float alpha = 0.0;
	if (camera_alpha > 0.0) {
		color = texture(camera_tex, uv).rgb;
		alpha = camera_alpha;
	}
	if (has_result) {
		float d = distance(uv, lens_center);
		bool lens = has_b && lens_radius > 0.0;
		vec3 groups = (lens && d < lens_radius) ? texture(groups_b, uv).rgb : texture(groups_a, uv).rgb;
		color = alpha > 0.0 ? mix(color, groups, strength) : groups;
		alpha = max(alpha, strength);
		if (lens && abs(d - lens_radius) < 0.0035) {
			color = vec3(1.0);
			alpha = 1.0;
		}
	}
	float edge = min(min(uv.x, uv.y), min(1.0 - uv.x, 1.0 - uv.y));
	if (edge < border) {
		color = border_color.rgb;
		alpha = border_color.a;
	}
	ALBEDO = color;
	ALPHA = alpha;
}
"""

## Sidecar endpoint. Empty: SeeSawLauncher.backend_endpoint() (SEESAW_ENDPOINT, the address set with
## `tools/quest.sh backend <url>`, or 127.0.0.1:8765 over USB with `adb reverse`).
@export var endpoint := ""

var client
var hud: SeeSawLatencyHUD
var source_name := ""
var source_ready := false
var view := LIVE
var strength := 0.6
var lens_enabled := true
var lens_radius := 0.15
var groups: Variant = "auto" # sent with each probe: "auto" (the sidecar picks 2..8 per view) or a fixed count
var last_group_count := 0
var _stick_ready := true
var result_follows_head := false
var show_camera := false
var last_input: Image
var last_groups: Image
var last_groups_b: Image
var last_attention: Array = []
var last_alignment: Dictionary = {}
var xr_active := false
var camera_side := "left"
var align_offset := Vector2.ZERO # degrees, yaw (x) and pitch (y), user correction on top of the calibration
var _feed: CameraFeed
var _feed_index := -1
var _flip := false
var _frame_size := Vector2i(SIZE, SIZE)
var _crop := Vector4(0, 0, 1, 1)
var _crop_material: ShaderMaterial
var _crop_viewport: SubViewport
var _head: Node3D
var _window: MeshInstance3D # follows the head: the camera's view
var _live_material: ShaderMaterial
var _result_window: MeshInstance3D # the probed view, painted
var _result_material: ShaderMaterial
var _pending_transform := Transform3D()
var _info: Node3D
var _title: Label3D
var _subtitle: Label3D
var _bars_caption: Label3D
var _hints: Array[Label3D] = []
var _problem := ""
var _last_latency := 0.0
var help_on := true
var _help: Label3D
var _source_label: Label3D
var _lens_label: Label3D
var _bars: Array[MeshInstance3D] = []
var _right: XRController3D
var _left: XRController3D
var _probe_started_usec := 0
var _boundary_timer: Timer


func _ready() -> void:
	_load_settings()
	_setup_xr()
	_build_crop_viewport()
	_build_windows()
	_build_info()
	client = ProbeClient.new()
	client.allow_mock = true # the HUD labels mock results as MOCK
	client.groups = groups
	client.endpoint = endpoint if not endpoint.is_empty() and OS.get_environment("SEESAW_ENDPOINT").is_empty() else SeeSawLauncher.backend_endpoint()
	client.fallback_endpoint = SeeSawLauncher.fallback_endpoint()
	add_child(client)
	client.result_ready.connect(_on_result)
	client.state_changed.connect(_on_state)
	hud = load("res://scenes/LatencyHUD.tscn").instantiate()
	_info.add_child(hud)
	hud.position = Vector3(0.0, -CARD_SIZE.y - 0.07, 0)
	hud.scale = Vector3.ONE * 0.85
	hud.bind_client(client)
	hud.set_model_ids(MODEL_A, MODEL_B)
	_build_hints()
	if xr_active:
		SeeSawMenuButton.attach(_left, _right)
	else:
		SeeSawMenuButton.add_desktop_buttons(self, [{"text": "< Menu", "page": "home"}])
	_layout_window()
	_follow_card(0.0, true)
	_refresh_details()
	_set_view(LIVE)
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
		# Passthrough everywhere: the room is the scene.
		if XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND in xr.get_supported_environment_blend_modes():
			get_viewport().transparent_bg = true
			xr.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND
			_suppress_boundary()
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
				_left = hand
	else:
		var camera := Camera3D.new()
		camera.position = Vector3(0, 1.6, 0)
		camera.fov = 85.0
		origin.add_child(camera)
		_head = camera
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0, 0, 0, 0) if get_viewport().transparent_bg else Color(0.05, 0.06, 0.08)
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)


## Walking: the room is visible (passthrough), so the Quest boundary (the guardian, a small circle with a
## stationary boundary) is hidden and the user can walk anywhere, with the window and the probe following.
## XR_META_boundary_visibility only accepts this while passthrough is shown, so it retries until accepted;
## leaving the mode shows the boundary again (the virtual room keeps it: the real room is not visible there).
func _suppress_boundary() -> void:
	if not Engine.has_singleton(BOUNDARY):
		print("SeeSaw boundary: XR_META_boundary_visibility not available")
		return
	var boundary := Engine.get_singleton(BOUNDARY)
	if not boundary.is_boundary_visibility_supported():
		print("SeeSaw boundary: not supported by this runtime")
		return
	_boundary_timer = Timer.new()
	_boundary_timer.wait_time = 1.0
	add_child(_boundary_timer)
	_boundary_timer.timeout.connect(func() -> void:
		if boundary.is_boundary_visible():
			boundary.set_boundary_visible(false)
		else:
			_boundary_timer.stop()
			print("SeeSaw boundary: hidden, walk freely"))
	_boundary_timer.start()
	boundary.set_boundary_visible(false)


func _restore_boundary() -> void:
	if Engine.has_singleton(BOUNDARY):
		Engine.get_singleton(BOUNDARY).set_boundary_visible(true)


## A 2D viewport that draws the centre square of the camera frame: the exact pixels sent (after downsampling).
func _build_crop_viewport() -> void:
	_crop_viewport = SubViewport.new()
	_crop_viewport.size = Vector2i(SIZE, SIZE) * SUPERSAMPLE
	_crop_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_crop_viewport.disable_3d = true
	add_child(_crop_viewport)
	var shader := Shader.new()
	shader.code = CROP_SHADER
	_crop_material = ShaderMaterial.new()
	_crop_material.shader = shader
	var rect := ColorRect.new()
	rect.size = Vector2(_crop_viewport.size)
	rect.material = _crop_material
	_crop_viewport.add_child(rect)


func _window_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = WINDOW_SHADER
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("camera_tex", _crop_viewport.get_texture())
	material.set_shader_parameter("strength", strength)
	material.render_priority = 1
	return material


func _build_windows() -> void:
	_live_material = _window_material()
	_window = MeshInstance3D.new()
	_window.mesh = QuadMesh.new()
	_window.material_override = _live_material
	_head.add_child(_window)
	_result_material = _window_material()
	_result_material.set_shader_parameter("border_color", Color(0.55, 0.95, 0.6, 0.9))
	_result_material.render_priority = 2 # over the live window
	_result_window = MeshInstance3D.new()
	_result_window.mesh = QuadMesh.new()
	_result_window.material_override = _result_material
	_result_window.visible = false
	add_child(_result_window)


## The status card: what is happening, the current settings and one hint, on a dark rounded card below the line
## of sight. It drifts after the head (lazy follow) instead of being fixed to it, which is easier on the eyes.
func _build_info() -> void:
	_info = Node3D.new()
	add_child(_info)
	var background := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = CARD_SIZE
	background.mesh = quad
	var shader := Shader.new()
	shader.code = CARD_SHADER
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("size", CARD_SIZE)
	material.render_priority = 3
	background.material_override = material
	background.position = Vector3(CARD_SIZE.x * 0.5 - CARD_PAD, -CARD_SIZE.y * 0.5 + CARD_PAD, -0.001)
	_info.add_child(background)
	_title = _label(34, Vector3(0, 0, 0), VERTICAL_ALIGNMENT_TOP, 0.38)
	_subtitle = _label(17, Vector3(0, -0.055, 0), VERTICAL_ALIGNMENT_TOP, 0.38)
	_subtitle.modulate = Color(0.72, 0.76, 0.84)
	_help = _label(18, Vector3(0, -0.105, 0), VERTICAL_ALIGNMENT_TOP, 0.38)
	_lens_label = _label(16, Vector3(0.42, 0, 0), VERTICAL_ALIGNMENT_TOP, 0.17)
	_lens_label.text = "Inside the lens: %s\nOutside: %s" % [MODEL_NAMES[MODEL_B], MODEL_NAMES[MODEL_A]]
	_lens_label.visible = false
	_bars_caption = _label(14, Vector3(0.42, BAR_BASELINE - 0.006, 0), VERTICAL_ALIGNMENT_TOP, 0.17)
	_bars_caption.text = "attention per group"
	_bars_caption.modulate = Color(0.72, 0.76, 0.84)
	_source_label = _label(15, Vector3(0, -CARD_SIZE.y + CARD_PAD - 0.015, 0), VERTICAL_ALIGNMENT_TOP, 0.6)
	_source_label.modulate = Color(0.75, 0.78, 0.85)
	for group in range(SeeSawOverlay.GROUPS):
		var bar := MeshInstance3D.new()
		var box := QuadMesh.new()
		box.size = Vector2(BAR_WIDTH, 1.0)
		bar.mesh = box
		bar.material_override = _unshaded(SeeSawOverlay.PALETTE[group])
		bar.visible = false
		_info.add_child(bar)
		_bars.append(bar)
	_set_source_text("Starting camera")


## What each button does, written next to the controllers (shown while help is on).
func _build_hints() -> void:
	var texts := {
		"right": "Trigger   probe\nA   show / hide result\nB   pin / follow head\nGrip   lens on / off\nStick   up/down paint, left/right lens",
		"left": "Touch < Menu with your right hand: back to the menu\nStick left/right   groups\nStick click   help on / off\nX   camera image\nY   other camera",
	}
	for hand: XRController3D in [_left, _right]:
		if hand == null:
			continue
		var label := Label3D.new()
		label.text = texts["left" if hand == _left else "right"]
		label.font_size = 20
		label.pixel_size = 0.00045
		label.outline_size = 8
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.render_priority = 4
		label.outline_render_priority = 3
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		label.position = Vector3(0, 0.05, 0.03)
		hand.add_child(label)
		_hints.append(label)


func _label(size: int, at: Vector3, vertical: VerticalAlignment, width := 0.4) -> Label3D:
	var label := Label3D.new()
	label.font_size = size
	label.pixel_size = 0.0008
	label.outline_size = 8
	label.position = at
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.vertical_alignment = vertical
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.width = width / label.pixel_size
	label.no_depth_test = true
	label.render_priority = 4
	label.outline_render_priority = 3
	_info.add_child(label)
	return label


## Help on: the controller labels, the camera / backend line and the latency HUD. Off: just the card.
func set_help(on: bool) -> void:
	help_on = on
	for hint in _hints:
		hint.visible = on
	_refresh_details()
	_set_view(view)


func _refresh_details() -> void:
	if _source_label != null:
		_source_label.visible = help_on or not source_ready or show_camera
	if hud != null:
		hud.visible = help_on


## Places the card below the line of sight, level, facing the user; `snap` jumps there, else it drifts.
func _follow_card(delta: float, snap := false) -> void:
	var forward := -_head.global_basis.z
	forward.y = 0.0
	forward = forward.normalized() if forward.length() > 0.01 else Vector3.FORWARD
	var centre := _head.global_position + forward * CARD_DISTANCE + Vector3(0, CARD_DROP, 0)
	var basis := Basis.looking_at(centre - _head.global_position, Vector3.UP) # +Z (the text) faces the user
	basis = basis * Basis(Vector3.RIGHT, deg_to_rad(20.0)) # tilted up towards the eyes
	var target := Transform3D(basis, centre + basis * Vector3(-CARD_SIZE.x * 0.5 + CARD_PAD, CARD_SIZE.y * 0.5 - CARD_PAD, 0))
	if snap:
		_info.global_transform = target
	else:
		var weight := 1.0 - exp(-3.0 * delta)
		var current := _info.global_transform
		_info.global_transform = Transform3D(current.basis.orthonormalized().slerp(target.basis, weight), current.origin.lerp(target.origin, weight))


static func _unshaded(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	material.no_depth_test = true
	material.render_priority = 4
	return material


## The camera's pose in the head (Godot axes: the camera looks down -Z, Y up), with the user's correction.
static func camera_in_head(side: String, offset_degrees := Vector2.ZERO) -> Transform3D:
	var calibration: Dictionary = CALIBRATION[side]
	var q: Array = calibration.rotation
	var t: Array = calibration.translation
	# Camera2 camera axes (x right, y down, z forward) -> Godot camera axes: a half turn about X.
	var basis := Basis(Quaternion(q[0], q[1], q[2], q[3]).normalized()) * Basis(Vector3.RIGHT, PI)
	basis = basis * Basis.from_euler(Vector3(deg_to_rad(offset_degrees.y), deg_to_rad(-offset_degrees.x), 0))
	return Transform3D(basis, Vector3(t[0], t[1], t[2]))


## Where the probed square sits in front of the camera, in camera space: Transform3D of the window's centre and
## its size, at `distance`. `frame` is the delivered frame size, `crop` its centre square (uv offset, scale).
static func window_in_camera(side: String, frame: Vector2i, crop: Vector4, distance: float) -> Dictionary:
	var intrinsics: Array = CALIBRATION[side].intrinsics
	# The delivered frame is the sensor scaled to its width, cropped vertically if it is not square.
	var scale := float(frame.x) / SENSOR
	var fx: float = intrinsics[0] * scale
	var fy: float = intrinsics[1] * scale
	var cx: float = intrinsics[2] * scale
	var cy: float = intrinsics[3] * scale - (SENSOR * scale - frame.y) * 0.5
	var x0 := crop.x * frame.x
	var y0 := crop.y * frame.y
	var width := crop.z * frame.x
	var height := crop.w * frame.y
	var centre := Vector3((x0 + width * 0.5 - cx) / fx, -(y0 + height * 0.5 - cy) / fy, -1.0) * distance
	return {"origin": centre, "size": Vector2(width / fx, height / fy) * distance}


## Places the live window on the camera's view: the camera frame's centre square, WINDOW_DISTANCE away.
func _layout_window() -> void:
	var placement := window_in_camera(camera_side, _frame_size, _crop, WINDOW_DISTANCE)
	var camera := camera_in_head(camera_side, align_offset)
	(_window.mesh as QuadMesh).size = placement.size
	(_result_window.mesh as QuadMesh).size = placement.size
	_window.transform = camera * Transform3D(Basis(), placement.origin)
	if result_follows_head and _result_window.get_parent() == _head:
		_result_window.transform = _window.transform


func _set_view(value: String) -> void:
	view = value
	_result_window.visible = view == RESULT
	_live_material.set_shader_parameter("border_color", Color(1, 0.85, 0.35, 0.95) if view == PROBING else Color(1, 1, 1, 0.9))
	var probe_key := "Pull the trigger" if xr_active else "Press Space"
	match view:
		LIVE:
			_title.text = "Ready" if source_ready else "Starting the camera"
			_title.modulate = Color(0.92, 0.95, 1.0)
			_help.text = "%s to see how the transformers group what is inside the white frame." % probe_key
			if last_groups != null:
				_help.text += " %s shows the last result." % ("A" if xr_active else "Tab")
		PROBING:
			_title.text = "Looking  %.1f s" % ((Time.get_ticks_usec() - _probe_started_usec) / 1000000.0)
			_title.modulate = Color(1.0, 0.85, 0.35)
			_help.text = "%s and %s are grouping this view." % [MODEL_NAMES[MODEL_A], MODEL_NAMES[MODEL_B]]
		RESULT:
			_title.text = "%d groups found" % last_group_count
			_title.modulate = Color(0.55, 0.95, 0.6)
			_help.text = "Each color is one group, brighter = more attention."
			if last_groups_b != null and lens_enabled:
				_help.text += " Aim the lens with your %s." % ("right hand" if xr_active else "mouse")
	if not _problem.is_empty():
		_help.text = _problem
		_help.modulate = Color(1.0, 0.55, 0.5)
	else:
		_help.modulate = Color(0.95, 0.96, 1.0)
	_subtitle.text = _chips()
	for bar in _bars:
		bar.visible = view == RESULT and bar.get_meta("used", true)
	_bars_caption.visible = view == RESULT
	_lens_label.visible = view == RESULT and last_groups_b != null and lens_enabled
	view_changed.emit(view)


## The current settings in one line: groups, paint, lens, pinned / following, last latency.
func _chips() -> String:
	var chips: Array[String] = ["groups %s" % str(groups)]
	if view == RESULT:
		chips.append("paint %d%%" % roundi(strength * 100))
		if last_groups_b != null:
			chips.append("lens %s" % ("on" if lens_enabled else "off"))
		chips.append("follows you" if result_follows_head else "pinned")
		if _last_latency > 0.0:
			chips.append("%.2f s" % _last_latency)
	if not help_on:
		chips.append("stick click: help" if xr_active else "H: help")
	return "  ·  ".join(chips)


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
	if _feed == null and not passthrough_feeds().is_empty():
		next_camera()


## The passthrough cameras only. The Quest also lists its front "avatar" camera (Camera2 ID 1, 1600 x 1200, facing
## the user), which is not what the user sees: it is skipped. Passthrough feeds face back (away from the user);
## on Horizon OS they are Camera2 IDs 50 (left) and 51 (right).
static func passthrough_feeds() -> Array[CameraFeed]:
	var back: Array[CameraFeed] = []
	var others: Array[CameraFeed] = []
	for feed: CameraFeed in CameraServer.feeds():
		if feed.get_position() == CameraFeed.FEED_FRONT:
			continue
		if feed.get_position() == CameraFeed.FEED_BACK:
			back.append(feed)
		else:
			others.append(feed)
	return back if not back.is_empty() else others


## Switches to the next passthrough camera (left, right).
func next_camera() -> void:
	var feeds := passthrough_feeds()
	for feed: CameraFeed in CameraServer.feeds():
		print("SeeSaw camera feed id=%d name='%s' position=%d formats=%d" % [feed.get_id(), feed.get_name(), feed.get_position(), feed.formats.size()])
	if feeds.is_empty():
		return
	if _feed != null:
		_feed.feed_is_active = false
		if _feed.frame_changed.is_connected(_configure_feed):
			_feed.frame_changed.disconnect(_configure_feed)
	_feed_index = (_feed_index + 1) % feeds.size()
	_feed = feeds[_feed_index]
	camera_side = "right" if ("51" in _feed.get_name() or (_feed_index == 1 and "50" not in _feed.get_name())) else "left"
	source_ready = false
	var format := _pick_format(_feed.formats)
	if format >= 0:
		_feed.set_format(format, {})
	_feed.frame_changed.connect(_configure_feed, CONNECT_ONE_SHOT)
	_feed.feed_is_active = true
	_set_source_text("Opening %s passthrough camera: %s" % [camera_side, _feed.get_name()])


## The largest format up to MAX_FEED_WIDTH wide, square ones first (1280 x 1280 is the whole sensor, 1280 x 960
## crops it); -1 lets the feed keep its default.
static func _pick_format(formats: Array) -> int:
	var best := -1
	var best_score := 0.0
	for index in range(formats.size()):
		var format: Dictionary = formats[index]
		var width := int(format.get("width", 0))
		var height := int(format.get("height", 0))
		var score := float(width * height) * (1.5 if width == height else 1.0)
		if width <= MAX_FEED_WIDTH and score > best_score:
			best = index
			best_score = score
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
		_set_source_text("Camera %s: unsupported image type %d, press Y / N for the other camera" % [_feed.get_name(), datatype])
		return
	_frame_size = _feed_size()
	_crop = centre_crop(_frame_size.x, _frame_size.y)
	# Godot 4.7 reports a 90-degree feed_transform for the Quest passthrough cameras (the display rotation), but
	# their frames are already upright (sensor orientation 0): applying it scrambles the image. Identity.
	var xform := Transform2D.IDENTITY if _feed.get_position() == CameraFeed.FEED_BACK and OS.has_feature("android") else _feed.feed_transform
	_crop_material.set_shader_parameter("crop", _crop)
	_crop_material.set_shader_parameter("xform_x", xform.x)
	_crop_material.set_shader_parameter("xform_y", xform.y)
	_crop_material.set_shader_parameter("xform_origin", xform.origin)
	_layout_window()
	source_name = "camera %s" % _feed.get_name()
	source_ready = true
	_set_source_text("%s passthrough camera (%s), %d x %d, %s" % [camera_side.capitalize(), _feed.get_name(), _frame_size.x, _frame_size.y,
		"RGB" if datatype == CameraFeed.FEED_RGB else "YCbCr"])
	print("SeeSaw camera: %s side=%s size=%s datatype=%d transform=%s crop=%s" % [_feed.get_name(), camera_side, _frame_size, datatype, xform, _crop])
	for index in range(_feed.formats.size()):
		print("SeeSaw camera format %d: %s" % [index, _feed.formats[index]])
	get_tree().create_timer(2.0).timeout.connect(_dump_debug)


## Diagnostics: the raw planes and the sent crop, saved to user://camdebug/ (adb: run-as org.seesaw.quest).
func _dump_debug() -> void:
	if _feed == null or not is_inside_tree():
		return
	DirAccess.make_dir_recursive_absolute("user://camdebug")
	for which: int in [CameraServer.FEED_RGBA_IMAGE, CameraServer.FEED_Y_IMAGE, CameraServer.FEED_CBCR_IMAGE]:
		var image := _camera_texture(_feed.get_id(), which).get_image()
		if image != null and not image.is_empty():
			print("SeeSaw camera plane %d: %d x %d format %d" % [which, image.get_width(), image.get_height(), image.get_format()])
			image.save_png("user://camdebug/plane_%d.png" % which)
	_crop_viewport.get_texture().get_image().save_png("user://camdebug/crop.png")


func _feed_size() -> Vector2i:
	var texture := _camera_texture(_feed.get_id(), CameraServer.FEED_Y_IMAGE if _feed.get_datatype() == CameraFeed.FEED_YCBCR_SEP else CameraServer.FEED_RGBA_IMAGE)
	if texture.get_width() > 0 and texture.get_height() > 0:
		return Vector2i(texture.get_width(), texture.get_height())
	var formats := _feed.formats
	var format := _pick_format(formats)
	if format >= 0:
		return Vector2i(int(formats[format].get("width", 0)), int(formats[format].get("height", 0)))
	return Vector2i(SIZE, SIZE)


static func _camera_texture(feed_id: int, which: CameraServer.FeedImage) -> CameraTexture:
	var texture := CameraTexture.new()
	texture.camera_feed_id = feed_id
	texture.which_feed = which
	return texture


## No camera (desktop, Link, or none found): a fixture photo, clearly labeled, so the loop can be checked.
func _use_test_image() -> void:
	if OS.has_feature("android"):
		_set_source_text("No passthrough camera found: needs a Quest 3/3S with Horizon OS v74+ and the camera permission")
		return
	var image := Image.load_from_file(ProjectSettings.globalize_path("res://").path_join(TEST_IMAGE))
	if image == null or image.is_empty():
		_set_source_text("No camera and no test image")
		return
	_crop_material.set_shader_parameter("mode", 0)
	_crop_material.set_shader_parameter("rgb_tex", ImageTexture.create_from_image(image))
	_frame_size = image.get_size()
	_crop = centre_crop(image.get_width(), image.get_height())
	_crop_material.set_shader_parameter("crop", _crop)
	# The test image is already 224 x 224: draw it 1:1 so the sent pixels are exactly the image.
	_crop_viewport.size = Vector2i(SIZE, SIZE)
	(_crop_viewport.get_child(0) as ColorRect).size = Vector2(SIZE, SIZE)
	_layout_window()
	show_camera = true # nothing to see through on a desktop
	_live_material.set_shader_parameter("camera_alpha", 1.0)
	source_name = "TEST IMAGE"
	source_ready = true
	_set_view(view)
	_set_source_text("TEST IMAGE, not a camera: this computer has no camera. The Quest camera works only in the SeeSaw app installed on the headset.")


func _set_source_text(text: String) -> void:
	_source_label.text = text + "\nBackend " + (client.endpoint if client != null else "")
	_refresh_details()
	if _title != null and view == LIVE:
		_set_view(LIVE)


## Captures the camera's view as it is drawn now and sends it to both models. Returns false if nothing was sent.
func probe() -> bool:
	if not source_ready or client.state != "idle":
		if not source_ready:
			hud.set_status("error", "Error: no camera image yet")
		return false
	_problem = ""
	await RenderingServer.frame_post_draw
	var image := _crop_viewport.get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	if image.get_size() != Vector2i(SIZE, SIZE):
		image.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	# Where the camera was looking at this moment: the result is painted there.
	_pending_transform = _window.global_transform
	var models: Array[String] = [MODEL_A, MODEL_B]
	var id: String = client.submit(image.save_png_to_buffer(), {"captured_usec": Time.get_ticks_usec(), "source": source_name}, models)
	if id.is_empty():
		hud.set_status("error", "Error: the client refused the probe")
		return false
	last_input = image
	# The frozen frame under the groups: on the desktop (nothing to see through), or with the camera image on.
	_result_material.set_shader_parameter("camera_tex", ImageTexture.create_from_image(image))
	_result_material.set_shader_parameter("camera_alpha", 1.0 if not xr_active else (0.6 if show_camera else 0.0))
	_probe_started_usec = Time.get_ticks_usec()
	_set_view(PROBING)
	return true


func _on_result(probe_id: String, response: Dictionary, _context: Dictionary) -> void:
	var results := {}
	for result: Dictionary in response.results:
		results[result.model_id] = result
	if not results.has(MODEL_A):
		client.acknowledge(probe_id, false)
		hud.set_status("error", "Error: no %s result" % MODEL_A)
		_set_view(LIVE)
		return
	var a: Dictionary = results[MODEL_A]
	last_attention = a.attention_norm
	var used := used_groups(a.labels)
	last_group_count = used.size()
	last_groups = colorize(a.labels, last_attention)
	_result_material.set_shader_parameter("groups_a", ImageTexture.create_from_image(last_groups))
	last_groups_b = null
	if results.has(MODEL_B):
		var b: Dictionary = results[MODEL_B]
		last_alignment = SeeSawOverlay.align_groups(a.labels, b.labels)
		last_groups_b = colorize(b.labels, b.attention_norm, last_alignment.b_to_a)
		_result_material.set_shader_parameter("groups_b", ImageTexture.create_from_image(last_groups_b))
	_result_material.set_shader_parameter("has_result", true)
	_result_material.set_shader_parameter("has_b", last_groups_b != null)
	_update_lens()
	for group in range(_bars.size()):
		_bars[group].set_meta("used", group in used)
		var height := maxf(0.004, BAR_HEIGHT * clampf(float(last_attention[group]), 0.0, 1.0))
		_bars[group].scale = Vector3(1, height, 1)
		_bars[group].position = Vector3(0.42 + group * (BAR_WIDTH + 0.004) + BAR_WIDTH * 0.5, BAR_BASELINE + height * 0.5, 0)
	_place_result()
	_last_latency = (Time.get_ticks_usec() - _probe_started_usec) / 1000000.0
	_problem = ""
	_set_view(RESULT)
	client.acknowledge(probe_id, true) # shown = applied


## The result window: where the capture was taken (pinned), or following the head.
func _place_result() -> void:
	if result_follows_head:
		if _result_window.get_parent() != _head:
			_result_window.reparent(_head, false)
		_result_window.transform = _window.transform
	else:
		if _result_window.get_parent() != self:
			_result_window.reparent(self, false)
		_result_window.global_transform = _pending_transform


## A probe that ends without a result: back to live, the HUD says why.
func _on_state(state: String, detail: String) -> void:
	if state == "idle" and view == PROBING and not detail.begins_with("Applied"):
		_problem = _friendly_error(detail)
		_set_view(LIVE)


## A failed probe in plain words, with what to do about it.
func _friendly_error(detail: String) -> String:
	var lower := detail.to_lower()
	if "transport" in lower or "connect" in lower or "timeout" in lower or "timed out" in lower:
		return "The backend did not answer. Is server.py running on the PC, and the cable in (tools/quest.sh connect)?"
	if detail.is_empty():
		return "The probe failed. Try again."
	return "The probe failed: %s" % detail


## Group colors from the overlay palette, darker where the group's attention is lower. `to_color` maps a group
## to the palette entry it is drawn with (model B's groups take the colors of the A groups they overlap most).
static func colorize(labels: Image, attention_norm: Array, to_color: PackedInt32Array = PackedInt32Array()) -> Image:
	var lut := PackedByteArray()
	for group in range(SeeSawOverlay.GROUPS):
		var weight := lerpf(MIN_BRIGHTNESS, 1.0, clampf(float(attention_norm[group]), 0.0, 1.0))
		var palette_index := to_color[group] if group < to_color.size() and to_color[group] >= 0 else group
		var color: Color = SeeSawOverlay.PALETTE[palette_index] * weight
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


## The group IDs that occur in a label map (fewer than 8 when the sidecar made fewer groups).
static func used_groups(labels: Image) -> PackedInt32Array:
	var seen := PackedByteArray()
	seen.resize(256)
	for value in labels.get_data():
		seen[value] = 1
	var used := PackedInt32Array()
	for group in range(SeeSawOverlay.GROUPS):
		if seen[group]:
			used.append(group)
	return used


## Steps through auto, 2, 3, ... 8 (direction +1) or back (-1); applies to the next probe.
func cycle_groups(direction: int) -> void:
	var index := GROUP_CHOICES.find(groups)
	groups = GROUP_CHOICES[posmod(index + direction, GROUP_CHOICES.size())]
	client.groups = groups
	_set_view(view)


func toggle_view() -> void:
	if view == RESULT:
		_set_view(LIVE)
	elif view == LIVE and last_groups != null:
		_set_view(RESULT)


func set_strength(value: float) -> void:
	strength = clampf(value, 0.0, 1.0)
	_result_material.set_shader_parameter("strength", strength)
	if view == RESULT:
		_set_view(RESULT)


func toggle_follow() -> void:
	result_follows_head = not result_follows_head
	if result_follows_head:
		_pending_transform = _window.global_transform
	if last_groups != null:
		_place_result()
	_set_view(view)


func toggle_lens() -> void:
	lens_enabled = not lens_enabled
	_update_lens()
	_set_view(view)


func toggle_camera_image() -> void:
	show_camera = not show_camera
	_live_material.set_shader_parameter("camera_alpha", 0.6 if show_camera else 0.0)
	_refresh_details()
	_set_source_text("Camera image %s%s" % ["shown: it should line up with the room" if show_camera else "hidden",
		" (left thumbstick nudges it)" if show_camera and xr_active else ""])


func _update_lens() -> void:
	_result_material.set_shader_parameter("lens_radius", lens_radius if lens_enabled and last_groups_b != null else 0.0)


## Lens centre: where the right controller's ray meets the result window (desktop: the mouse ray).
func _aim_lens() -> void:
	var from: Vector3
	var direction: Vector3
	if is_instance_valid(_right) and _right.get_has_tracking_data():
		from = _right.global_position
		direction = -_right.global_basis.z
	elif not xr_active:
		var camera := get_viewport().get_camera_3d()
		if camera == null:
			return
		var mouse := get_viewport().get_mouse_position()
		from = camera.project_ray_origin(mouse)
		direction = camera.project_ray_normal(mouse)
	else:
		return
	var local_from := _result_window.global_transform.affine_inverse() * from
	var local_direction := _result_window.global_transform.basis.inverse() * direction
	if absf(local_direction.z) < 0.0001:
		return
	var t := -local_from.z / local_direction.z
	if t <= 0.0:
		return
	var hit := local_from + local_direction * t
	var size := (_result_window.mesh as QuadMesh).size
	_result_material.set_shader_parameter("lens_center", Vector2(hit.x / size.x + 0.5, 0.5 - hit.y / size.y))


func _process(delta: float) -> void:
	_follow_card(delta)
	if view == PROBING:
		_title.text = "PROBING  %.1f s" % ((Time.get_ticks_usec() - _probe_started_usec) / 1000000.0)
	if view == RESULT:
		_aim_lens()
	if is_instance_valid(_right) and _right.get_has_tracking_data() and view == RESULT:
		var stick := _right.get_vector2("primary")
		if absf(stick.y) > 0.3:
			set_strength(strength + stick.y * delta)
		if absf(stick.x) > 0.3:
			lens_radius = clampf(lens_radius + stick.x * delta * 0.15, 0.05, 0.45)
			_update_lens()
	if not show_camera and is_instance_valid(_left) and _left.get_has_tracking_data():
		# Left stick left/right: one step per push.
		var push := _left.get_vector2("primary").x
		if _stick_ready and absf(push) > 0.7:
			_stick_ready = false
			cycle_groups(1 if push > 0.0 else -1)
		elif absf(push) < 0.3:
			_stick_ready = true
	if show_camera and is_instance_valid(_left) and _left.get_has_tracking_data():
		var nudge := _left.get_vector2("primary")
		if nudge.length() > 0.3:
			align_offset += nudge * delta * 2.0 # degrees per second
			_layout_window()
			_set_source_text("Alignment correction: yaw %.1f°, pitch %.1f° (saved)" % [align_offset.x, align_offset.y])
			_save_settings()


func _on_button(action: String, side: String) -> void:
	if side == "right":
		match action:
			"trigger_click":
				probe()
			"ax_button":
				toggle_view()
			"by_button":
				toggle_follow()
			"grip_click":
				toggle_lens()
	else:
		match action:
			"trigger_click":
				_toggle_flip()
			"ax_button":
				toggle_camera_image()
			"by_button":
				next_camera()
			"primary_click":
				set_help(not help_on)
			"menu_button":
				SeeSawLauncher.open(get_tree())


func _toggle_flip() -> void:
	_flip = not _flip
	_crop_material.set_shader_parameter("flip_y", _flip)


func _load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(SETTINGS) == OK:
		align_offset = config.get_value("camera", "align_offset", Vector2.ZERO)


func _save_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("camera", "align_offset", align_offset)
	config.save(SETTINGS)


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
			KEY_V:
				_toggle_flip()
			KEY_L:
				toggle_lens()
			KEY_K:
				toggle_camera_image()
			KEY_F:
				toggle_follow()
			KEY_G:
				cycle_groups(-1 if event.shift_pressed else 1)
			KEY_H:
				set_help(not help_on)
			KEY_M:
				SeeSawLauncher.open(get_tree())


## Leaving for another mode: turn passthrough off again, so a virtual scene is not drawn over the room.
func _exit_tree() -> void:
	if _feed != null:
		_feed.feed_is_active = false
	if xr_active:
		_restore_boundary()
		get_viewport().transparent_bg = false
		XRServer.find_interface("OpenXR").environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_OPAQUE
