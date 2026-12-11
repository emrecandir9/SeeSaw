// See/Saw: group borders from a label map, shared by the overlay (virtual room) and the result window (real
// world). Group IDs come from the four label texels around a point, so the fill is crisp and its borders run
// smoothly; the distance to the nearest border, in screen pixels, draws lines a fixed few pixels wide.

// One layer at one fragment. g1 is the group painted here; g2 the strongest other group among the four
// label texels around it (g2 == g1 when all four agree); margin = weight(g1) - weight(g2), 0 on the border and
// growing to 1 half a texel away, so margin / 2 is about the distance to the border in texels.
struct LayerSample {
	bool ok;
	int g1;
	int g2;
	float margin;
	float edge; // distance to the capture frame's edge, in uv
};

int group_at(sampler2D labels, ivec2 at, ivec2 hi) {
	return clamp(int(texelFetch(labels, clamp(at, ivec2(0), hi), 0).r * 255.0 + 0.5), 0, 7);
}

// `tpp` = label texels per screen pixel (texels_per_pixel). Besides the bilinear cell, the groups half a pixel
// left, right, up and down are checked: where texels are about pixel-sized, the cell sees a border on one side
// only, and this keeps the line on both sides of it.
LayerSample sample_labels(sampler2D labels, vec2 uv, float tpp) {
	LayerSample s;
	s.ok = false;
	s.g1 = 0;
	s.g2 = 0;
	s.margin = 1.0;
	s.edge = 0.0;
	ivec2 size = textureSize(labels, 0);
	ivec2 hi = size - 1;
	vec2 t = uv * vec2(size) - 0.5;
	ivec2 i0 = ivec2(floor(t));
	vec2 f = fract(t);
	int g[4] = {group_at(labels, i0, hi), group_at(labels, i0 + ivec2(1, 0), hi),
			group_at(labels, i0 + ivec2(0, 1), hi), group_at(labels, i0 + ivec2(1, 1), hi)};
	float w[4] = {(1.0 - f.x) * (1.0 - f.y), f.x * (1.0 - f.y), (1.0 - f.x) * f.y, f.x * f.y};
	float total[4] = {0.0, 0.0, 0.0, 0.0};
	for (int i = 0; i < 4; i++) {
		for (int j = 0; j < 4; j++) {
			if (g[j] == g[i]) {
				total[i] += w[j];
			}
		}
	}
	int best = 0;
	for (int i = 1; i < 4; i++) {
		if (total[i] > total[best]) {
			best = i;
		}
	}
	int second = -1;
	for (int i = 0; i < 4; i++) {
		if (g[i] != g[best] && (second < 0 || total[i] > total[second])) {
			second = i;
		}
	}
	s.ok = true;
	s.g1 = g[best];
	s.g2 = second < 0 ? g[best] : g[second];
	s.margin = second < 0 ? 1.0 : total[best] - total[second];
	vec2 at = uv * vec2(size);
	float h = 0.6 * tpp;
	int near[4] = {group_at(labels, ivec2(floor(at + vec2(h, 0.0))), hi), group_at(labels, ivec2(floor(at - vec2(h, 0.0))), hi),
			group_at(labels, ivec2(floor(at + vec2(0.0, h))), hi), group_at(labels, ivec2(floor(at - vec2(0.0, h))), hi)};
	for (int i = 0; i < 4; i++) {
		if (near[i] != s.g1) {
			s.margin = min(s.margin, tpp); // margin / 2 / tpp = half a pixel from the border
			if (second < 0) {
				s.g2 = near[i];
				second = 0;
			}
		}
	}
	s.edge = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
	return s;
}

// Coverage of a line `width_px` wide centred on a border `distance_px` away (anti-aliased).
float line_cover(float distance_px, float width_px) {
	float half_width = width_px * 0.5;
	return 1.0 - smoothstep(half_width - 0.5, half_width + 0.5, distance_px);
}

// `p` with a line of `color` over it, `cover` 0..1.
vec4 with_line(vec4 p, vec4 color, float cover) {
	return vec4(mix(p.rgb, color.rgb, cover), mix(p.a, max(p.a, color.a), cover));
}

// Disagreement mode: coverage of the bright outline where crossing the nearest A border, or the nearest B
// border, switches between agreeing and disagreeing. `differs` = B's matched group differs from A's here; matched[i] = the A group B group i was matched to.
// Where both borders lie within a pixel of each other, crossing one crosses the other too.
float disagreement_outline(LayerSample sa, LayerSample sb, float px_a, float px_b, bool differs, int matched[8],
		float width_px) {
	float outline = 0.0;
	if (sa.g2 != sa.g1) {
		int b_beyond = sb.g2 != sb.g1 && px_b <= px_a + 1.0 ? sb.g2 : sb.g1;
		if ((matched[b_beyond] != sa.g2) != differs) {
			outline = max(outline, line_cover(px_a, width_px));
		}
	}
	if (sb.g2 != sb.g1) {
		int a_beyond = sa.g2 != sa.g1 && px_a <= px_b + 1.0 ? sa.g2 : sa.g1;
		if ((matched[sb.g2] != a_beyond) != differs) {
			outline = max(outline, line_cover(px_b, width_px));
		}
	}
	return outline;
}
