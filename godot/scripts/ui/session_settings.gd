class_name SeeSawSession
extends RefCounted
## Settings that last for one app session, across rooms and modes (statics, like SeeSawLauncher.room):
## the group count, the lens size and distance, the disagreement mode and the real world's paint strength.
## The lens itself is never stored: it starts off every time a mode opens, so model B only runs when asked.
## Also remembers which first-entry hints were shown and the last /health answer, so a mode opened right
## after the start menu knows the backend at once.

static var groups: Variant = "auto"   # "auto" or a fixed count 2..8, as sent with each probe
static var lens_radius := -1.0        # -1 = the mode's own default
static var lens_distance := -1.0      # -1 = the mode's own default
static var window_lens_radius := -1.0 # the real world's lens, in window units (not metres): kept apart
static var disagreement := false
static var paint_strength := 0.6

static var _hints_shown := {}
static var _health := {}
static var _health_msec := 0


## True the first time `mode` ("virtual" or "real") asks in this session, then false.
static func hint_due(mode: String) -> bool:
	if _hints_shown.has(mode):
		return false
	_hints_shown[mode] = true
	return true


static func remember_health(parsed: Dictionary, endpoint: String) -> void:
	_health = {"parsed": parsed.duplicate(true), "endpoint": endpoint}
	_health_msec = Time.get_ticks_msec()


## A failed live check invalidates a previous success across modes.
static func forget_health() -> void:
	_health = {}
	_health_msec = 0


## The last /health answer and its address, within max_age_s; else {}.
static func fresh_health(max_age_s := 60.0) -> Dictionary:
	if _health.is_empty() or Time.get_ticks_msec() - _health_msec > max_age_s * 1000.0:
		return {}
	return _health


## A stored value clamped to a mode's range; `fallback` when it was never set (negative).
static func clamped(value: float, low: float, high: float, fallback: float) -> float:
	return fallback if value < 0.0 else clampf(value, low, high)


static func reset() -> void:
	groups = "auto"
	lens_radius = -1.0
	lens_distance = -1.0
	window_lens_radius = -1.0
	disagreement = false
	paint_strength = 0.6
	_hints_shown = {}
	_health = {}
	_health_msec = 0
