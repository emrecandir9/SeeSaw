class_name SeeSawLabLog
extends Node
## Lab session log: one node under the root for the whole app run, added by the start menu and every
## ProbeClient (ensure). It prints `seesaw …` lines into the Godot log, which `tools/quest.sh pull-logs` copies
## and `sidecar/tools/summarize_session.py` reads:
##   seesaw session …   once: build, Godot, renderer, device, OS
##   seesaw xr …        refresh rate once the headset reports it (again if it changes)
##   seesaw startup …   engine start to the first frame of the first scene
##   seesaw scene …     every scene change and how long the switch froze the picture
##   seesaw slow_frame … a frame longer than 1.5 refresh intervals, with the last control used before it
##   seesaw event …     named moments from other scripts (event())
## It also keeps recent frame times, so a ProbeClient can ask for the frame rate during a probe (frame_stats()).

const SLOW_FACTOR := 1.5
const KEEP_FRAMES := 4096 # about 34 s at 120 Hz, 57 s at 72 Hz: longer than the 15 s probe timeout
const BUILD_INFO := "res://build_info.gd" # written by `tools/quest.sh build` for the export only, not in git

static var _instance # untyped: the script must load in test projects without Godot's class cache

var refresh_hz := 0.0
var _frames := PackedInt64Array() # frame start times (usec), oldest first
var _last_usec := 0
var _scene_id := 0
var _scene_name := ""
var _started := false
var _last_action := "-"
var _last_action_usec := 0
var _xr_wait_until_usec := 0


## Adds the lab log under the root once; safe to call from any _ready.
static func ensure(tree: SceneTree) -> void:
	if tree == null or is_instance_valid(_instance):
		return
	_instance = load("res://scripts/lab/lab_log.gd").new()
	_instance.name = "SeeSawLabLog"
	tree.root.add_child.call_deferred(_instance)


## The node, or null before ensure() (headless tests without it get "-" fields).
static func get_instance() -> Node:
	return _instance if is_instance_valid(_instance) else null


## `seesaw event=<name> t_ms=<since engine start> scene=<scene> key=value …`
static func event(name: String, fields := {}) -> void:
	var scene: String = _instance._scene_name if is_instance_valid(_instance) else "-"
	print("seesaw event=%s t_ms=%d scene=%s%s" % [name, Time.get_ticks_msec(), scene, format_fields(fields)])


static func format_fields(fields: Dictionary) -> String:
	var text := ""
	for key in fields:
		text += " %s=%s" % [key, str(fields[key]).replace(" ", "_")]
	return text


## Frames that started in [from_usec, to_usec]: count, fps, the longest frame and how many were slow.
## times are frame start times, oldest first; interval_usec is one refresh interval. Each frame is measured from
## the frame before it (even one before the window), and fps is 1 / the mean frame time, so a request shorter
## than a frame still gets a sensible rate.
static func stats_between(times: PackedInt64Array, from_usec: int, to_usec: int, interval_usec: float) -> Dictionary:
	var count := 0
	var gaps := 0
	var total := 0
	var worst := 0
	var slow := 0
	var previous := -1
	for t in times:
		if t < from_usec:
			previous = t
			continue
		if t > to_usec:
			break
		if previous >= 0:
			var gap := t - previous
			gaps += 1
			total += gap
			worst = maxi(worst, gap)
			if gap > interval_usec * SLOW_FACTOR:
				slow += 1
		previous = t
		count += 1
	if gaps == 0 or total <= 0:
		return {}
	return {"frames": count, "fps": gaps * 1000000.0 / total, "worst_frame_ms": worst / 1000.0, "slow_frames": slow}


## Frame statistics between two Time.get_ticks_usec() values, or {} without a lab log.
static func frame_stats(from_usec: int, to_usec: int) -> Dictionary:
	if not is_instance_valid(_instance):
		return {}
	return stats_between(_instance._frames, from_usec, to_usec, _instance.interval_usec())


## One refresh interval in usec: the headset's rate in XR, else the screen's (60 Hz if unknown).
func interval_usec() -> float:
	var hz := refresh_hz
	if hz <= 0.0:
		hz = DisplayServer.screen_get_refresh_rate() if DisplayServer.get_name() != "headless" else 60.0
	return 1000000.0 / (hz if hz > 0.0 else 60.0)


func _ready() -> void:
	process_priority = -1000 # first in each frame, so the frame time is the time between frame starts
	process_mode = Node.PROCESS_MODE_ALWAYS
	var build := "editor_or_unknown" # an editor run, or an APK not built with `tools/quest.sh build`
	if ResourceLoader.exists(BUILD_INFO):
		build = str(load(BUILD_INFO).TEXT).replace(" ", ",")
	var renderer := str(ProjectSettings.get_setting("rendering/renderer/rendering_method.mobile" if OS.has_feature("mobile") else "rendering/renderer/rendering_method"))
	print("seesaw session build=%s godot=%s renderer=%s device=%s os=%s_%s" % [build,
		Engine.get_version_info().string.replace(" ", "_"), renderer, OS.get_model_name().replace(" ", "_"), OS.get_name(),
		OS.get_version().replace(" ", "_")])
	get_tree().node_added.connect(_on_node_added)
	for node in get_tree().root.find_children("*", "XRController3D", true, false):
		_watch_controller(node)
	_xr_wait_until_usec = Time.get_ticks_usec() + 30000000


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var scene := get_tree().current_scene
	var scene_id := scene.get_instance_id() if scene != null else 0
	if not _started and scene != null:
		_started = true
		_scene_id = scene_id
		_scene_name = _name_of(scene)
		print("seesaw startup ms=%d scene=%s" % [Time.get_ticks_msec(), _scene_name])
	elif scene_id != _scene_id and scene != null:
		# change_scene_to_file loads in the gap before this frame: that gap is the switch.
		var from := _scene_name
		_scene_id = scene_id
		_scene_name = _name_of(scene)
		print("seesaw scene name=%s from=%s load_ms=%.1f after=%s t_ms=%d" % [_scene_name, from, (now - _last_usec) / 1000.0,
			_last_action, Time.get_ticks_msec()])
	elif _last_usec > 0 and now - _last_usec > interval_usec() * SLOW_FACTOR:
		print("seesaw slow_frame ms=%.1f scene=%s after=%s ago_ms=%d t_ms=%d" % [(now - _last_usec) / 1000.0, _scene_name,
			_last_action, (now - _last_action_usec) / 1000 if _last_action_usec > 0 else -1, Time.get_ticks_msec()])
	_last_usec = now
	_frames.append(now)
	if _frames.size() > KEEP_FRAMES * 2: # trimmed in chunks, not every frame
		_frames = _frames.slice(_frames.size() - KEEP_FRAMES)
	_check_refresh_rate(now)


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		_note_action("key:" + OS.get_keycode_string(event.keycode))
	elif event is InputEventMouseButton and event.pressed:
		_note_action("mouse:%d" % event.button_index)


func _check_refresh_rate(now: int) -> void:
	var xr := XRServer.find_interface("OpenXR")
	if xr == null or not xr.is_initialized():
		return
	var hz := float(xr.get("display_refresh_rate"))
	if hz > 0.0 and absf(hz - refresh_hz) > 0.5:
		refresh_hz = hz
		print("seesaw xr refresh_hz=%.1f available=%s" % [hz, str(xr.call("get_available_display_refresh_rates")).replace(" ", "")])
	elif refresh_hz <= 0.0 and now > _xr_wait_until_usec:
		_xr_wait_until_usec = now + 30000000
		print("seesaw xr refresh_hz=unknown")


func _on_node_added(node: Node) -> void:
	if node is XRController3D:
		_watch_controller(node)


func _watch_controller(controller: XRController3D) -> void:
	var side := str(controller.tracker).replace("_hand", "")
	controller.button_pressed.connect(func(button: String) -> void: _note_action("%s:%s" % [side, button]))
	var pushed := {"on": false}
	controller.input_vector2_changed.connect(func(input: String, value: Vector2) -> void:
		var on := value.length() > 0.5
		if on and not pushed.on:
			_note_action("%s:%s" % [side, input])
		pushed.on = on)


func _note_action(action: String) -> void:
	_last_action = action
	_last_action_usec = Time.get_ticks_usec()


static func _name_of(scene: Node) -> String:
	return scene.scene_file_path.get_file().get_basename() if not scene.scene_file_path.is_empty() else str(scene.name)
