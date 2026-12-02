class_name SeeSawOverlayTestSupport
extends RefCounted
## Shared helpers for the B1/B2 rendered tests (scripts/overlay/test_*.gd). Not used at runtime.

const SIZE := 224
const BASE_GREY := 0.5


static func unshaded(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	return material


static func add_box(parent: Node3D, center: Vector3, size: Vector3, color := Color(BASE_GREY, BASE_GREY, BASE_GREY)) -> MeshInstance3D:
	var body := StaticBody3D.new()
	body.position = center
	var mesh_instance := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh_instance.mesh = box
	mesh_instance.material_override = unshaded(color)
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = size
	shape.shape = box_shape
	body.add_child(mesh_instance)
	body.add_child(shape)
	parent.add_child(body)
	return mesh_instance


## A stage with exact, simple geometry: floor, back wall (front face at z = -5), and a pillar
## (front face at z = -2.0, spanning x 0.5..1.1) that hides part of the back wall from a camera
## at the origin looking down -Z. Returns the three mesh instances.
static func build_stage(parent: Node3D) -> Dictionary:
	var floor_mesh := add_box(parent, Vector3(0, -0.1, -3), Vector3(12, 0.2, 12))
	var wall := add_box(parent, Vector3(0, 2, -5.1), Vector3(12, 6, 0.2))
	var pillar := add_box(parent, Vector3(0.8, 1.5, -2.3), Vector3(0.6, 3, 0.6))
	return {"floor": floor_mesh, "wall": wall, "pillar": pillar}


static func capture_camera(parent: Node, pose: Transform3D, cull_mask := 1) -> Camera3D:
	var camera := Camera3D.new()
	camera.fov = 70.0
	camera.near = 0.05
	camera.far = 100.0
	camera.cull_mask = cull_mask
	parent.add_child(camera)
	camera.global_transform = pose
	return camera


## Context dictionary shaped like the one SeeSawProbeClient hands back with a result.
static func context_for(camera: Camera3D, depth: Image, capture_id := "test-capture") -> Dictionary:
	return {
		"capture_id": capture_id,
		"view": camera.get_camera_transform().affine_inverse(),
		"projection": camera.get_camera_projection(),
		"depth": depth,
		"depth_available": depth != null,
	}


static func label_image(function: Callable) -> Image:
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_L8)
	for y in range(SIZE):
		for x in range(SIZE):
			var group: int = function.call(x, y)
			image.set_pixel(x, y, Color(group / 255.0, 0, 0))
	return image


static func uniform_attention(value := 1.0) -> Array:
	var values := []
	for i in range(8):
		values.append(value)
	return values


## Direction through the centre of pixel (x, y) of a square 224 px capture, in camera space.
static func pixel_ray(camera: Camera3D, x: int, y: int) -> Vector3:
	var ndc := Vector2((x + 0.5) / SIZE * 2.0 - 1.0, 1.0 - (y + 0.5) / SIZE * 2.0)
	var tan_half := tan(deg_to_rad(camera.fov) * 0.5)
	return Vector3(ndc.x * tan_half, ndc.y * tan_half, -1.0)


## Independent oracle for "does this world point get painted by a capture taken at `capture_pose`?"
## Uses physics ray casts, not the shader's depth map logic. Returns 1 (must paint), 0 (must stay
## clean) or -1 (too close to a frustum edge or an occlusion edge to judge). `depth` is only used to
## detect occlusion edges, where a 224 px depth map is a texel off by construction.
static func paint_oracle(point: Vector3, capture_camera: Camera3D, capture_pose: Transform3D, depth: Image, space: PhysicsDirectSpaceState3D) -> int:
	var view := capture_pose.affine_inverse()
	var camera_space := view * point
	var distance := -camera_space.z
	var clip := capture_camera.get_camera_projection() * Vector4(camera_space.x, camera_space.y, camera_space.z, 1.0)
	if clip.w <= 0.0 or distance < 0.06:
		return 0
	var uv := Vector2(clip.x / clip.w * 0.5 + 0.5, 0.5 - clip.y / clip.w * 0.5)
	var edge := minf(minf(uv.x, 1.0 - uv.x), minf(uv.y, 1.0 - uv.y))
	if edge < -0.045:
		return 0
	if edge < 0.045:
		return -1
	var origin := capture_pose.origin
	var to_point := point - origin
	var query := PhysicsRayQueryParameters3D.create(origin, origin + to_point.normalized() * (to_point.length() + 0.5), 1)
	var first := space.intersect_ray(query)
	var first_distance: float = to_point.length() if first.is_empty() else (first.position as Vector3).distance_to(origin)
	var visible_gap := to_point.length() - first_distance
	var state := 1 if visible_gap < 0.02 else (0 if visible_gap > 0.08 else -1)
	if state == -1:
		return -1
	var px := clampi(int(uv.x * 224.0), 0, 223)
	var py := clampi(int(uv.y * 224.0), 0, 223)
	var centre := depth.get_pixel(px, py).r
	for offset: Vector2i in [Vector2i(-2, 0), Vector2i(2, 0), Vector2i(0, -2), Vector2i(0, 2)]:
		var neighbour := depth.get_pixel(clampi(px + offset.x, 0, 223), clampi(py + offset.y, 0, 223)).r
		if absf(neighbour - centre) > 0.15:
			return -1
	return state
