# Model B comparison (patch level)

2026-11-25T19:23 · Linux-7.3.4+deb13-amd64-x86_64-with-glibc2.41 · device `cuda` · torch 2.15.0+cu134 · commit `515996d` · 10 runs per model

## image1

| Model | Grid | Encode ms, median (min–max) | K-means ms | Memory MB | Attention row sum | Peakedness | Top-3 share | ARI vs A | FeatUp |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| dinov2_vits14 | 16×16 | 2.8 (2.8–3.3) | 12.3 (12.2–12.8) | 95 | 1.000 | 6.1 | 7% | 1.00 | not yet (E2) |
| clip_vitb16 | 14×14 | 5.1 (5.1–5.2) | 12.7 (12.3–13.2) | 342 | 1.000 | 30.2 | 37% | 0.27 | not yet (E2) |
| dino_vits16 | 14×14 | 2.4 (2.4–2.5) | 10.1 (10.0–10.5) | 94 | 1.000 | 5.0 | 6% | 0.40 | not yet (E2) |
| vit_s16_sup | 14×14 | 2.3 (2.3–2.3) | 10.3 (10.2–10.6) | 95 | 1.000 | 19.5 | 21% | 0.39 | not yet (E2) |

![image1](image1_grid.png)

## image2

| Model | Grid | Encode ms, median (min–max) | K-means ms | Memory MB | Attention row sum | Peakedness | Top-3 share | ARI vs A | FeatUp |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| dinov2_vits14 | 16×16 | 2.8 (2.8–2.8) | 11.7 (11.6–11.9) | 95 | 1.000 | 5.2 | 5% | 1.00 | not yet (E2) |
| clip_vitb16 | 14×14 | 5.1 (5.1–5.1) | 12.5 (12.4–12.9) | 342 | 1.000 | 21.9 | 28% | 0.19 | not yet (E2) |
| dino_vits16 | 14×14 | 2.4 (2.4–2.4) | 10.2 (10.1–10.6) | 94 | 1.000 | 3.8 | 4% | 0.46 | not yet (E2) |
| vit_s16_sup | 14×14 | 2.3 (2.3–2.3) | 10.5 (10.4–10.5) | 95 | 1.000 | 30.8 | 24% | 0.34 | not yet (E2) |

![image2](image2_grid.png)

Grid columns: input | groups (8 K-means groups, one colour each) | attention heatmap (dark = low, yellow = high) |
groups x attention (group colour, brighter = more attention; roughly what the headset paints). One row per model, model A first.
Blocky squares are patches (16x16 grid for DINOv2, 14x14 for the others); FeatUp (E2) makes them follow object edges.

Peakedness = max / mean of the CLS-to-patch attention (1 = flat, useless for brightness).
Top-3 share = fraction of all patch attention taken by the 3 strongest patches. A high value with high peakedness
means a few 'sink' tokens soak up the attention (known for CLIP and supervised ViTs), not focus on objects:
check the heatmap column before reading peakedness as good.
ARI vs A = adjusted Rand index between the candidate's and DINOv2's 8-group maps (1 = same grouping, ~0 = unrelated).
