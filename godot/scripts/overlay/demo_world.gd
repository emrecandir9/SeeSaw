class_name SeeSawDemoWorld
extends Node3D
## B1 demo environment (owner: Biswarup): a furnished room built to exercise the overlay.
## Everything is generated here from primitives and procedural textures, so there are no third-party
## assets to attribute. To compare with the paper's CC-BY Sketchfab scene, add its meshes under
## `Geometry` (or any node) and call `overlay.register_surfaces(node)`.
##
## What the room is designed to test (plan p.8: "depth/edge tests"):
##   - a free-standing pillar in front of the back wall: step sideways after a capture and the wall
##     behind it must stay unpainted (capture-depth rejection, A6);
##   - a low partition, a table with objects, a shelf and a chair: occluders of every size and
##     surfaces at grazing angles (slope bias);
##   - four chart panels on the back wall with an asymmetric marker, to check image/texture origin;
##   - room corners and edges, for frustum-boundary checks.
##
## Layout, in metres, +Y up, the default viewpoint at (0, 1.6, 0) looks down -Z at the back wall:
## floor y = 0, walls at x = +-4, z = -6 and z = +3.
##
## Wiring for G3 (see docs/overlay.md): `depth_provider` -> SeeSawCaptureRig.depth_provider,
## MainXR.aim_updated -> `overlay.set_aim_hit`, and each applied response -> `overlay.apply_response`.

const SURFACE_GROUP := &"seesaw_surface"
const ROOM_MIN := Vector3(-4.0, 0.0, -6.0)
const ROOM_MAX := Vector3(4.0, 3.2, 3.0)
## Where a viewer should start: head height, facing the back wall.
const START_POSITION := Vector3(0.0, 1.6, 0.0)

@onready var overlay: SeeSawOverlay = $Overlay
@onready var depth_provider: SeeSawCaptureDepth = $CaptureDepth

var geometry: Node3D
var _materials := {}


func _ready() -> void:
	_build_environment()
	geometry = Node3D.new()
	geometry.name = "Geometry"
	add_child(geometry)
	_build_room()
	overlay.register_surfaces(geometry)


## Convenience for the assembly scene: hand the depth provider to the capture rig.
func attach_capture_rig(rig: Node) -> void:
	rig.set("depth_provider", depth_provider)


## Convenience for the assembly scene: connect MainXR.aim_updated (or any `aim_updated(hit)` signal)
## to the aimed-group highlight.
func attach_aim_source(source: Object) -> void:
	if not source.is_connected("aim_updated", overlay.set_aim_hit):
		source.connect("aim_updated", overlay.set_aim_hit)


func _build_environment() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.55, 0.62, 0.72)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.78, 0.78, 0.8)
	environment.ambient_light_energy = 0.75
	var world_environment := WorldEnvironment.new()
	world_environment.name = "WorldEnvironment"
	world_environment.environment = environment
	add_child(world_environment)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.light_energy = 0.8
	sun.shadow_enabled = false
	add_child(sun)


func _build_room() -> void:
	var floor_material := _material(Color(0.78, 0.62, 0.42), _stripes(Color(0.8, 0.64, 0.44), Color(0.68, 0.52, 0.34), 16, 128))
	var plaster := _material(Color(0.93, 0.9, 0.84), _noise(Color(0.93, 0.9, 0.84), 0.04, 7))
	var brick := _material(Color(0.7, 0.36, 0.28), _bricks())
	var green_wall := _material(Color(0.55, 0.72, 0.62), _noise(Color(0.55, 0.72, 0.62), 0.05, 11))
	var ceiling := _material(Color(0.97, 0.97, 0.95))
	# Shell. Wall faces point into the room; thickness goes outwards.
	_box("Floor", Vector3(0, -0.1, -1.5), Vector3(8.4, 0.2, 9.4), floor_material)
	_box("Ceiling", Vector3(0, 3.3, -1.5), Vector3(8.4, 0.2, 9.4), ceiling)
	_box("BackWall", Vector3(0, 1.6, -6.1), Vector3(8.4, 3.4, 0.2), brick)
	_box("FrontWall", Vector3(0, 1.6, 3.1), Vector3(8.4, 3.4, 0.2), plaster)
	_box("LeftWall", Vector3(-4.1, 1.6, -1.5), Vector3(0.2, 3.4, 9.4), green_wall)
	_box("RightWall", Vector3(4.1, 1.6, -1.5), Vector3(0.2, 3.4, 9.4), plaster)

	# The occluder pair that A6 is about: a pillar, and open wall behind it.
	var concrete := _material(Color(0.62, 0.62, 0.64), _noise(Color(0.62, 0.62, 0.64), 0.07, 3))
	_box("Pillar", Vector3(1.0, 1.6, -2.4), Vector3(0.6, 3.2, 0.6), concrete)
	var partition := _material(Color(0.86, 0.82, 0.74), _noise(Color(0.86, 0.82, 0.74), 0.05, 5))
	_box("Partition", Vector3(-1.9, 0.5, -1.6), Vector3(2.0, 1.0, 0.15), partition)

	# Table with objects.
	var wood := _material(Color(0.55, 0.36, 0.2), _stripes(Color(0.58, 0.38, 0.22), Color(0.46, 0.29, 0.16), 24, 128))
	_box("TableTop", Vector3(-1.4, 0.78, -4.0), Vector3(1.8, 0.08, 0.9), wood)
	for leg_x in [-0.8, 0.8]:
		for leg_z in [-0.35, 0.35]:
			_box("TableLeg", Vector3(-1.4 + leg_x, 0.37, -4.0 + leg_z), Vector3(0.07, 0.74, 0.07), wood)
	_sphere("Ball", Vector3(-1.9, 0.98, -4.0), 0.16, _material(Color(0.82, 0.18, 0.16)))
	_cylinder("Cup", Vector3(-1.3, 0.92, -3.85), 0.07, 0.2, _material(Color(0.2, 0.45, 0.8)))
	_box("Book", Vector3(-0.8, 0.85, -4.1), Vector3(0.3, 0.06, 0.22), _material(Color(0.2, 0.55, 0.3)))

	# Shelf on the right wall with coloured boxes.
	var shelf_wood := _material(Color(0.7, 0.55, 0.38), _stripes(Color(0.72, 0.57, 0.4), Color(0.62, 0.48, 0.32), 20, 128))
	_box("ShelfBack", Vector3(3.97, 1.5, -3.5), Vector3(0.04, 1.6, 2.4), shelf_wood)
	for level in range(4):
		var y := 0.75 + level * 0.5
		_box("ShelfBoard", Vector3(3.75, y, -3.5), Vector3(0.4, 0.04, 2.4), shelf_wood)
		for slot in range(3):
			var palette := [Color(0.85, 0.3, 0.25), Color(0.95, 0.75, 0.2), Color(0.25, 0.5, 0.8), Color(0.3, 0.65, 0.4), Color(0.6, 0.35, 0.65)]
			var box_color: Color = palette[(level * 3 + slot) % palette.size()]
			_box("ShelfItem", Vector3(3.72, y + 0.14, -4.3 + slot * 0.8), Vector3(0.28, 0.24, 0.5), _material(box_color))

	# Chair and plant.
	var fabric := _material(Color(0.3, 0.4, 0.6), _noise(Color(0.3, 0.4, 0.6), 0.06, 13))
	_box("ChairSeat", Vector3(-3.0, 0.45, -2.6), Vector3(0.5, 0.08, 0.5), fabric)
	_box("ChairBack", Vector3(-3.0, 0.8, -2.83), Vector3(0.5, 0.65, 0.06), fabric)
	for leg_x in [-0.2, 0.2]:
		for leg_z in [-0.2, 0.2]:
			_box("ChairLeg", Vector3(-3.0 + leg_x, 0.2, -2.6 + leg_z), Vector3(0.05, 0.4, 0.05), wood)
	_cylinder("PlantPot", Vector3(2.9, 0.25, -5.3), 0.22, 0.5, _material(Color(0.6, 0.35, 0.25)))
	_sphere("PlantLeaves", Vector3(2.9, 0.85, -5.3), 0.42, _material(Color(0.2, 0.5, 0.25), _noise(Color(0.2, 0.5, 0.25), 0.1, 17)))

	# Chart panels on the back wall: red / green over blue / grey with a small yellow marker in the
	# top-left corner of the chart, so any mirroring or flip of a label map is visible at a glance.
	var chart := [Color(0.9, 0.15, 0.15), Color(0.15, 0.7, 0.2), Color(0.15, 0.25, 0.85), Color(0.5, 0.5, 0.5)]
	for index in range(4):
		var panel_center := Vector3(-2.9 + (index % 2) * 0.9, 2.15 - (index / 2) * 0.9, -5.98)
		_box("ChartPanel", panel_center, Vector3(0.84, 0.84, 0.04), _material(chart[index]))
	_box("ChartMarker", Vector3(-3.25, 2.5, -5.94), Vector3(0.16, 0.16, 0.04), _material(Color(0.98, 0.9, 0.1)))


# --- primitives --------------------------------------------------------------------------------

func _body(node_name: String, center: Vector3, mesh: Mesh, shape: Shape3D, material: Material) -> void:
	var body := StaticBody3D.new()
	body.name = node_name
	body.position = center
	var instance := MeshInstance3D.new()
	instance.name = "Mesh"
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(instance)
	body.add_child(collision)
	geometry.add_child(body)


func _box(node_name: String, center: Vector3, size: Vector3, material: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var shape := BoxShape3D.new()
	shape.size = size
	_body(node_name, center, mesh, shape, material)


func _sphere(node_name: String, center: Vector3, radius: float, material: Material) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	var shape := SphereShape3D.new()
	shape.radius = radius
	_body(node_name, center, mesh, shape, material)


func _cylinder(node_name: String, center: Vector3, radius: float, height: float, material: Material) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	_body(node_name, center, mesh, shape, material)


func _material(color: Color, texture: Texture2D = null) -> StandardMaterial3D:
	var key := "%s|%s" % [color.to_html(), texture.get_instance_id() if texture != null else 0]
	if _materials.has(key):
		return _materials[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = color if texture == null else Color.WHITE
	material.albedo_texture = texture
	material.roughness = 0.9
	# World-space triplanar mapping keeps the texture scale uniform on boxes of any size.
	material.uv1_triplanar = true
	material.uv1_world_triplanar = true
	material.uv1_scale = Vector3(0.5, 0.5, 0.5)
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_materials[key] = material
	return material


# --- procedural textures (deterministic: fixed seeds, no files) --------------------------------

func _stripes(a: Color, b: Color, count: int, size: int) -> ImageTexture:
	var image := Image.create(size, size, true, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	for y in range(size):
		var plank := y * count / size
		var tone := rng.randf_range(-0.03, 0.03) if y % maxi(size / count, 1) == 0 else 0.0
		for x in range(size):
			var base := a if plank % 2 == 0 else b
			var grain := sin(float(x) * 0.35 + float(plank)) * 0.015
			image.set_pixel(x, y, base.lightened(tone + grain) if tone + grain > 0 else base.darkened(-(tone + grain)))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


func _noise(base: Color, amount: float, seed_value: int) -> ImageTexture:
	var image := Image.create(128, 128, true, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for y in range(128):
		for x in range(128):
			var jitter := rng.randf_range(-amount, amount)
			image.set_pixel(x, y, base.lightened(jitter) if jitter > 0 else base.darkened(-jitter))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


func _bricks() -> ImageTexture:
	var image := Image.create(128, 128, true, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var mortar := Color(0.82, 0.8, 0.76)
	var tones: Array[Color] = []
	for i in range(64):
		tones.append(Color(0.7, 0.34, 0.26).lightened(rng.randf_range(-0.12, 0.12)))
	for y in range(128):
		var row := y / 16
		var offset := 16 if row % 2 == 1 else 0
		for x in range(128):
			var column := (x + offset) % 128 / 32
			var edge := y % 16 < 2 or (x + offset) % 32 < 2
			image.set_pixel(x, y, mortar if edge else tones[(row * 4 + column) % tones.size()])
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
