class_name SeeSawOverlay
extends Node
## B1 overlay controller (owner: Biswarup). Owns the overlay ShaderMaterial and everything the
## other subsystems may do to it. See docs/overlay.md for the wiring.
##
##   apply_response(response, context) -> String   Gloria: apply a validated /probe response.
##                                                  "" = applied (acknowledge applied=true),
##                                                  otherwise the reason it was refused.
##   set_aim_hit(hit)                               Gloria: MainXR.aim_updated, every frame.
##   register_surfaces(root)                        Which meshes get painted and depth-mirrored.
##   set_lens(center, normal, radius, enabled)      Yernur: the world-space comparison lens.
##   set_model_ids(a, b)                            Which model fills slot A (outside) and B (inside the lens).
##   set_disagreement(enabled)                      Yernur: optional lens mode, B only where it disagrees with A.
##   alignment()                                    How B's groups line up with A's (for the lens label).
##   reset()                                        Scene change / session reset: clear the overlay.
##
## Slot A shows everywhere except inside the lens; slot B shows inside it. Each slot keeps its own saved
## capture, because a model's last applied result can come from an earlier probe than the other's.
##
## A response always binds to the capture that produced it: the view, projection and depth map
## come from `context` (the saved CaptureSnapshot values), never from the live headset.

signal layer_applied(slot: StringName, probe_id: String)
signal layer_cleared(slot: StringName)
signal aim_group_changed(slot: StringName, group: int)

const SURFACE_GROUP := &"seesaw_surface"
const OVERLAY_SHADER := preload("res://shaders/seesaw_overlay.gdshader")
const SIZE := 224
const GROUPS := 8
const SLOT_A := &"a"
const SLOT_B := &"b"
const SLOTS: Array[StringName] = [SLOT_A, SLOT_B]

## Discrete group colors (sRGB), identical to the shader's defaults. Group IDs are unsupervised
## cluster IDs, not object classes.
const PALETTE: Array[Color] = [
	Color(0.902, 0.624, 0.000), Color(0.337, 0.706, 0.914), Color(0.000, 0.620, 0.451), Color(0.941, 0.894, 0.259),
	Color(0.000, 0.447, 0.698), Color(0.835, 0.369, 0.000), Color(0.800, 0.475, 0.655), Color(0.600, 0.600, 0.600),
]

@export_range(0.0, 1.0) var overlay_alpha := 0.62: set = _set_overlay_alpha
@export_range(0.0, 1.0) var min_brightness := 0.30: set = _set_min_brightness
@export_range(0.0, 1.0) var highlight_mix := 0.45: set = _set_highlight_mix
## Constant and slope-scaled part of the capture-depth bias (see the shader). The CPU test used for
## the aimed-group highlight reads the same values.
@export var depth_bias := 0.02: set = _set_depth_bias
@export var depth_slope_bias := 1.5: set = _set_depth_slope_bias
@export_range(0.02, 1.0) var min_incidence_cos := 0.12: set = _set_min_incidence_cos
## Model shown outside the lens (slot A) and inside it (slot B). A response result is applied to the
## slot whose model ID it carries; a response with any other model is refused as a whole. B stays empty ("")
## until the team has chosen model B (decision on 1 Dec).
@export var model_a_id := "dino_vits16"
@export var model_b_id := ""

var _material: ShaderMaterial
var _layers := {}
var _aim_point := Vector3.ZERO
var _aim_normal := Vector3.ZERO
var _aim_valid := false
var _lens := {"center": Vector3.ZERO, "normal": Vector3(0, 0, 1), "radius": 0.15, "enabled": false}
var _disagreement := false
var _alignment := {"ready": false, "b_to_a": PackedInt32Array([0, 1, 2, 3, 4, 5, 6, 7]), "agreement": 0.0}


func _ready() -> void:
	material()


## The shared overlay material, created on first use.
func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = OVERLAY_SHADER
		_material.set_shader_parameter("palette", PackedColorArray(PALETTE))
		# Compatibility works on sRGB values directly; Forward+ and Mobile on linear ones.
		var linear_pipeline := RenderingServer.get_current_rendering_method() != "gl_compatibility"
		_material.set_shader_parameter("brightness_gamma", 2.2 if linear_pipeline else 1.0)
		for slot in SLOTS:
			_material.set_shader_parameter("valid_" + slot, false)
			_material.set_shader_parameter("attention_" + slot, _full_attention())
			_material.set_shader_parameter("aim_group_" + slot, -1)
		_push_lens()
		_push_disagreement()
		_material.set_shader_parameter("overlay_alpha", overlay_alpha)
		_material.set_shader_parameter("min_brightness", min_brightness)
		_material.set_shader_parameter("highlight_mix", highlight_mix)
		_material.set_shader_parameter("depth_bias", depth_bias)
		_material.set_shader_parameter("depth_slope_bias", depth_slope_bias)
		_material.set_shader_parameter("min_incidence_cos", min_incidence_cos)
	return _material


## Marks every MeshInstance3D below `root` as a painted and depth-mirrored surface.
## Returns how many meshes were registered. Call again after adding meshes.
func register_surfaces(root: Node) -> int:
	var count := 0
	for node in _meshes_below(root):
		node.add_to_group(SURFACE_GROUP)
		node.material_overlay = material()
		count += 1
	return count


func unregister_surfaces(root: Node) -> void:
	for node in _meshes_below(root):
		node.remove_from_group(SURFACE_GROUP)
		node.material_overlay = null


func _meshes_below(root: Node) -> Array[MeshInstance3D]:
	var found: Array[MeshInstance3D] = []
	var pending: Array[Node] = [root]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		if node is MeshInstance3D:
			found.append(node)
		pending.append_array(node.get_children())
	return found


func has_layer(slot: StringName = SLOT_A) -> bool:
	return _layers.has(slot)


## Which capture and model a slot currently shows, for the HUD. Empty when nothing is applied.
func layer_info(slot: StringName = SLOT_A) -> Dictionary:
	if not _layers.has(slot):
		return {}
	var layer: Dictionary = _layers[slot]
	return {"probe_id": layer.probe_id, "model_id": layer.model_id, "capture_id": layer.capture_id}


## Applies a validated /probe response (the probe client's result_ready signal) to the overlay.
## `context` is the capture context the client saved with the request: view, projection, depth.
## All results are checked before anything is applied, so a refused response changes nothing and
## the previous overlay stays. Returns "" on success, else the reason.
func apply_response(response: Dictionary, context: Dictionary) -> String:
	var results: Variant = response.get("results")
	if not results is Array or results.is_empty():
		return "Response has no results"
	var staged := {}
	for item: Variant in results:
		if not item is Dictionary:
			return "Result entry is not an object"
		var slot := _slot_for_model(str(item.get("model_id", "")))
		if slot == &"":
			# Refuse rather than half-apply: the client acknowledges every model of a response as
			# applied, and the matching history must only follow what is really on screen.
			return "No overlay slot for model '%s'" % str(item.get("model_id", ""))
		var built: Variant = _build_layer(item.get("labels"), item.get("attention_norm"), context)
		if built is String:
			return built
		built["probe_id"] = str(response.get("probe_id", ""))
		built["model_id"] = str(item.get("model_id", ""))
		staged[slot] = built
	for slot: StringName in staged:
		_install_layer(slot, staged[slot])
	return ""


## Lower-level entry used by the tests and by anything that has the pieces separately.
func apply_labels(slot: StringName, labels: Image, attention_norm: Array, context: Dictionary, probe_id := "", model_id := "") -> String:
	if slot not in SLOTS:
		return "Unknown overlay slot"
	var built: Variant = _build_layer(labels, attention_norm, context)
	if built is String:
		return built
	built["probe_id"] = probe_id
	built["model_id"] = model_id
	_install_layer(slot, built)
	return ""


func clear(slot: StringName = SLOT_A) -> void:
	if not _layers.has(slot):
		return
	_layers.erase(slot)
	material().set_shader_parameter("valid_" + slot, false)
	material().set_shader_parameter("aim_group_" + slot, -1)
	_update_alignment()
	layer_cleared.emit(slot)


## Scene or session reset: remove every layer and the aim state.
func reset() -> void:
	for slot: StringName in _layers.keys():
		clear(slot)
	_aim_valid = false


func _slot_for_model(model_id: String) -> StringName:
	if model_id.is_empty():
		return &""
	if model_id == model_a_id:
		return SLOT_A
	if model_id == model_b_id:
		return SLOT_B
	return &""


## Sets the models shown outside (A) and inside (B) the lens. Changing a model clears its slot,
## because the old result belongs to the previous model.
func set_model_ids(a: String, b: String) -> void:
	if a != model_a_id:
		clear(SLOT_A)
	if b != model_b_id:
		clear(SLOT_B)
	model_a_id = a
	model_b_id = b


## The comparison lens: a disc in world space, `normal` its plane normal (its sign does not matter),
## `radius` in metres. Inside it (as seen from each eye) model B is shown, outside it model A. Cheap
## enough to call every frame while the lens is held. Disabling it shows A everywhere; the B layer is
## kept, so call clear(SLOT_B) when the lens is switched off if a stale B must not reappear later.
func set_lens(center: Vector3, normal: Vector3, radius: float, enabled: bool) -> void:
	if not center.is_finite() or not normal.is_finite() or normal.length_squared() < 0.0001 or not is_finite(radius):
		push_warning("SeeSawOverlay.set_lens: ignoring a non-finite or degenerate lens")
		return
	_lens = {"center": center, "normal": normal.normalized(), "radius": maxf(radius, 0.0), "enabled": enabled}
	_push_lens()


func lens_state() -> Dictionary:
	return _lens.duplicate()


## Optional lens mode: inside the lens, B is painted only where its grouping disagrees with A's, in the
## color of the A group it was matched to; where they agree the lens stays clear. Needs A and B from the
## same capture (see alignment()); until then the lens shows B as usual. Outside the lens nothing changes.
func set_disagreement(enabled: bool) -> void:
	_disagreement = enabled
	_push_disagreement()


func disagreement_enabled() -> bool:
	return _disagreement


## How B's groups line up with A's: ready only when both slots hold a result of the same capture.
## b_to_a[i] = the A group that B group i overlaps most (optimal one-to-one overlap);
## agreement = share of the label map's pixels where B's matched group equals A's group (0..1).
func alignment() -> Dictionary:
	return _alignment.duplicate()


func _update_alignment() -> void:
	var a: Dictionary = _layers.get(SLOT_A, {})
	var b: Dictionary = _layers.get(SLOT_B, {})
	if a.is_empty() or b.is_empty() or str(a.capture_id).is_empty() or a.capture_id != b.capture_id:
		_alignment = {"ready": false, "b_to_a": PackedInt32Array([0, 1, 2, 3, 4, 5, 6, 7]), "agreement": 0.0}
	else:
		_alignment = align_groups(a.labels, b.labels)
		_alignment["ready"] = true
	_push_disagreement()


## Matches B's groups to A's by pixel overlap of two label maps of the same capture. Maximum-weight one-to-one:
## ties choose the lexicographically first mapping, including empty groups.
static func align_groups(labels_a: Image, labels_b: Image) -> Dictionary:
	var a := labels_a.get_data()
	var b := labels_b.get_data()
	var overlap := PackedInt32Array()
	overlap.resize(GROUPS * GROUPS) # [b * GROUPS + a]
	for i in a.size():
		overlap[b[i] * GROUPS + a[i]] += 1
	# Exact maximum-overlap assignment. 256 states instead of 8! permutations.
	var scores := PackedInt32Array()
	var choices := PackedInt32Array()
	scores.resize(1 << GROUPS)
	scores.fill(-1)
	choices.resize(1 << GROUPS)
	scores[0] = 0
	for mask in range(1, 1 << GROUPS):
		var count := 0
		for bit in GROUPS:
			if mask & (1 << bit):
				count += 1
		var gb := GROUPS - count
		for ga in GROUPS:
			if not (mask & (1 << ga)):
				continue
			var score := overlap[gb * GROUPS + ga] + scores[mask ^ (1 << ga)]
			if score > scores[mask]:
				scores[mask] = score
				choices[mask] = ga
	var b_to_a := PackedInt32Array()
	var remaining := (1 << GROUPS) - 1
	for gb in GROUPS:
		var ga := choices[remaining]
		b_to_a.append(ga)
		remaining ^= 1 << ga
	return {"b_to_a": b_to_a, "agreement": float(scores[(1 << GROUPS) - 1]) / maxf(a.size(), 1.0)}


func _push_disagreement() -> void:
	if _material == null:
		return
	_material.set_shader_parameter("disagreement_mode", _disagreement and _alignment.ready)
	_material.set_shader_parameter("b_to_a", _alignment.b_to_a)


func _push_lens() -> void:
	if _material == null:
		return
	_material.set_shader_parameter("lens_enabled", _lens.enabled)
	_material.set_shader_parameter("lens_center", _lens.center)
	_material.set_shader_parameter("lens_normal", _lens.normal)
	_material.set_shader_parameter("lens_radius", _lens.radius)


func _build_layer(labels: Variant, attention: Variant, context: Dictionary) -> Variant:
	if not labels is Image or labels.is_empty() or labels.get_size() != Vector2i(SIZE, SIZE) or labels.get_format() != Image.FORMAT_L8:
		return "Labels must be a 224 x 224 8-bit grayscale image"
	for value in labels.get_data():
		if value >= GROUPS:
			return "Label outside 0..7"
	if not attention is Array or attention.size() != GROUPS:
		return "Attention must hold eight values"
	var weights := PackedFloat32Array()
	for value: Variant in attention:
		if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(value)):
			return "Attention contains a non-finite value"
		weights.append(clampf(float(value), 0.0, 1.0))
	# Refuse projection without real capture depth: painting without it would also paint surfaces
	# the capture camera could not see.
	if not context.get("depth_available", false):
		return "Capture has no depth map; surface projection refused"
	var depth: Variant = context.get("depth")
	if not depth is Image or depth.is_empty() or depth.get_size() != Vector2i(SIZE, SIZE) or depth.get_format() != Image.FORMAT_RF:
		return "Capture depth must be a 224 x 224 RF image"
	var view: Variant = context.get("view")
	var projection: Variant = context.get("projection")
	if typeof(view) != TYPE_TRANSFORM3D or typeof(projection) != TYPE_PROJECTION:
		return "Capture context lacks its saved view and projection"
	if not (view as Transform3D).is_finite():
		return "Capture view is not finite"
	return {
		"labels": labels.duplicate(), "depth": depth.duplicate(), "attention": weights,
		"view": view, "projection": projection, "capture_id": str(context.get("capture_id", "")),
	}


func _install_layer(slot: StringName, layer: Dictionary) -> void:
	_layers[slot] = layer
	var m := material()
	var view: Transform3D = layer.view
	var projection: Projection = layer.projection
	m.set_shader_parameter("labels_" + slot, ImageTexture.create_from_image(layer.labels))
	m.set_shader_parameter("depth_" + slot, ImageTexture.create_from_image(layer.depth))
	m.set_shader_parameter("cap_view_" + slot, Projection(view))
	m.set_shader_parameter("cap_proj_" + slot, projection)
	m.set_shader_parameter("cap_pos_" + slot, view.affine_inverse().origin)
	m.set_shader_parameter("attention_" + slot, layer.attention)
	m.set_shader_parameter("valid_" + slot, true)
	_update_alignment()
	layer_applied.emit(slot, layer.probe_id)
	_refresh_aim()


## Client-side aimed-group highlight (A5). `hit` is MainXR.aim_updated's dictionary:
## {position: [x, y, z], normal: [x, y, z]}, or empty for "aiming at nothing".
## Cheap enough to call every frame; no new probe is needed.
func set_aim_hit(hit: Dictionary) -> void:
	_aim_valid = false
	if hit.has("position"):
		var p: Variant = hit["position"]
		if p is Array and p.size() == 3:
			_aim_point = Vector3(p[0], p[1], p[2])
			_aim_normal = Vector3.ZERO
			var n: Variant = hit.get("normal")
			if n is Array and n.size() == 3:
				_aim_normal = Vector3(n[0], n[1], n[2])
			_aim_valid = _aim_point.is_finite()
	_refresh_aim()


func _refresh_aim() -> void:
	for slot in SLOTS:
		var group := group_at_point(slot, _aim_point, _aim_normal) if _aim_valid else -1
		material().set_shader_parameter("aim_group_" + slot, group)
		if not _layers.has(slot):
			continue
		var previous: int = _layers[slot].get("aim", -2)
		_layers[slot]["aim"] = group
		if group != previous:
			aim_group_changed.emit(slot, group)


## The group a world point falls into according to the slot's saved capture, or -1 when the point
## is outside that capture's frustum or was hidden from the capture camera. CPU mirror of the shader.
func group_at_point(slot: StringName, point: Vector3, normal := Vector3.ZERO) -> int:
	if not _layers.has(slot):
		return -1
	var layer: Dictionary = _layers[slot]
	var view: Transform3D = layer.view
	var projection: Projection = layer.projection
	var camera_space := view * point
	var depth := -camera_space.z
	var clip := projection * Vector4(camera_space.x, camera_space.y, camera_space.z, 1.0)
	if clip.w <= 0.0 or depth <= 0.0:
		return -1
	var ndc := Vector3(clip.x, clip.y, clip.z) / clip.w
	if absf(ndc.x) > 1.0 or absf(ndc.y) > 1.0 or absf(ndc.z) > 1.0:
		return -1
	var uv := Vector2(ndc.x * 0.5 + 0.5, 0.5 - ndc.y * 0.5)
	var px := clampi(int(floorf(uv.x * SIZE)), 0, SIZE - 1)
	var py := clampi(int(floorf(uv.y * SIZE)), 0, SIZE - 1)
	var captured: float = (layer.depth as Image).get_pixel(px, py).r
	var texel := 2.0 * depth / (projection.y.y * SIZE)
	var incidence := 1.0
	if normal != Vector3.ZERO:
		var to_capture := (view.affine_inverse().origin - point).normalized()
		incidence = clampf(absf(normal.normalized().dot(to_capture)), min_incidence_cos, 1.0)
	var tan_incidence := sqrt(1.0 - incidence * incidence) / incidence
	if depth > captured + depth_bias + depth_slope_bias * texel * tan_incidence:
		return -1
	return displayed_group(layer.labels, uv)


func _set_overlay_alpha(value: float) -> void:
	overlay_alpha = value
	_push("overlay_alpha", value)

func _set_min_brightness(value: float) -> void:
	min_brightness = value
	_push("min_brightness", value)

func _set_highlight_mix(value: float) -> void:
	highlight_mix = value
	_push("highlight_mix", value)

func _set_depth_bias(value: float) -> void:
	depth_bias = value
	_push("depth_bias", value)

func _set_depth_slope_bias(value: float) -> void:
	depth_slope_bias = value
	_push("depth_slope_bias", value)

func _set_min_incidence_cos(value: float) -> void:
	min_incidence_cos = value
	_push("min_incidence_cos", value)

func _push(parameter: StringName, value: Variant) -> void:
	if _material != null:
		_material.set_shader_parameter(parameter, value)


func _full_attention() -> PackedFloat32Array:
	var all := PackedFloat32Array()
	all.resize(GROUPS)
	all.fill(1.0)
	return all


## CPU counterpart of seesaw_groups.gdshaderinc: select the group actually painted.
## Raw labels remain untouched for overlap statistics and temporal matching.
static func displayed_group(labels: Image, uv: Vector2) -> int:
	var size := labels.get_size()
	var t := uv * Vector2(size) - Vector2(0.5, 0.5)
	var base := Vector2i(floori(t.x), floori(t.y))
	var f := t - Vector2(base)
	var shares := PackedFloat64Array()
	shares.resize(GROUPS)
	for y in range(-2, 4):
		for x in range(-2, 4):
			var at := (base + Vector2i(x, y)).clamp(Vector2i.ZERO, size - Vector2i.ONE)
			var group := clampi(roundi(labels.get_pixelv(at).r * 255.0), 0, GROUPS - 1)
			var d := Vector2(x, y) - f
			shares[group] += exp(-d.length_squared() / (2.0 * 0.9 * 0.9))
	var best := 0
	for group in range(1, GROUPS):
		if shares[group] > shares[best]:
			best = group
	return best
