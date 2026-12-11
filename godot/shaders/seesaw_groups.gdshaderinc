// See/Saw: group borders from a label map, shared by the overlay (virtual room) and the result window (real
// world). The label map is a grid of 224 x 224 group IDs, so a sloped border is a staircase of texels; seen up
// close in the headset each step is many pixels tall. Here each group's share of the 6 x 6 texels around a
// point is weighted with a Gaussian (SMOOTH_TEXELS wide), and the group with the largest share is painted:
// borders become straight lines and smooth curves instead of stairs (slivers one texel wide disappear). The
// distance to the border, in screen pixels, comes from that smooth field and draws lines a fixed few pixels wide.

// Gaussian sigma in label texels: 0.9 straightens a border that steps every 3 texels to within ~0.1 texel.
const float SMOOTH_TEXELS = 0.9;

// One layer at one fragment. g1 = the group painted here (largest share); g2 = the next one (g2 == g1 when no
// other group is near); margin = share(g1) - share(g2), 0 on the border; grad = its slope per texel.
struct LayerSample {
	bool ok;
	int g1;
	int g2;
	float margin;
	vec2 grad;
	float edge; // distance to the capture frame's edge, in uv
};

int group_at(sampler2D labels, ivec2 at, ivec2 hi) {
	return clamp(int(texelFetch(labels, clamp(at, ivec2(0), hi), 0).r * 255.0 + 0.5), 0, 7);
}

LayerSample no_sample() {
	LayerSample s;
	s.ok = false;
	s.g1 = 0;
	s.g2 = 0;
	s.margin = 1.0;
	s.grad = vec2(0.0);
	s.edge = 0.0;
	return s;
}

LayerSample sample_labels(sampler2D labels, vec2 uv) {
	LayerSample s = no_sample();
	ivec2 size = textureSize(labels, 0);
	ivec2 hi = size - 1;
	vec2 t = uv * vec2(size) - 0.5;
	ivec2 i0 = ivec2(floor(t));
	vec2 f = fract(t);
	// Gaussian weights of the texels at offsets -2..3 and their slopes (d weight / d t). Unnormalized: their
	// sum is nearly constant at this width, and only the order of the shares and margin / slope are used.
	float inv = 1.0 / (2.0 * SMOOTH_TEXELS * SMOOTH_TEXELS);
	float wx[6];
	float wy[6];
	float dx[6];
	float dy[6];
	for (int k = 0; k < 6; k++) {
		vec2 d = vec2(float(k - 2)) - f;
		wx[k] = exp(-d.x * d.x * inv);
		wy[k] = exp(-d.y * d.y * inv);
		dx[k] = wx[k] * d.x * 2.0 * inv;
		dy[k] = wy[k] * d.y * 2.0 * inv;
	}
	float share[8] = {0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0};
	vec2 slope[8] = {vec2(0.0), vec2(0.0), vec2(0.0), vec2(0.0), vec2(0.0), vec2(0.0), vec2(0.0), vec2(0.0)};
	int present = 0;
	for (int j = 0; j < 6; j++) {
		for (int i = 0; i < 6; i++) {
			int g = group_at(labels, i0 + ivec2(i - 2, j - 2), hi);
			share[g] += wx[i] * wy[j];
			slope[g] += vec2(dx[i] * wy[j], wx[i] * dy[j]);
			present |= 1 << g;
		}
	}
	int best = -1;
	int second = -1;
	for (int g = 0; g < 8; g++) {
		if ((present & (1 << g)) == 0) {
			continue;
		}
		if (best < 0 || share[g] > share[best]) {
			second = best;
			best = g;
		} else if (second < 0 || share[g] > share[second]) {
			second = g;
		}
	}
	s.ok = true;
	s.g1 = best;
	s.g2 = second < 0 ? best : second;
	if (second >= 0) {
		s.margin = share[best] - share[second];
		s.grad = slope[best] - slope[second];
	}
	s.edge = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
	return s;
}

// Distance from the border in screen pixels. `jac` = (d texel / d screen x, d texel / d screen y), from
// dFdx / dFdy of the point's texel coordinates (taken outside any per-pixel branch).
float border_distance_px(LayerSample s, vec4 jac) {
	vec2 per_pixel = vec2(dot(s.grad, jac.xy), dot(s.grad, jac.zw));
	return s.margin / max(length(per_pixel), 1e-5);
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
// border, switches between agreeing and disagreeing. `differs` = B's matched group differs from A's here;
// match1 / match2 = the A groups that sb.g1 / sb.g2 were matched to (single values, not the array: some shader
// compilers pass uniform arrays to functions wrongly).
// Where both borders lie within a pixel of each other, crossing one crosses the other too.
float disagreement_outline(LayerSample sa, LayerSample sb, float px_a, float px_b, bool differs, int match1, int match2,
		float width_px) {
	float outline = 0.0;
	if (sa.g2 != sa.g1) {
		int match_beyond = sb.g2 != sb.g1 && px_b <= px_a + 1.0 ? match2 : match1;
		if ((match_beyond != sa.g2) != differs) {
			outline = max(outline, line_cover(px_a, width_px));
		}
	}
	if (sb.g2 != sb.g1) {
		int a_beyond = sa.g2 != sa.g1 && px_a <= px_b + 1.0 ? sa.g2 : sa.g1;
		if ((match2 != a_beyond) != differs) {
			outline = max(outline, line_cover(px_b, width_px));
		}
	}
	return outline;
}
