// See/Saw B1: linear capture depth, packed into an 8-bit RGB image.
//
// Why packed RGB8: a float render target is not available on every renderer and platform,
// while an 8-bit viewport always is. The value written is
//   t = camera-space distance along -Z / far_plane      (0..1, linear, NOT the hardware depth)
// quantized to 21 bits and split over three bytes (7 bits each, high to low in R, G, B).
//
// Each byte only uses the range 128..255. The renderer's output stage is not exact for dark
// values (measured on the Compatibility renderer: levels 1..7 read back as 0, 12 as 6, and so on),
// but is exact for the upper half, so the low half is never used. 21 bits over 100 m is 0.05 mm.
//
// When srgb_output is true the bytes are pre-converted to linear space, for a renderer whose output
// stage applies linear -> sRGB. SeeSawCaptureDepth picks the right setting with a self-test.
shader_type spatial;
render_mode unshaded, depth_draw_opaque, cull_back, blend_mix, fog_disabled, shadows_disabled, ambient_light_disabled;

uniform float far_plane = 100.0;
uniform bool srgb_output = false;

varying float v_depth;

vec3 srgb_to_linear(vec3 c) {
	vec3 high = pow((c + vec3(0.055)) / 1.055, vec3(2.4));
	vec3 low = c / 12.92;
	return mix(high, low, step(c, vec3(0.04045)));
}

void vertex() {
	v_depth = -(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z;
}

void fragment() {
	float t = clamp(v_depth / far_plane, 0.0, 1.0);
	float v = floor(t * 2097151.0 + 0.5);
	float r = floor(v / 16384.0);
	float g = floor((v - r * 16384.0) / 128.0);
	float b = v - r * 16384.0 - g * 128.0;
	vec3 bytes = (vec3(r, g, b) + vec3(128.0)) / 255.0;
	ALBEDO = srgb_output ? srgb_to_linear(bytes) : bytes;
}
