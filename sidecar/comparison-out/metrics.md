# Model B comparison (patch level)

2026-11-25T18:43 · macOS-26.6.2-arm64-arm-64bit · device `mps` · torch 2.15.0 · commit `8d306f8` · 10 runs per model

Development numbers (not the lab PC). FeatUp is not included yet (E2).

## image1

| Model | Grid | Encode ms, median (min–max) | K-means ms | Memory MB | Attention row sum | Peakedness | Top-3 share | ARI vs A | FeatUp |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| dinov2_vits14 | 16×16 | 10.4 (9.8–21.2) | 9.3 (8.9–12.2) | 113 | 1.000 | 6.1 | 7% | 1.00 | not yet (E2) |
| clip_vitb16 | 14×14 | 19.1 (18.2–19.5) | 9.5 (9.2–10.5) | 361 | 1.000 | 30.2 | 37% | 0.27 | not yet (E2) |
| dino_vits16 | 14×14 | 12.9 (6.4–21.4) | 8.2 (7.6–13.2) | 113 | 1.000 | 5.0 | 6% | 0.40 | not yet (E2) |
| vit_s16_sup | 14×14 | 11.1 (10.1–12.0) | 7.4 (7.3–10.0) | 113 | 1.000 | 19.5 | 21% | 0.39 | not yet (E2) |

![image1](image1_grid.png)

## image2

| Model | Grid | Encode ms, median (min–max) | K-means ms | Memory MB | Attention row sum | Peakedness | Top-3 share | ARI vs A | FeatUp |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| dinov2_vits14 | 16×16 | 10.7 (10.0–11.4) | 8.7 (8.4–9.5) | 113 | 1.000 | 5.2 | 5% | 1.00 | not yet (E2) |
| clip_vitb16 | 14×14 | 19.4 (18.6–20.2) | 10.4 (10.0–11.7) | 361 | 1.000 | 21.9 | 28% | 0.19 | not yet (E2) |
| dino_vits16 | 14×14 | 18.7 (17.4–22.0) | 8.4 (7.9–9.3) | 113 | 1.000 | 3.8 | 4% | 0.46 | not yet (E2) |
| vit_s16_sup | 14×14 | 14.0 (11.7–21.3) | 8.1 (7.5–10.2) | 113 | 1.000 | 30.7 | 24% | 0.34 | not yet (E2) |

![image2](image2_grid.png)

Grid columns: input | groups (8 K-means groups, one colour each) | attention heatmap (dark = low, yellow = high) |
groups x attention (group colour, brighter = more attention; roughly what the headset paints). One row per model, model A first.
Blocky squares are patches (16x16 grid for DINOv2, 14x14 for the others); FeatUp (E2) makes them follow object edges.

Peakedness = max / mean of the CLS-to-patch attention (1 = flat, useless for brightness).
Top-3 share = fraction of all patch attention taken by the 3 strongest patches. A high value with high peakedness
means a few 'sink' tokens soak up the attention (known for CLIP and supervised ViTs), not focus on objects:
check the heatmap column before reading peakedness as good.
ARI vs A = adjusted Rand index between the candidate's and DINOv2's 8-group maps (1 = same grouping, ~0 = unrelated).
