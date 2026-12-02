class_name SeeSawProps
extends RefCounted
## Loads the CC0 props of the demo scenes (godot/assets/props, fetched by tools/fetch_props.py) and puts them
## into a scene: sized, resting on the floor or centred, with collision on the real mesh so the aim ray, the
## capture depth and the test oracles all see the same surface.
##
## Props face +Z in their own space (a sofa's front looks towards +Z). `yaw_deg` turns them about +Y:
## 0 faces +Z, 180 faces -Z, 90 faces +X, -90 faces -X.

const PATH := "res://assets/props/%s/%s_1k.gltf"
const COLLISION_LAYER := 1


static func available(id: String) -> bool:
	return ResourceLoader.exists(PATH % [id, id])


## Returns the placed prop (a Node3D wrapper under `parent`), or null when the asset is not on disk.
## mount "floor": the lowest point rests on position.y, horizontally centred on position.
## mount "center": the middle of the prop is at position (wall decoration, hanging lamps).
## `height` > 0 rescales the prop to that height in metres.
static func place(parent: Node3D, id: String, position: Vector3, yaw_deg := 0.0, mount := "floor", height := 0.0) -> Node3D:
	if not available(id):
		return null
	var scene := load(PATH % [id, id]) as PackedScene
	if scene == null:
		return null
	var wrapper := Node3D.new()
	wrapper.name = id
	var instance := scene.instantiate() as Node3D
	if instance == null:
		wrapper.free()
		return null
	wrapper.add_child(instance)
	var bounds := _bounds(instance)
	if height > 0.0 and bounds.size.y > 0.0:
		instance.scale = Vector3.ONE * (height / bounds.size.y)
		bounds = _bounds(instance)
	var anchor := Vector3(bounds.get_center().x, bounds.position.y if mount == "floor" else bounds.get_center().y, bounds.get_center().z)
	instance.position = -anchor
	wrapper.position = position
	wrapper.rotation.y = deg_to_rad(yaw_deg)
	parent.add_child(wrapper)
	for mesh_instance in meshes_below(instance):
		mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh_instance.create_trimesh_collision()
	return wrapper


static func meshes_below(root: Node) -> Array[MeshInstance3D]:
	var found: Array[MeshInstance3D] = []
	var pending: Array[Node] = [root]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
			found.append(node)
		pending.append_array(node.get_children())
	return found


## Bounding box of every mesh below `node`, in the space of node's parent (so it includes node's own transform).
static func _bounds(node: Node3D) -> AABB:
	var result := AABB()
	var first := true
	for mesh_instance in meshes_below(node):
		var transform := Transform3D.IDENTITY
		var walker: Node = mesh_instance
		while walker != null and walker != node.get_parent():
			if walker is Node3D:
				transform = (walker as Node3D).transform * transform
			walker = walker.get_parent()
		var box := transform * mesh_instance.get_aabb()
		result = box if first else result.merge(box)
		first = false
	return result
