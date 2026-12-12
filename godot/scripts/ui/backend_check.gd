class_name SeeSawBackendCheck
extends Node
## Asks the sidecar's /health: the primary address first, then the fallback only if the primary did not
## answer. One `finished` per start: ok with the parsed answer and the address that gave it, or not ok once
## both were tried. Used by the start menu and both modes, so they report the backend the same way.
##   var check := SeeSawBackendCheck.new(); add_child(check)
##   check.finished.connect(func(ok, parsed, endpoint): ...)
##   check.start(primary_probe_url, fallback_probe_url)

signal finished(ok: bool, parsed: Dictionary, endpoint: String)

var running := false
var tried: Array[String] = []
var _queue: Array[String] = []
var _timeout := 5.0
var _started_usec := 0


func start(primary: String, fallback: String, timeout_s := 5.0) -> void:
	if running:
		return
	running = true
	_started_usec = Time.get_ticks_usec()
	_timeout = timeout_s
	tried = []
	_queue = [primary]
	if not fallback.is_empty() and fallback != primary:
		_queue.append(fallback)
	_next()


func _next() -> void:
	if _queue.is_empty():
		SeeSawSession.forget_health()
		running = false
		_log(false, tried[0] if not tried.is_empty() else "-")
		finished.emit(false, {}, tried[0] if not tried.is_empty() else "")
		return
	var base: String = _queue.pop_front()
	tried.append(base)
	var request := HTTPRequest.new()
	request.timeout = _timeout
	add_child(request)
	request.request_completed.connect(func(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
		request.queue_free()
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8()) if result == HTTPRequest.RESULT_SUCCESS and code == 200 else null
		if parsed is Dictionary and parsed.get("models") is Array:
			running = false
			_log(true, base)
			finished.emit(true, parsed, base)
		else:
			_next())
	if request.request(health_url(base)) != OK:
		request.queue_free()
		_next.call_deferred()


## Lab log: how long the check took and which address answered.
func _log(ok: bool, address: String) -> void:
	SeeSawLabLog.event("backend_check", {"ok": ok, "ms": "%.0f" % ((Time.get_ticks_usec() - _started_usec) / 1000.0),
		"address": address, "tried": tried.size()})


## "http://host:port/health" from "http://host:port/probe".
static func health_url(base: String) -> String:
	return base.trim_suffix("/probe") + "/health"


## "Backend not reachable (cable 127.0.0.1:8765, Wi-Fi 10.5.5.102:8765)": every address tried, named by link.
static func failure_message(primary: String, fallback: String) -> String:
	var parts := PackedStringArray()
	for endpoint in [primary, fallback]:
		if endpoint.is_empty():
			continue
		var address := SeeSawInfoCard.host(endpoint)
		var loopback := address.begins_with("127.") or address.begins_with("localhost")
		parts.append("%s %s" % ["cable" if loopback else "Wi-Fi", address])
	return "Backend not reachable (%s)" % ", ".join(parts)
