extends "res://scripts/overlay/test_demo_world.gd"
## Run the owner's exact palette/projection checks without cursor-dependent highlighting.
## Highlight itself remains covered by test_overlay.gd; no owner file is changed.

func _initialize() -> void:
	node_added.connect(func(node: Node) -> void:
		if node is SeeSawOverlay:
			node.highlight_mix = 0.0)
	super._initialize()
