extends RefCounted
## Shared release settings. CLI overrides environment, which overrides project defaults.
const MODEL_A := "dino_vits16"
const MODEL_B := "dinov2_vits14"

static func endpoint() -> String:
	var value: String = ProjectSettings.get_setting_with_override("seesaw/endpoint")
	if not OS.get_environment("SEESAW_ENDPOINT").is_empty():
		value = OS.get_environment("SEESAW_ENDPOINT")
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--endpoint="):
			value = argument.trim_prefix("--endpoint=")
	return value.trim_suffix("/")

static func backend_mode() -> String:
	var args := OS.get_cmdline_user_args()
	if "--g2-mock" in args and "--g2-real" in args:
		return "invalid"
	if "--g2-mock" in args:
		return "mock"
	if "--g2-real" in args:
		return "real"
	var value: String = ProjectSettings.get_setting_with_override("seesaw/backend_mode")
	if not OS.get_environment("SEESAW_BACKEND_MODE").is_empty():
		value = OS.get_environment("SEESAW_BACKEND_MODE")
	return value

static func health_error(data: Variant, mode: String) -> String:
	if mode not in ["real", "mock"]:
		return "Select real or mock backend mode"
	if not data is Dictionary or data.get("status") != "ok" or data.get("mode") != mode:
		return "Backend unavailable or wrong mode; capture to retry"
	if not data.get("models") is Array:
		return "Invalid backend model list"
	var models: Array = data.models
	# Both final models are mandatory; extra or duplicate candidates are not a release configuration.
	if models.size() != 2 or MODEL_A not in models or MODEL_B not in models:
		return "Backend must serve A dino_vits16 and B dinov2_vits14"
	return ""
