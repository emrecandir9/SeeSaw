extends SceneTree
## Renders the room picker's preview pictures (owner: Yernur): one 640x360 view per DemoWorld scenario, from its
## start position, saved to godot/assets/previews/<scenario>.png. Rerun after a scene changes. Needs the props
## (python tools/fetch_props.py) and a window (not --headless):
##   godot --path godot --script res://scripts/ui/render_room_previews.gd

const SIZE := Vector2i(640, 360)
const FOLDER := "res://assets/previews"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FOLDER))
	var viewport := SubViewport.new()
	viewport.size = SIZE
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	for scenario in SeeSawSceneBuilder.NAMES:
		var demo: SeeSawDemoWorld = load("res://scenes/DemoWorld.tscn").instantiate()
		demo.scenario = scenario
		viewport.add_child(demo)
		var camera := Camera3D.new()
		camera.fov = 70.0
		demo.add_child(camera)
		camera.current = true
		# A little above head height and tilted down, so the floor and the furniture both show.
		camera.global_transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(-8.0), deg_to_rad(demo.start_yaw_deg), 0.0)), demo.start_position + Vector3(0, 0.15, 0))
		for _i in range(20):
			await process_frame
		await RenderingServer.frame_post_draw
		var path := "%s/%s.png" % [FOLDER, scenario]
		var image := viewport.get_texture().get_image()
		image.save_png(ProjectSettings.globalize_path(path))
		print("%s: %s, %d props missing" % [scenario, path, demo.missing_props.size()])
		demo.queue_free()
		await process_frame
	quit(0)
