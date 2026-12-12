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
//   4. weigh the group IDs (0..7) of the 6 x 6 label texels around it with a Gaussian and pick the group
//      with the largest share: a crisp fill whose borders are straight or smoothly curved, not texel stairs,
//   5. paint a discrete palette color, scaled by the group's attention, and highlight the aimed group,
//   6. draw a thin dark line on group borders (a few screen pixels wide at any distance) and, in the lens's
//      disagreement mode, a bright outline around the parts where the two models disagree.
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
// Group borders: a thin dark line, width in screen pixels (the same at any distance).
uniform vec4 line_color : source_color = vec4(0.04, 0.04, 0.06, 0.78);
uniform float line_px : hint_range(0.0, 8.0) = 2.0;
// Disagreement mode: a bright outline around the parts where B differs from A, width in screen pixels.
uniform vec4 disagree_color : source_color = vec4(1.0, 1.0, 1.0, 0.95);
uniform float disagree_px : hint_range(0.0, 10.0) = 3.0;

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

#include "res://shaders/seesaw_groups.gdshaderinc"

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

// One layer at one fragment (steps 1-4): the label map's groups where the capture saw `world`; ok == false
// where it did not.
LayerSample sample_layer(vec3 world, vec3 world_normal, sampler2D labels, sampler2D capture_depth,
		mat4 cap_view, mat4 cap_proj, vec3 cap_pos) {
	vec2 uv = capture_uv(world, world_normal, capture_depth, cap_view, cap_proj, cap_pos);
	if (uv.x < 0.0) {
		return no_sample();
	}
	return sample_labels(labels, uv);
}

// How the label map's texel coordinates change per screen pixel here (from the capture projection, without
// occlusion tests): (d texel / d screen x, d texel / d screen y).
vec4 texel_jacobian(vec3 world, mat4 cap_view, mat4 cap_proj, sampler2D labels) {
	vec4 clip = cap_proj * cap_view * vec4(world, 1.0);
	vec2 t = (clip.xy / clip.w) * vec2(0.5, -0.5) * vec2(textureSize(labels, 0));
	return vec4(dFdx(t), dFdy(t));
}

// Soft fade towards the capture frame's edge.
float edge_fade(LayerSample s) {
	return feather > 0.0 ? smoothstep(0.0, feather, s.edge) : 1.0;
}

// The fill of a layer: vec4(rgb as ALBEDO, alpha), in palette[color] at the painted group's attention.
// Single values, not arrays: some shader compilers pass uniform arrays to functions wrongly.
vec4 layer_fill(LayerSample s, float attention, int aim_group, int color) {
	float brightness = pow(mix(min_brightness, 1.0, clamp(attention, 0.0, 1.0)), brightness_gamma);
	vec3 color_rgb = palette[color].rgb * brightness;
	float alpha = overlay_alpha;
	if (s.g1 == aim_group) {
		color_rgb = mix(color_rgb, vec3(1.0), highlight_mix);
		alpha = min(1.0, alpha + highlight_alpha_boost);
	}
	return vec4(color_rgb, alpha * edge_fade(s));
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

// Shared view origin plus the current eye offset (zero for a mono camera).
vec3 render_eye_world(mat4 view_to_world, vec3 eye_offset) {
	return (view_to_world * vec4(eye_offset, 1.0)).xyz;
}

void fragment() {
	if ((CAMERA_VISIBLE_LAYERS & OVERLAY_VISIBLE_BIT) == 0u) {
		discard;
	}
	vec3 n = normalize(v_world_normal);
	if (!FRONT_FACING) {
		n = -n;
	}
	// Derivatives are taken here, outside any per-pixel branch, so they are defined on every GPU. Each pixel then
	// samples only the layers it shows (A outside the lens, B inside, both in the disagreement mode).
	vec4 jac_a = texel_jacobian(v_world, cap_view_a, cap_proj_a, labels_a);
	vec4 jac_b = texel_jacobian(v_world, cap_view_b, cap_proj_b, labels_b);
	// EYE_OFFSET is zero in mono; in multiview it is relative to the shared view.
	vec3 eye_world = render_eye_world(INV_VIEW_MATRIX, EYE_OFFSET);
	bool in_lens = lens_enabled && inside_lens(v_world, eye_world);
	LayerSample sa = no_sample();
	LayerSample sb = sa;
	if (valid_a && (!in_lens || (disagreement_mode && valid_b))) {
		sa = sample_layer(v_world, n, labels_a, depth_a, cap_view_a, cap_proj_a, cap_pos_a);
	}
	if (valid_b && in_lens) {
		sb = sample_layer(v_world, n, labels_b, depth_b, cap_view_b, cap_proj_b, cap_pos_b);
	}
	// Distance to each layer's nearest group border, in screen pixels.
	float px_a = border_distance_px(sa, jac_a);
	float px_b = border_distance_px(sb, jac_b);
	float border_a = sa.g2 != sa.g1 ? line_cover(px_a, line_px) * edge_fade(sa) : 0.0;
	float border_b = sb.g2 != sb.g1 ? line_cover(px_b, line_px) * edge_fade(sb) : 0.0;

	vec4 p = vec4(0.0);
	if (in_lens) {
		// Inside the lens only model B is shown; if B has no result yet, nothing is painted there.
		if (valid_b && disagreement_mode && valid_a) {
			if (sb.ok) {
				bool differs = !sa.ok || b_to_a[sb.g1] != sa.g1;
				if (differs) {
					p = with_line(layer_fill(sb, attention_b[sb.g1], aim_group_b, b_to_a[sb.g1]), line_color, border_b);
				} else {
					p = vec4(vec3(1.0), agree_tint);
				}
				if (sa.ok) {
					float outline = disagreement_outline(sa, sb, px_a, px_b, differs, b_to_a[sb.g1], b_to_a[sb.g2], disagree_px);
					p = with_line(p, disagree_color, outline * edge_fade(sb));
				}
			}
		} else if (valid_b && sb.ok) {
			p = with_line(layer_fill(sb, attention_b[sb.g1], aim_group_b, sb.g1), line_color, border_b);
		}
	} else if (valid_a && sa.ok) {
		p = with_line(layer_fill(sa, attention_a[sa.g1], aim_group_a, sa.g1), line_color, border_a);
		if (sa.edge < outline_width) {
			p.rgb = mix(p.rgb, vec3(1.0), outline_alpha);
			p.a = max(p.a, outline_alpha);
		}
	}
	if (p.a < 0.003) {
		discard;
	}
	ALBEDO = p.rgb;
	ALPHA = p.a;
}
