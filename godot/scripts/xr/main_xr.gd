extends Node3D
## Gloria's standalone G1 harness. WorldSlot is reserved for owner-supplied scenes.

signal aim_updated(hit: Dictionary)
signal capture_completed(snapshot: CaptureSnapshot)

const G2Bridge = preload("res://scripts/network/capture_bridge.gd")
## Right-thumbstick walking in the headset, in metres per second (about a slow walk).
const WALK_SPEED := 1.5
const WALK_DEADZONE := 0.2

@export var calibration_enabled := true

@onready var desktop: Camera3D = $DesktopHead
@onready var origin: XROrigin3D = $XROrigin3D
@onready var headset: XRCamera3D = $XROrigin3D/XRCamera3D
@onready var left: XRController3D = $XROrigin3D/LeftHand
@onready var right: XRController3D = $XROrigin3D/RightHand
@onready var rig: SeeSawCaptureRig = $CaptureRig
@onready var status: Label = $Debug/Status
var xr_active := false
var last_capture: CaptureSnapshot
var aim_hit: Dictionary = {}
var _pending_trigger := false
var _pitch := 0.0
var _left_marker: MeshInstance3D
var _right_marker: MeshInstance3D
var _aim_beam: MeshInstance3D
var _last_tracking := ""
var _xr_evidence := false
var _g2

func _ready() -> void:
	_install_desktop_actions()
	_xr_evidence = "--xr-evidence" in OS.get_cmdline_user_args()
	var xr := XRServer.find_interface("OpenXR")
	var force_desktop := "--desktop" in OS.get_cmdline_user_args()
	if not force_desktop and xr != null:
		# --xr-mode on initializes OpenXR before the scene starts. Desktop never requests it.
		xr_active = xr.is_initialized()
	get_viewport().use_xr = xr_active
	desktop.current = not xr_active
	if xr_active:
		headset.make_current()
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		right.button_pressed.connect(_controller_button)
		if calibration_enabled:
			_add_xr_markers()
	status.text = "XR active (hardware validation pending)" if xr_active else "Desktop mode | no capture yet"
	rig.capture_completed.connect(_on_capture)
	rig.capture_failed.connect(_on_capture_failed)
	print("G1 startup: XR active=%s, evidence=%s" % [xr_active, _xr_evidence])
	if _xr_evidence and not xr_active:
		push_warning("OpenXR not initialized; desktop fallback is not A1 evidence")
	if calibration_enabled:
		_add_calibration_target()
	_setup_g2()

func _setup_g2() -> void:
	var args := OS.get_cmdline_user_args()
	var mock_mode := "--g2-mock" in args
	var real_mode := "--g2-real" in args
	if mock_mode and real_mode:
		push_warning("Select only one G2 backend mode")
		return
	if not mock_mode and not real_mode:
		return
	_g2 = G2Bridge.new()
	add_child(_g2)
	_g2.configure($Debug, mock_mode)
	capture_completed.connect(_g2.submit_capture)


func _install_desktop_actions() -> void:
	var keys := {"move_forward": KEY_W, "move_back": KEY_S, "move_left": KEY_A, "move_right": KEY_D, "capture": KEY_SPACE}
	for action: String in keys:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
			var key := InputEventKey.new()
			key.physical_keycode = keys[action]
			InputMap.action_add_event(action, key)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif event.keycode == KEY_P:
			_save_capture()
	if xr_active:
		return
	if event.is_action_pressed("capture"):
		_pending_trigger = true
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if event.pressed else Input.MOUSE_MODE_VISIBLE
		elif event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			_pending_trigger = true
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		desktop.rotation.y -= event.relative.x * 0.003
		_pitch = clampf(_pitch - event.relative.y * 0.003, -1.4, 1.4)
		desktop.rotation.x = _pitch

func _controller_button(action: String) -> void:
	if action == "trigger_click":
		if _xr_evidence:
			print("G1 right trigger: tracked=%s" % right.get_has_tracking_data())
		if right.get_has_tracking_data():
			_pending_trigger = true

func _head_has_tracking() -> bool:
	var xr := XRServer.find_interface("OpenXR")
	return xr != null and xr.is_initialized() and xr.get_tracking_status() == XRInterface.XR_NORMAL_TRACKING

func _physics_process(delta: float) -> void:
	if not xr_active:
		var axes := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		var direction := Basis(Vector3.UP, desktop.rotation.y) * Vector3(axes.x, 0, axes.y)
		desktop.position += direction * 2.0 * delta
	elif right.get_has_tracking_data():
		origin.global_position += walk_step(right.get_vector2("primary"), headset.global_basis, delta)
	_update_aim()
	if xr_active:
		_update_xr_diagnostics()
	if _pending_trigger:
		_pending_trigger = false
		if _g2 != null and _g2.is_busy():
			status.text = "Backend busy; capture skipped"
			return
		if xr_active and (not _head_has_tracking() or not right.get_has_tracking_data()):
			_on_capture_failed("Tracking unavailable; capture skipped")
			return
		var head: Camera3D = headset if xr_active else desktop
		if not rig.request_capture(head.global_transform, aim_hit):
			_on_capture_failed("Capture busy or unavailable; previous image retained")

## How far the right thumbstick walks the player this frame: up/down is forward/back and left/right is sideways,
## relative to where the head looks but level with the floor, so looking down never walks into it.
static func walk_step(stick: Vector2, head_basis: Basis, delta: float) -> Vector3:
	if stick.length() < WALK_DEADZONE:
		return Vector3.ZERO
	var forward := Vector3(-head_basis.z.x, 0.0, -head_basis.z.z).normalized()
	var sideways := Vector3(-forward.z, 0.0, forward.x)
	stick = stick.limit_length(1.0)
	return (forward * stick.y + sideways * stick.x) * WALK_SPEED * delta

func _update_aim() -> void:
	if xr_active and not right.get_has_tracking_data():
		aim_hit = {}
		aim_updated.emit(aim_hit)
		return
	var origin: Vector3
	var direction: Vector3
	if xr_active:
		origin = right.global_position
		direction = -right.global_basis.z
	else:
		var pixel := get_viewport().get_visible_rect().size * 0.5 if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else get_viewport().get_mouse_position()
		origin = desktop.project_ray_origin(pixel)
		direction = desktop.project_ray_normal(pixel)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * 100.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	aim_hit = {}
	if not hit.is_empty():
		# Serializable values only; do not retain colliders across scene changes.
		aim_hit = {"position": CaptureSnapshot._v3(hit.position), "normal": CaptureSnapshot._v3(hit.normal)}
	aim_updated.emit(aim_hit.duplicate(true))

func _add_xr_markers() -> void:
	# Calibration-only geometry, excluded from RGB capture.
	_left_marker = _make_marker(left, Color(0.2, 0.65, 1.0))
	_right_marker = _make_marker(right, Color(1.0, 0.7, 0.15))
	_aim_beam = MeshInstance3D.new()
	var beam := BoxMesh.new()
	beam.size = Vector3(0.008, 0.008, 1.0)
	_aim_beam.mesh = beam
	_aim_beam.material_override = _debug_material(Color(1.0, 0.7, 0.15))
	_aim_beam.layers = 2
	_aim_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_aim_beam.visible = false
	right.add_child(_aim_beam)


func _make_marker(parent: Node3D, color: Color) -> MeshInstance3D:
	var marker := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.035
	sphere.height = 0.07
	marker.mesh = sphere
	marker.material_override = _debug_material(color)
	marker.layers = 2
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marker.visible = false
	parent.add_child(marker)
	return marker


func _debug_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	return material


func _update_xr_diagnostics() -> void:
	var head_ok := _head_has_tracking()
	var left_ok := left.get_has_tracking_data()
	var right_ok := right.get_has_tracking_data()
	var tracking := "head=%s left=%s right=%s" % [head_ok, left_ok, right_ok]

	if tracking != _last_tracking:
		_last_tracking = tracking
		print("G1 tracking: " + tracking)

	if is_instance_valid(_left_marker):
		_left_marker.visible = head_ok and left_ok

	if is_instance_valid(_right_marker):
		_right_marker.visible = head_ok and right_ok

	if is_instance_valid(_aim_beam):
		_aim_beam.visible = head_ok and right_ok
		var distance := 3.0
		if not aim_hit.is_empty():
			var p: Array = aim_hit["position"]
			var target := Vector3(p[0], p[1], p[2])
			distance = clampf(right.global_position.distance_to(target), 0.02, 100.0)
		_aim_beam.scale.z = distance
		_aim_beam.position.z = -distance * 0.5


func _on_capture_failed(reason: String) -> void:
	status.text = reason
	if _xr_evidence:
		print("G1 capture rejected: " + reason)


func _on_capture(snapshot: CaptureSnapshot) -> void:
	last_capture = snapshot
	var image := Image.new()
	image.load_png_from_buffer(snapshot.rgb_png)
	$Debug/Preview.texture = ImageTexture.create_from_image(image)
	status.text = "Captured %s | %s" % [snapshot.probe_id, "depth attached" if snapshot.projection_ready() else "RGB only: awaiting B1 depth"]
	if xr_active and _xr_evidence:
		print("G1 capture: %s | depth=%s | aim=%s" % [
			snapshot.probe_id,
			snapshot.projection_ready(),
			snapshot.aim_hit
		])
		_save_capture()
	capture_completed.emit(snapshot)

func _save_capture() -> void:
	if last_capture == null:
		status.text = "Capture a view first"
		return
	var folder := "user://captures"
	var error := DirAccess.make_dir_recursive_absolute(folder)
	if error != OK:
		status.text = "Could not create capture directory"
		return
	var path := folder.path_join(last_capture.probe_id)
	var image_file := FileAccess.open(path + ".png", FileAccess.WRITE)
	if image_file == null:
		status.text = "Could not save capture PNG"
		return
	image_file.store_buffer(last_capture.rgb_png)
	image_file.close()
	var context_file := FileAccess.open(path + ".json", FileAccess.WRITE)
	if context_file == null:
		status.text = "Could not save capture context"
		return
	context_file.store_string(JSON.stringify(last_capture.metadata(), "\t"))
	context_file.close()
	if last_capture.projection_ready():
		error = last_capture.depth.save_exr(path + "-depth.exr", true)
		if error != OK:
			status.text = "RGB saved, but depth export failed"
			return
	status.text = "Saved capture in " + ProjectSettings.globalize_path(folder)
	if _xr_evidence:
		print("G1 saved: " + ProjectSettings.globalize_path(path))

func _add_calibration_target() -> void:
	# G1-only color/orientation fixture; not Biswarup's DemoWorld.
	var colors := [Color.RED, Color.GREEN, Color.BLUE, Color(0.5, 0.5, 0.5)]
	for index in range(4):
		var body := StaticBody3D.new()
		body.position = Vector3(-0.65 + (index % 2) * 1.3, 2.25 - (index / 2) * 1.3, -3)
		var mesh := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(1.1, 1.1, 0.1)
		mesh.mesh = box
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = colors[index]
		mesh.material_override = material
		var collision := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = box.size
		collision.shape = shape
		body.add_child(mesh)
		body.add_child(collision)
		$WorldSlot.add_child(body)
