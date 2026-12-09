extends "res://scripts/ui/launcher.gd"
## Gloria's release adapter. All menu visuals, hit tests and controls stay inherited.
const Settings = preload("res://scripts/network/runtime_settings.gd")

func select(index: int) -> void:
	if index < 0 or index >= MODES.size():
		return
	var scene: String = "res://scenes/MainXR.tscn" if index == 0 else MODES[index].scene
	selected.emit(scene)
	if change_scene:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_tree().change_scene_to_file.call_deferred(scene)

func _check_backend() -> void:
	var request := HTTPRequest.new()
	request.timeout = 3.0
	request.max_redirects = 0
	request.body_size_limit = 65536
	add_child(request)
	request.request_completed.connect(func(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
		request.queue_free()
		var data: Variant = JSON.parse_string(body.get_string_from_utf8()) if result == HTTPRequest.RESULT_SUCCESS and code == 200 else null
		var reason := Settings.health_error(data, Settings.backend_mode())
		var lines := _status.text.split("\n")
		lines[1] = "Backend: %s | A DINO v1 / B DINOv2" % Settings.backend_mode() if reason.is_empty() else "Backend: %s | %s" % [reason, Settings.endpoint()]
		_status.text = "\n".join(lines))
	if request.request(Settings.endpoint().trim_suffix("/probe") + "/health") != OK:
		request.queue_free()
		_status.text += "\nCould not start backend check"
