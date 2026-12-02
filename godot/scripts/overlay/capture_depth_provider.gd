class_name SeeSawCaptureDepth
extends Node
## B1 capture-depth provider (owner: Biswarup).
##
## Implements the interface in docs/g1-capture.md for SeeSawCaptureRig.depth_provider:
##   begin_capture(camera, probe_id)  - before the RGB render of the same frame
##   finish_capture(probe_id)         - after that frame's draw; returns {probe_id, image}
## `image` is 224 x 224 Image.FORMAT_RF, top-left origin, positive linear camera-space -Z in
## metres, with the far-plane distance for pixels that hit nothing.
##
## How: Godot has no global override material, so every MeshInstance3D in the group
## "seesaw_surface" is mirrored into a private World3D, each mirror drawn with
## shaders/capture_depth.gdshader. The mirror camera copies the capture camera, so the depth
## map matches the RGB capture pixel for pixel. Mirrors are re-synced at begin_capture, so moving
## objects are captured where they were at that moment.
##
## Limits: only MeshInstance3D surfaces are mirrored (not CSG, GridMap, MultiMesh or particles),
## and only those whose render layers intersect the capture camera's cull mask.

const SIZE := 224
const SURFACE_GROUP := &"seesaw_surface"
const DEPTH_SHADER := preload("res://shaders/capture_depth.gdshader")
const LEVELS := 2097151.0
const CALIBRATION_DISTANCES := [2.5, 10.0, 37.3, 88.8]
const CALIBRATION_TOLERANCE := 0.01

signal ready_for_capture

## True once the one-time encoding self-test has chosen the correct sRGB handling.
var calibrated := false
var calibration_error := ""
## Which way the shader must encode so that the renderer's output stage cancels out.
var srgb_encoded := false

var _viewport: SubViewport
var _camera: Camera3D
var _material: ShaderMaterial
var _mirrors := {}
var _pending := {}


func _ready() -> void:
	_viewport = SubViewport.new()
	_viewport.name = "DepthViewport"
	_viewport.size = Vector2i(SIZE, SIZE)
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_viewport.use_debanding = false
	_viewport.transparent_bg = false
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	# Background = white = packed value 1.0 = the far plane, regardless of the project clear color.
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.WHITE
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var world := World3D.new()
	world.environment = environment
	_viewport.world_3d = world
	add_child(_viewport)
	_camera = Camera3D.new()
	_camera.current = true
	_viewport.add_child(_camera)
	_material = ShaderMaterial.new()
	_material.shader = DEPTH_SHADER
	_calibrate()


## Renders a flat wall at several known distances and checks the decoded values, trying both
## encodings. Takes a few frames; captures requested before it finishes fail with a clear message.
func _calibrate() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var wall := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(400, 400)
	wall.mesh = quad
	wall.material_override = _material
	_viewport.add_child(wall)
	_camera.global_transform = Transform3D.IDENTITY
	_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	_camera.fov = 70.0
	_camera.near = 0.05
	_camera.far = 100.0
	_material.set_shader_parameter("far_plane", 100.0)
	var best_error := INF
	for encoded: bool in [false, true]:
		_material.set_shader_parameter("srgb_output", encoded)
		var worst := 0.0
		for distance: float in CALIBRATION_DISTANCES:
			wall.position = Vector3(0, 0, -distance)
			_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
			await RenderingServer.frame_post_draw
			var image := _viewport.get_texture().get_image()
			if image == null or image.is_empty():
				worst = INF
				break
			worst = maxf(worst, _worst_calibration_error(image, distance))
		best_error = minf(best_error, worst)
		if worst <= CALIBRATION_TOLERANCE:
			srgb_encoded = encoded
			calibrated = true
			break
	wall.queue_free()
	if not calibrated:
		calibration_error = "Depth encoding self-test failed (worst error %.3f m); captures with depth are refused" % best_error
		push_error(calibration_error)
		return
	ready_for_capture.emit()


func _worst_calibration_error(image: Image, expected: float) -> float:
	var worst := 0.0
	for point: Vector2i in [Vector2i(112, 112), Vector2i(3, 3), Vector2i(220, 5), Vector2i(10, 215), Vector2i(150, 60)]:
		worst = maxf(worst, absf(_decode_pixel(image, point.x, point.y, 100.0) - expected))
	return worst


func _decode_pixel(image: Image, x: int, y: int, far: float) -> float:
	var color := image.get_pixel(x, y)
	return _unpack(roundi(color.r * 255.0), roundi(color.g * 255.0), roundi(color.b * 255.0)) * far / LEVELS


## Inverse of the shader packing: three bytes in 128..255 -> 21-bit integer. A byte below 128 can
## only come from a broken output stage; it decodes to a large error so the self-test fails.
func _unpack(r: int, g: int, b: int) -> float:
	return float((r - 128) * 16384 + (g - 128) * 128 + (b - 128))


## Rig contract: call before the RGB render. Never modifies `camera` or the live scene.
func begin_capture(camera: Camera3D, probe_id: String) -> void:
	_pending = {"probe_id": probe_id}
	if not calibrated:
		_pending["error"] = calibration_error if not calibration_error.is_empty() else "Depth provider is still calibrating"
		return
	_sync_mirrors(camera.cull_mask)
	_camera.projection = camera.projection
	_camera.fov = camera.fov
	_camera.size = camera.size
	_camera.keep_aspect = camera.keep_aspect
	_camera.near = camera.near
	_camera.far = camera.far
	_camera.h_offset = camera.h_offset
	_camera.v_offset = camera.v_offset
	_camera.frustum_offset = camera.frustum_offset
	_camera.global_transform = camera.global_transform
	_material.set_shader_parameter("far_plane", camera.far)
	_material.set_shader_parameter("srgb_output", srgb_encoded)
	_pending["near"] = camera.near
	_pending["far"] = camera.far
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


## Rig contract: call after the frame's draw. On failure returns image = null with an "error" text,
## which the rig reports as a failed capture (the previous valid capture stays untouched).
func finish_capture(probe_id: String) -> Dictionary:
	var pending := _pending
	_pending = {}
	if pending.is_empty() or pending.get("probe_id") != probe_id:
		return _failure(probe_id, "finish_capture without a matching begin_capture")
	if pending.has("error"):
		return _failure(probe_id, str(pending["error"]))
	var raw := _viewport.get_texture().get_image()
	if raw == null or raw.is_empty() or raw.get_size() != Vector2i(SIZE, SIZE):
		return _failure(probe_id, "Depth readback returned no 224 x 224 image")
	raw.convert(Image.FORMAT_RGB8)
	var bytes := raw.get_data()
	var far: float = pending["far"]
	var near: float = pending["near"]
	var metres := PackedFloat32Array()
	metres.resize(SIZE * SIZE)
	var scale := far / LEVELS
	for index in range(SIZE * SIZE):
		var offset := index * 3
		# A surface cannot be nearer than the near plane; this also keeps every value > 0.
		metres[index] = clampf(_unpack(bytes[offset], bytes[offset + 1], bytes[offset + 2]) * scale, near, far)
	return {"probe_id": probe_id, "image": Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RF, metres.to_byte_array())}


func _failure(probe_id: String, reason: String) -> Dictionary:
	push_warning("SeeSawCaptureDepth: " + reason)
	return {"probe_id": probe_id, "image": null, "error": reason}


func _sync_mirrors(cull_mask: int) -> void:
	var seen := {}
	for node in get_tree().get_nodes_in_group(SURFACE_GROUP):
		var source := node as MeshInstance3D
		if source == null or not source.is_inside_tree() or source.mesh == null:
			continue
		var key := source.get_instance_id()
		seen[key] = true
		var mirror: MeshInstance3D = _mirrors.get(key)
		if mirror == null or not is_instance_valid(mirror):
			mirror = MeshInstance3D.new()
			mirror.material_override = _material
			mirror.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_viewport.add_child(mirror)
			_mirrors[key] = mirror
		mirror.mesh = source.mesh
		mirror.global_transform = source.global_transform
		mirror.extra_cull_margin = source.extra_cull_margin
		mirror.visible = source.is_visible_in_tree() and (source.layers & cull_mask) != 0
	for key: int in _mirrors.keys():
		if not seen.has(key):
			var stale: Node = _mirrors[key]
			if is_instance_valid(stale):
				stale.queue_free()
			_mirrors.erase(key)
