extends "res://scripts/ui/camera_probe.gd"
## Keep the owner's camera flow; use the same release endpoint and mode as virtual mode.
const Settings = preload("res://scripts/network/runtime_settings.gd")

func _ready() -> void:
	super._ready()
	client.endpoint = Settings.endpoint()
	client.allow_mock = Settings.backend_mode() == "mock"
