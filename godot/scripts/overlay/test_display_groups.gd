extends SceneTree
var errors := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		errors += 1
		push_error(message)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	# A case where greedy assignment loses 7 of 25 pixels.
	var a := Image.create(25, 1, false, Image.FORMAT_L8)
	var b := a.duplicate()
	for x in 25:
		a.set_pixel(x, 0, Color8(1 if x >= 9 and x < 17 else 0, 0, 0))
		b.set_pixel(x, 0, Color8(1 if x >= 17 else 0, 0, 0))
	var match := SeeSawOverlay.align_groups(a, b)
	check(is_equal_approx(match.agreement, 16.0 / 25.0), "Assignment must maximize overlap")
	check(match.b_to_a[0] == 1 and match.b_to_a[1] == 0, "Optimal permutation")
	var identical := SeeSawOverlay.align_groups(a, a)
	check(identical.agreement == 1.0, "Identical maps agree completely")
	check(identical == SeeSawOverlay.align_groups(a, a), "Ties are deterministic")

	# Run the production include on the GPU and compare against CPU pointing.
	var labels := Image.create(224, 224, false, Image.FORMAT_L8)
	for y in 224:
		for x in 224:
			var g := 1 if x > y else 0
			if x > 150:
				g = 2 if y > 100 else 3
			labels.set_pixel(x, y, Color8(g, 0, 0))
	labels.set_pixel(20, 100, Color8(7, 0, 0))
	check(SeeSawOverlay.displayed_group(labels, Vector2(20.5, 100.5) / 224.0) == 0, "Isolated texel follows displayed surrounding group")
	var viewport := SubViewport.new()
	viewport.size = Vector2i(224, 224)
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var rect := ColorRect.new()
	rect.size = Vector2(224, 224)
	var shader := Shader.new()
	shader.code = 'shader_type canvas_item; render_mode unshaded; uniform sampler2D label_map : filter_nearest;\n#include "res://shaders/seesaw_groups.gdshaderinc"\nvoid fragment() { LayerSample s = sample_labels(label_map, UV); COLOR = vec4(vec3(float(s.g1) / 255.0), 1.0); }'
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("label_map", ImageTexture.create_from_image(labels))
	rect.material = material
	viewport.add_child(rect)
	await process_frame
	await RenderingServer.frame_post_draw
	var rendered := viewport.get_texture().get_image()
	for y in range(0, 224, 3):
		for x in range(0, 224, 3):
			var cpu := SeeSawOverlay.displayed_group(labels, Vector2(x + 0.5, y + 0.5) / 224.0)
			var gpu := roundi(rendered.get_pixel(x, y).r * 255.0)
			check(cpu == gpu, "CPU/GPU group mismatch at %s: %d != %d" % [Vector2i(x, y), cpu, gpu])
	viewport.queue_free()
	print("Display and assignment checks: %s" % ("PASS" if errors == 0 else "FAIL"))
	quit(0 if errors == 0 else 1)
