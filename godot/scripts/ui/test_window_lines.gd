extends SceneTree
## Real world: the result window's group borders. Renders the window shader on a quad that fills a 224 × 224
## view (one label texel per pixel, and 6× magnified) and checks: a crisp fill with a thin dark line on group
## borders, and in the lens's disagreement mode a bright outline around the parts where B differs from A.
## Needs a rendering driver: `godot --path godot --script res://scripts/ui/test_window_lines.gd`.

const Support = preload("res://scripts/overlay/overlay_test_support.gd")
const SIZE := 224
const GREY := Color(0.5, 0.5, 0.5)

var errors := 0
var viewport: SubViewport
var camera: Camera3D
var material: ShaderMaterial


func check(condition: bool, description: String) -> void:
	if not condition:
		errors += 1
		push_error("FAIL: " + description)


func _initialize() -> void:
	create_timer(60.0).timeout.connect(func() -> void:
		push_error("FAIL: window lines test timed out")
		quit(1))
	_run.call_deferred()


func _run() -> void:
	_build()
	var colors := SeeSawCameraProbe.group_colors(Support.uniform_attention(1.0))
	# A: group 1 on the left half, 2 on the right (no lens).
	var halves := Support.label_image(func(x: int, _y: int) -> int: return 1 if x < 112 else 2)
	SeeSawCameraProbe.set_window_groups(material, "a", halves, colors)
	material.set_shader_parameter("has_result", true)
	material.set_shader_parameter("strength", 1.0)
	for zoom: float in [1.0, 6.0]:
		var image := await _render(zoom)
		var dark := 0
		var blended := 0
		for x in range(80, 145):
			var pixel := image.get_pixel(x, 50)
			if _close(pixel, SeeSawOverlay.PALETTE[1]) or _close(pixel, SeeSawOverlay.PALETTE[2]):
				continue
			if pixel.get_luminance() < 0.25:
				dark += 1
			else:
				blended += 1
		check(dark >= 1 and dark <= 4, "Zoom %d: a thin dark line on the group border (%d dark pixels)" % [zoom, dark])
		check(blended <= 3, "Zoom %d: no soft blended band beside the line (%d in-between pixels)" % [zoom, blended])
		check(_close(image.get_pixel(40, 50), SeeSawOverlay.PALETTE[1]) and _close(image.get_pixel(184, 50), SeeSawOverlay.PALETTE[2]),
			"Zoom %d: away from the border, each group shows its own color" % zoom)

	# Disagreement mode, the same case as the virtual room's lens test: A splits left (0) and right (1); B has
	# the same split under other IDs (5, 3), except that it also puts the top of the left half (y < 100) into 3.
	var a_map := Support.label_image(func(x: int, _y: int) -> int: return 0 if x < 112 else 1)
	var b_map := Support.label_image(func(x: int, y: int) -> int: return 3 if x >= 112 or y < 100 else 5)
	var aligned := SeeSawOverlay.align_groups(a_map, b_map)
	SeeSawCameraProbe.set_window_groups(material, "a", a_map, colors)
	SeeSawCameraProbe.set_window_groups(material, "b", b_map, SeeSawCameraProbe.group_colors(Support.uniform_attention(1.0), aligned.b_to_a))
	material.set_shader_parameter("b_to_a", aligned.b_to_a)
	material.set_shader_parameter("has_b", true)
	material.set_shader_parameter("lens_center", Vector2(0.5, 0.5))
	material.set_shader_parameter("lens_radius", 0.32)
	material.set_shader_parameter("disagreement", true)
	var lens := await _render(1.0)
	_save(lens, "window_disagreement")
	check(_close(lens.get_pixel(90, 80), SeeSawOverlay.PALETTE[1]), "The disagreeing part shows B in the matched A color: %s" % lens.get_pixel(90, 80))
	var right_edge := _bright_run(lens, Vector2i(100, 80), Vector2i(1, 0), 25)
	var bottom_edge := _bright_run(lens, Vector2i(88, 88), Vector2i(0, 1), 25)
	check(right_edge >= 2 and right_edge <= 5, "The disagreeing part's edge against agreeing A is outlined (%d bright pixels)" % right_edge)
	check(bottom_edge >= 2 and bottom_edge <= 5, "The disagreeing part's edge against agreeing B is outlined (%d bright pixels)" % bottom_edge)
	check(_bright_run(lens, Vector2i(100, 135), Vector2i(1, 0), 25) == 0, "Where A and B change group at the same place and agree on both sides, no outline")
	check(_close(lens.get_pixel(20, 135), SeeSawOverlay.PALETTE[0]), "Outside the lens, A is unchanged")
	print("Window line checks: %s" % ("PASS" if errors == 0 else "FAIL (%d)" % errors))
	quit(0 if errors == 0 else 1)


func _build() -> void:
	viewport = SubViewport.new()
	viewport.size = Vector2i(SIZE, SIZE)
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = GREY
	var world := WorldEnvironment.new()
	world.environment = environment
	viewport.add_child(world)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.position = Vector3(0, 0, 1)
	viewport.add_child(camera)
	var shader := Shader.new()
	shader.code = SeeSawCameraProbe.WINDOW_SHADER
	material = ShaderMaterial.new()
	material.shader = shader
	var quad := MeshInstance3D.new()
	var mesh := QuadMesh.new()
	mesh.size = Vector2(1, 1)
	quad.mesh = mesh
	quad.material_override = material
	viewport.add_child(quad)


## Renders with the quad filling the view (zoom 1) or magnified around (0.5, 0.25) of the window.
func _render(zoom: float) -> Image:
	camera.size = 1.0 / zoom
	camera.position = Vector3(0.0, 0.25, 1.0) if zoom > 1.0 else Vector3(0, 0, 1)
	for i in range(3):
		await process_frame
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	image.convert(Image.FORMAT_RGBA8)
	return image


func _close(a: Color, b: Color, tolerance := 0.03) -> bool:
	return absf(a.r - b.r) < tolerance and absf(a.g - b.g) < tolerance and absf(a.b - b.b) < tolerance


func _bright_run(image: Image, start: Vector2i, step: Vector2i, steps: int) -> int:
	var count := 0
	for i in range(steps):
		var at := start + step * i
		if image.get_pixel(at.x, at.y).get_luminance() > 0.85:
			count += 1
	return count


func _save(image: Image, name: String) -> void:
	var folder := OS.get_environment("SEESAW_EVIDENCE_DIR")
	if not folder.is_empty():
		DirAccess.make_dir_recursive_absolute(folder)
		image.save_png(folder.path_join(name + ".png"))
