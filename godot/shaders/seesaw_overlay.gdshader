// See/Saw overlay: projects a capture's 8-group label map onto scene surfaces.
//
// Used as GeometryInstance3D.material_overlay, so it is drawn on top of each surface with
// the main depth buffer (current-view occlusion works as for any opaque surface).
//
// Two models can be shown on the same surfaces. Model A is shown everywhere except inside the
// comparison lens, where model B is shown. The lens is a disc in WORLD space: for each fragment the
// ray from the rendering eye to the fragment is intersected with the lens plane; the fragment is
// inside the lens if that plane lies between eye and fragment and the hit is within the radius. This
// is evaluated per eye, so the disc lines up in both eyes (a screen-space circle would not).
//
// Each layer carries its OWN saved capture (matrices and depth), because a model's last applied
// result may come from an earlier probe than the other model's.
//
// For every fragment:
//   1. transform its world position with the SAVED capture view/projection (never the live camera),
//   2. reject it if it lies outside the capture frustum (soft feathered edge),
//   3. reject it if the capture camera could not see it (capture depth map + slope-scaled bias),
//   4. read the group ID (0..7) from the nearest-sampled label map,
//   5. paint a discrete palette color, scaled by the group's attention, and highlight the aimed group.
//
// Conventions (docs/overlay.md): the capture image and label map have a top-left origin, x right,
// y down. Godot samples textures with uv (0,0) at the first row, so uv = (ndc.x * .5 + .5, .5 - ndc.y * .5).
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, fog_disabled, shadows_disabled;

// Rendering cameras that include render layer 20 show the overlay; the capture cameras
// (cull_mask = layer 1 only) do not, so the model never sees our own painting.
const uint OVERLAY_VISIBLE_BIT = 524288u;

group_uniforms palette;
// Discrete group colors. source_color lets Godot convert them for the active renderer (the
// Compatibility renderer works on sRGB values directly, Forward+ and Mobile on linear ones), so
// the colors look the same everywhere. The controller sets them from SeeSawOverlay.PALETTE.
uniform vec4 palette[8] : source_color;

group_uniforms look;
uniform float overlay_alpha : hint_range(0.0, 1.0) = 0.62;
uniform float min_brightness : hint_range(0.0, 1.0) = 0.30;
uniform float highlight_mix : hint_range(0.0, 1.0) = 0.45;
uniform float highlight_alpha_boost : hint_range(0.0, 1.0) = 0.30;
uniform float feather : hint_range(0.0, 0.25) = 0.025;
// 1.0 on the Compatibility renderer (colors are sRGB values); about 2.2 on Forward+ and Mobile
// (colors are linear), so that attention brightness looks the same on every renderer.
uniform float brightness_gamma : hint_range(1.0, 3.0) = 1.0;
// The last probe's frame: a thin light line where model A's capture view ends (layer A only).
uniform float outline_alpha : hint_range(0.0, 1.0) = 0.45;
uniform float outline_width : hint_range(0.0, 0.05) = 0.006;

group_uniforms occlusion;
uniform float depth_bias = 0.02;        // metres, constant part
uniform float depth_slope_bias = 1.5;   // multiplies texel size * tan(incidence angle)
uniform float min_incidence_cos : hint_range(0.02, 1.0) = 0.12;

group_uniforms layer_a;
uniform bool valid_a = false;
uniform sampler2D labels_a : filter_nearest, repeat_disable;
uniform sampler2D depth_a : filter_nearest, repeat_disable;
uniform mat4 cap_view_a;                // world -> capture camera space
uniform mat4 cap_proj_a;                // capture camera projection
uniform vec3 cap_pos_a;                 // capture camera position (world)
uniform float attention_a[8];           // per-group brightness 0..1 (the response's attention_norm)
uniform int aim_group_a = -1;           // client-side aimed group, -1 = none

group_uniforms layer_b;
uniform bool valid_b = false;
uniform sampler2D labels_b : filter_nearest, repeat_disable;
uniform sampler2D depth_b : filter_nearest, repeat_disable;
uniform mat4 cap_view_b;
uniform mat4 cap_proj_b;
uniform vec3 cap_pos_b;
uniform float attention_b[8];
uniform int aim_group_b = -1;

group_uniforms lens;
uniform bool lens_enabled = false;
uniform vec3 lens_center = vec3(0.0);   // world space
uniform vec3 lens_normal = vec3(0.0, 0.0, 1.0);
uniform float lens_radius = 0.15;       // metres
// Optional lens mode (SeeSawOverlay.set_disagreement): inside the lens, B is painted only where its
// matched group differs from A's group, in the matched A color. The controller turns it on only when
// A and B come from the same capture. b_to_a[i] = the A group that B group i was matched to.
uniform bool disagreement_mode = false;
// Where B agrees with A inside the lens: a faint white instead of nothing, so a mostly agreeing lens is visible.
uniform float agree_tint : hint_range(0.0, 0.5) = 0.10;
uniform int b_to_a[8];

const int IDENTITY[8] = {0, 1, 2, 3, 4, 5, 6, 7};

varying vec3 v_world;
varying vec3 v_world_normal;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

// Where `world` falls in a capture's label map (steps 1-3), or vec2(-1.0) if outside the capture
// frustum or hidden from the capture camera.
vec2 capture_uv(vec3 world, vec3 world_normal, sampler2D capture_depth, mat4 cap_view, mat4 cap_proj, vec3 cap_pos) {
	vec4 cam = cap_view * vec4(world, 1.0);
	float depth = -cam.z;
	vec4 clip = cap_proj * cam;
	if (clip.w <= 0.0 || depth <= 0.0) {
		return vec2(-1.0);
	}
	vec2 ndc = clip.xy / clip.w;
	if (abs(ndc.x) > 1.0 || abs(ndc.y) > 1.0 || clip.z / clip.w > 1.0 || clip.z / clip.w < -1.0) {
		return vec2(-1.0);
	}
	vec2 uv = vec2(ndc.x * 0.5 + 0.5, 0.5 - ndc.y * 0.5);

	// Capture-depth rejection: was this surface visible from the capture camera?
	float captured = texture(capture_depth, uv).r;
	float texel = 2.0 * depth / (cap_proj[1][1] * 224.0);
	vec3 to_cap = normalize(cap_pos - world);
	float c = clamp(abs(dot(world_normal, to_cap)), min_incidence_cos, 1.0);
	float tan_incidence = sqrt(1.0 - c * c) / c;
	float bias = depth_bias + depth_slope_bias * texel * tan_incidence;
	if (depth > captured + bias) {
		return vec2(-1.0);
	}
	return uv;
}

int read_group(sampler2D labels, vec2 uv) {
	return clamp(int(texture(labels, uv).r * 255.0 + 0.5), 0, 7);
}

vec3 group_color(int group, float attention[8], int color_of[8]) {
	float brightness = pow(mix(min_brightness, 1.0, clamp(attention[group], 0.0, 1.0)), brightness_gamma);
	return palette[color_of[group]].rgb * brightness;
}

// Smooth group edges: the colors of the four label texels around `uv`, blended bilinearly. The labels stay
// filter_nearest (group IDs must not be interpolated); only the colors are.
vec3 group_color_smooth(sampler2D labels, vec2 uv, float attention[8], int color_of[8]) {
	ivec2 size = textureSize(labels, 0);
	vec2 p = uv * vec2(size) - 0.5;
	ivec2 i0 = ivec2(floor(p));
	vec2 f = fract(p);
	ivec2 hi = size - 1;
	int g00 = clamp(int(texelFetch(labels, clamp(i0, ivec2(0), hi), 0).r * 255.0 + 0.5), 0, 7);
	int g10 = clamp(int(texelFetch(labels, clamp(i0 + ivec2(1, 0), ivec2(0), hi), 0).r * 255.0 + 0.5), 0, 7);
	int g01 = clamp(int(texelFetch(labels, clamp(i0 + ivec2(0, 1), ivec2(0), hi), 0).r * 255.0 + 0.5), 0, 7);
	int g11 = clamp(int(texelFetch(labels, clamp(i0 + ivec2(1, 1), ivec2(0), hi), 0).r * 255.0 + 0.5), 0, 7);
	vec3 top = mix(group_color(g00, attention, color_of), group_color(g10, attention, color_of), f.x);
	vec3 bottom = mix(group_color(g01, attention, color_of), group_color(g11, attention, color_of), f.x);
	return mix(top, bottom, f.y);
}

// Returns vec4(rgb as ALBEDO, alpha). alpha == 0 means "this layer does not paint here".
// Group g is painted in palette[color_of[g]]; `outline` draws the capture frame's edge line.
vec4 paint_layer(vec3 world, vec3 world_normal, sampler2D labels, sampler2D capture_depth,
		mat4 cap_view, mat4 cap_proj, vec3 cap_pos, float attention[8], int aim_group, int color_of[8], bool outline) {
	vec2 uv = capture_uv(world, world_normal, capture_depth, cap_view, cap_proj, cap_pos);
	if (uv.x < 0.0) {
		return vec4(0.0);
	}
	int group = read_group(labels, uv); // the nearest texel decides the aim highlight
	float edge = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
	float edge_fade = feather > 0.0 ? smoothstep(0.0, feather, edge) : 1.0;

	vec3 color = group_color_smooth(labels, uv, attention, color_of);
	float alpha = overlay_alpha;
	if (group == aim_group) {
		color = mix(color, vec3(1.0), highlight_mix);
		alpha = min(1.0, alpha + highlight_alpha_boost);
	}
	alpha *= edge_fade;
	if (outline && edge < outline_width) {
		color = mix(color, vec3(1.0), outline_alpha);
		alpha = max(alpha, outline_alpha);
	}
	return vec4(color, alpha);
}

// True if the lens plane lies between `eye` and `world` and the crossing point is inside the disc.
bool inside_lens(vec3 world, vec3 eye) {
	vec3 ray = world - eye;
	float denom = dot(ray, lens_normal);
	if (abs(denom) < 1e-6) {
		return false;
	}
	float t = dot(lens_center - eye, lens_normal) / denom;
	if (t <= 0.0 || t >= 1.0) {
		return false;
	}
	return distance(eye + ray * t, lens_center) <= lens_radius;
}

void fragment() {
	if ((CAMERA_VISIBLE_LAYERS & OVERLAY_VISIBLE_BIT) == 0u) {
		discard;
	}
	vec3 n = normalize(v_world_normal);
	if (!FRONT_FACING) {
		n = -n;
	}
	vec4 p = vec4(0.0);
	if (lens_enabled && inside_lens(v_world, CAMERA_POSITION_WORLD)) {
		// Inside the lens only model B is shown; if B has no result yet, nothing is painted there.
		if (valid_b && disagreement_mode && valid_a) {
			vec2 uv_a = capture_uv(v_world, n, depth_a, cap_view_a, cap_proj_a, cap_pos_a);
			vec2 uv_b = capture_uv(v_world, n, depth_b, cap_view_b, cap_proj_b, cap_pos_b);
			bool agree = uv_a.x >= 0.0 && uv_b.x >= 0.0 && b_to_a[read_group(labels_b, uv_b)] == read_group(labels_a, uv_a);
			if (!agree) {
				p = paint_layer(v_world, n, labels_b, depth_b, cap_view_b, cap_proj_b, cap_pos_b, attention_b, aim_group_b, b_to_a, false);
			} else if (uv_a.x >= 0.0) {
				p = vec4(vec3(1.0), agree_tint);
			}
		} else if (valid_b) {
			p = paint_layer(v_world, n, labels_b, depth_b, cap_view_b, cap_proj_b, cap_pos_b, attention_b, aim_group_b, IDENTITY, false);
		}
	} else if (valid_a) {
		p = paint_layer(v_world, n, labels_a, depth_a, cap_view_a, cap_proj_a, cap_pos_a, attention_a, aim_group_a, IDENTITY, true);
	}
	if (p.a < 0.003) {
		discard;
	}
	ALBEDO = p.rgb;
	ALPHA = p.a;
}
