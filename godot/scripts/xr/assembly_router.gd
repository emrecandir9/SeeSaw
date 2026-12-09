extends Node
## Specialize the owner's menu before ready, without editing its scene or script.
## Owner preview tests can opt out; release entry and menu returns use the G3 adapter.
const ReleaseLauncher = preload("res://scripts/xr/release_launcher.gd")
const ReleaseCamera = preload("res://scripts/xr/release_camera.gd")

func _enter_tree() -> void:
	if "--owner-preview" not in OS.get_cmdline_user_args():
		get_tree().node_added.connect(_on_node_added)

func _on_node_added(node: Node) -> void:
	if node.scene_file_path == SeeSawLauncher.PATH:
		node.set_script(ReleaseLauncher)
	elif node.scene_file_path == "res://scenes/CameraProbe.tscn":
		node.set_script(ReleaseCamera)
