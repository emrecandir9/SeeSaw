extends Node3D
## Gloria's G1 harness and G3 assembly. Owner-supplied scenes live in WorldSlot.

signal aim_updated(hit: Dictionary)
signal capture_completed(snapshot: CaptureSnapshot)

const G2Bridge = preload("res://scripts/network/capture_bridge.gd")
## Right-thumbstick walking in the headset, in metres per second (about a slow walk).
const WALK_SPEED := 1.5
const WALK_DEADZONE := 0.2
## The walking body: a capsule this wide around the head, from STEP_OVER above the floor up to the head.
const BODY_RADIUS := 0.25
## Things lower than this (and the floor itself) do not block walking.
const STEP_OVER := 0.3
## How far short of a wall the thumbstick stops the body, in metres.
const WALL_GAP := 0.01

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
var _aim_dot: MeshInstance3D # where the beam meets a surface
var aim_beam_hidden := false # set by the room UI while the right ray points at a card tab
var _last_tracking := ""
var _xr_evidence := false
var _g2
var demo: SeeSawDemoWorld
var _capture_feedback: Label3D
var hud: SeeSawLatencyHUD
var lens: SeeSawComparisonLens
const RuntimeSettings = preload("res://scripts/network/runtime_settings.gd")
var _world_generation := 0
var _capture_world_generation := 0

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
	rig.capture_started.connect(func() -> void: _capture_world_generation = _world_generation)
	rig.capture_failed.connect(_on_capture_failed)
	print("G1 startup: XR active=%s, evidence=%s" % [xr_active, _xr_evidence])
	if _xr_evidence and not xr_active:
		push_warning("OpenXR not initialized; desktop fallback is not A1 evidence")
	_setup_g2()
	if calibration_enabled:
		_add_calibration_target()

func _setup_g2() -> void:
	var args := OS.get_cmdline_user_args()
	# Previews always own their assembly, even if a backend CLI flag is supplied.
	if get_parent() != get_tree().root or "--g1-only" in args:
		return
	if get_tree().current_scene != self and "--g2-mock" not in args and "--g2-real" not in args:
		return # A standalone owner test builds its own world and transport.
	var mode := RuntimeSettings.backend_mode()
	if mode not in ["real", "mock"]:
		push_warning("Select exactly one real/mock G3 backend mode")
		return
	var mock_mode := mode == "mock"
	calibration_enabled = false
	demo = preload("res://scenes/DemoWorld.tscn").instantiate()
	var scenario: String = ProjectSettings.get_setting("seesaw/scenario", "test_room")
	if not OS.get_environment("SEESAW_SCENE").is_empty():
		scenario = OS.get_environment("SEESAW_SCENE")
	for argument in args:
		if argument.begins_with("--scene="):
			scenario = argument.trim_prefix("--scene=")
	if scenario in SeeSawSceneBuilder.NAMES:
		demo.scenario = scenario
	else:
		push_warning("Unknown environment: " + scenario)
	$WorldSlot.add_child(demo)
	demo.attach_capture_rig(rig)
	demo.attach_aim_source(self)
	demo.scenario_changed.connect(_on_scenario_changed)
	_place_viewer()
	$Debug/Instructions.text = "SeeSaw | WASD move | right mouse look | click / Space / right trigger capture | R reset"
	_g2 = G2Bridge.new()
	add_child(_g2)
	_g2.configure($Debug, mock_mode, demo.overlay)
	hud = preload("res://scenes/LatencyHUD.tscn").instantiate()
	add_child(hud)
	hud.follow = headset if xr_active else desktop
	# Preserve the comfortable viewing distance established in the Quest test.
	hud.offset = Vector3(-0.55, -0.42, -1.2) if xr_active else Vector3(-0.32, -0.14, -0.6)
	hud.bind_client(_g2.client)
	lens = preload("res://scenes/ComparisonLens.tscn").instantiate()
	add_child(lens)
	lens.attach(demo.overlay, G2Bridge.MODEL_A, "")
	lens.holder = left if xr_active else desktop
	if xr_active:
		lens.desktop_controls = false
		lens.bind_controller(left)
		left.button_pressed.connect(_left_button)
	else:
		lens.set_distance(1.3)
		lens.set_radius(0.4)
	_g2.attach_ui(hud, lens)
	$Debug/Instructions.text += "\nL lens | F pin | wheel distance | [ ] size | 1-4 / right B environments | M / left menu | left trigger / X / stick lens"
	if xr_active:
		# Integration diagnostics only; Yernur still owns the final latency HUD.
		_capture_feedback = Label3D.new()
		_capture_feedback.position = Vector3(0, -0.28, -1.2)
		_capture_feedback.pixel_size = 0.0012
		_capture_feedback.font_size = 32
		_capture_feedback.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_capture_feedback.layers = 2 # Never appears in the model's RGB capture.
		_capture_feedback.text = "Ready\nRight trigger: capture"
		headset.add_child(_capture_feedback)
		_g2.feedback_changed.connect(_show_capture_feedback)
	capture_completed.connect(_g2.submit_capture)

func _left_button(action: String) -> void:
	if action == "menu_button":
		SeeSawLauncher.open(get_tree())

func _place_viewer() -> void:
	if xr_active:
		var origin: XROrigin3D = $XROrigin3D
		origin.rotation_degrees.y = demo.start_yaw_deg
		# Preserve physical head height and compensate the current horizontal room offset.
		var offset := headset.position
		offset.y = 0.0
		origin.position = Vector3(demo.start_position.x, 0, demo.start_position.z) - origin.basis * offset
	else:
		desktop.position = demo.start_position
		desktop.rotation = Vector3(0, deg_to_rad(demo.start_yaw_deg), 0)
		_pitch = 0.0

func _on_scenario_changed(_name: String) -> void:
	reset_session()
	_place_viewer()
	status.text = "Environment: " + demo.scenario

func reset_session() -> void:
	_world_generation += 1
	_pending_trigger = false
	last_capture = null
	aim_hit = {}
	aim_updated.emit(aim_hit)
	$Debug/Preview.texture = null
	_g2.reset_session()
	lens.set_pinned(false)

func _show_capture_feedback(message: String) -> void:
	if is_instance_valid(_capture_feedback):
		_capture_feedback.text = message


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
		elif event.keycode == KEY_R and _g2 != null:
			reset_session()
		elif event.keycode == KEY_M and _g2 != null:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			SeeSawLauncher.open(get_tree())
		elif event.keycode >= KEY_1 and event.keycode <= KEY_4 and is_instance_valid(demo):
			demo.set_scenario(SeeSawSceneBuilder.NAMES[event.keycode - KEY_1])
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
	if action == "by_button" and is_instance_valid(demo) and right.get_has_tracking_data():
		var index := SeeSawSceneBuilder.NAMES.find(demo.scenario)
		demo.set_scenario(SeeSawSceneBuilder.NAMES[(index + 1) % SeeSawSceneBuilder.NAMES.size()])
		return
	if action == "trigger_click":
		if _xr_evidence:
			print("G1 right trigger: tracked=%s" % right.get_has_tracking_data())
		if right.get_has_tracking_data():
			_pending_trigger = true

func _head_has_tracking() -> bool:
	var xr := XRServer.find_interface("OpenXR")
	if xr == null or not xr.is_initialized():
		return false
	# OpenXR 4.7.2 updates the head pose confidence, not the generic tracking_status.
	var tracker := XRServer.get_tracker("head") as XRPositionalTracker
	if tracker == null:
		return false
	var pose := tracker.get_pose("default")
	return pose != null and pose.has_tracking_data and pose.tracking_confidence == XRPose.XR_TRACKING_CONFIDENCE_HIGH

func _physics_process(delta: float) -> void:
	if not xr_active:
		var axes := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		var direction := Basis(Vector3.UP, desktop.rotation.y) * Vector3(axes.x, 0, axes.y)
		desktop.position += direction * 2.0 * delta
	elif right.get_has_tracking_data():
		var step := walk_step(right.get_vector2("primary"), headset.global_basis, delta)
		origin.global_position += clear_step(get_world_3d().direct_space_state, headset.global_position, origin.global_position.y, step)
	_update_aim()
	if xr_active:
		_update_xr_diagnostics()
	if _pending_trigger:
		_pending_trigger = false
		if _g2 != null and _g2.is_busy():
			status.text = "Backend busy; capture skipped"
			_show_capture_feedback("Processing...\nPlease wait")
			return
		if xr_active and (not _head_has_tracking() or not right.get_has_tracking_data()):
			_on_capture_failed("Tracking unavailable; capture skipped")
			return
		var head: Camera3D = headset if xr_active else desktop
		_capture_world_generation = _world_generation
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

## The part of `step` the walking body can take without going into a wall or furniture (physics layer 1); a
## blocked step slides along what it hits. A body that already overlaps something (the user walked into it for
## real) is not held back, so it can walk out. Real walking is never blocked: only the thumbstick is.
static func clear_step(space: PhysicsDirectSpaceState3D, head: Vector3, floor_y: float, step: Vector3) -> Vector3:
	if step == Vector3.ZERO:
		return step
	var capsule := CapsuleShape3D.new()
	capsule.radius = BODY_RADIUS
	var bottom := floor_y + STEP_OVER
	capsule.height = maxf(head.y + 0.1 - bottom, 2.0 * BODY_RADIUS)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.collision_mask = 1
	query.transform = Transform3D(Basis.IDENTITY, Vector3(head.x, bottom + capsule.height * 0.5, head.z))
	# Deep inside something (a thinner body overlaps it): walk freely, so the user can get out.
	var inner := CapsuleShape3D.new()
	inner.radius = BODY_RADIUS - 0.05
	inner.height = capsule.height - 0.1
	query.shape = inner
	if not space.get_rest_info(query).is_empty():
		return step
	query.shape = capsule
	var taken := Vector3.ZERO
	var remaining := step
	# Only touching: cast_motion would ignore what is touched, so step back off it and drop the part of the step
	# that goes into it.
	var touch := space.get_rest_info(query)
	if not touch.is_empty():
		var touch_normal: Vector3 = touch["normal"]
		touch_normal = Vector3(touch_normal.x, 0.0, touch_normal.z).normalized()
		remaining -= touch_normal * minf(remaining.dot(touch_normal), 0.0)
		taken += touch_normal * WALL_GAP
		query.transform.origin += touch_normal * WALL_GAP
	for _attempt in range(2):  # the step, then one slide along what it hit
		query.motion = remaining
		var fractions := space.cast_motion(query)
		taken += remaining * fractions[0]
		if fractions[0] >= 1.0:
			break
		# Touch the obstacle to read its normal, then slide the rest of the step along it.
		var safe := query.transform.origin + remaining * fractions[0]
		query.transform.origin += remaining * fractions[1]
		query.motion = Vector3.ZERO
		var hit := space.get_rest_info(query)
		query.transform.origin = safe
		if hit.is_empty():
			break
		var normal: Vector3 = hit["normal"]
		normal = Vector3(normal.x, 0.0, normal.z).normalized()
		# Stop a little short: cast_motion ignores what the body already touches, so touching would let the
		# next step through.
		taken += normal * WALL_GAP
		query.transform.origin += normal * WALL_GAP
		remaining *= 1.0 - fractions[0]
		remaining -= normal * remaining.dot(normal)
		if remaining.is_zero_approx():
			break
	return taken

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
	_aim_dot = MeshInstance3D.new()
	var dot := SphereMesh.new()
	dot.radius = 0.012
	dot.height = 0.024
	_aim_dot.mesh = dot
	_aim_dot.material_override = _debug_material(Color(1.0, 0.85, 0.5))
	_aim_dot.layers = 2
	_aim_dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_aim_dot.visible = false
	right.add_child(_aim_dot)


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
		_aim_beam.visible = head_ok and right_ok and not aim_beam_hidden
		var distance := 3.0
		if not aim_hit.is_empty():
			var p: Array = aim_hit["position"]
			var target := Vector3(p[0], p[1], p[2])
			distance = clampf(right.global_position.distance_to(target), 0.02, 100.0)
		place_aim_beam(distance, not aim_hit.is_empty())


## The beam runs `distance` metres along the right hand's ray; on a surface it ends in a dot. Both hang from
## the hand, so they stay on the controller (its pose is updated just before drawing).
func place_aim_beam(distance: float, on_surface: bool) -> void:
	_aim_beam.scale.z = distance
	_aim_beam.position.z = -distance * 0.5
	_aim_dot.position = Vector3(0, 0, -distance)
	_aim_dot.visible = on_surface and _aim_beam.visible


func aim_dot() -> MeshInstance3D:
	return _aim_dot


func _on_capture_failed(reason: String) -> void:
	status.text = reason
	_show_capture_feedback(reason)
	if is_instance_valid(hud):
		hud.set_status("error", reason)
	if _xr_evidence:
		print("G1 capture rejected: " + reason)


func _on_capture(snapshot: CaptureSnapshot) -> void:
	if _capture_world_generation != _world_generation:
		status.text = "Environment changed during capture; capture again"
		return
	last_capture = snapshot
	$Debug/Preview.texture = ImageTexture.create_from_image(snapshot.rgb) # no PNG round trip per capture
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
