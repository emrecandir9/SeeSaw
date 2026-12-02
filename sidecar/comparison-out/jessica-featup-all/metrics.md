# Model B comparison

2026-11-25T20:14 · Linux-7.3.4+deb13-amd64-x86_64-with-glibc2.41 · device `cuda` · torch 2.15.0+cu134 · commit `c9eeedf` · 10 runs per model

Groups: FeatUp JBU pixel labels (each model with its own FeatUp checkpoint).

## image1

| Model | Grid | Encode ms, median (min–max) | K-means ms | FeatUp ms | Memory MB | Attention row sum | Peakedness | Top-3 share | ARI vs A |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| dinov2_vits14 | 16×16 | 2.8 (2.7–3.4) | 12.5 (12.4–12.7) | 30.2 (30.1–30.6), cuda kernel | 949 | 1.000 | 6.1 | 7% | 1.00 |
| clip_vitb16 | 14×14 | 5.1 (5.1–5.2) | 12.2 (12.1–12.5) | 27.8 (24.3–31.2), cuda kernel | 1002 | 1.000 | 30.2 | 37% | 0.47 |
| dino_vits16 | 14×14 | 2.3 (2.3–2.6) | 10.2 (10.1–10.6) | 19.9 (19.8–19.9), cuda kernel | 747 | 1.000 | 5.0 | 6% | 0.56 |
| vit_s16_sup | 14×14 | 2.2 (2.2–2.3) | 10.3 (10.3–10.7) | 19.8 (19.7–20.5), cuda kernel | 748 | 1.000 | 19.5 | 21% | 0.51 |

![image1](image1_grid.png)

## image2

| Model | Grid | Encode ms, median (min–max) | K-means ms | FeatUp ms | Memory MB | Attention row sum | Peakedness | Top-3 share | ARI vs A |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| dinov2_vits14 | 16×16 | 2.7 (2.7–2.8) | 11.6 (11.5–12.0) | 30.1 (29.1–30.2), cuda kernel | 949 | 1.000 | 5.2 | 5% | 1.00 |
| clip_vitb16 | 14×14 | 5.1 (5.0–6.3) | 12.4 (12.3–31.2) | 28.7 (24.3–31.4), cuda kernel | 1002 | 1.000 | 21.9 | 28% | 0.29 |
| dino_vits16 | 14×14 | 2.3 (2.3–2.6) | 10.3 (10.3–10.7) | 19.8 (19.7–19.9), cuda kernel | 747 | 1.000 | 3.8 | 4% | 0.60 |
| vit_s16_sup | 14×14 | 2.2 (2.2–2.3) | 10.3 (10.2–10.7) | 19.8 (19.7–19.9), cuda kernel | 748 | 1.000 | 30.8 | 24% | 0.43 |

![image2](image2_grid.png)

Grid columns: input | groups (8 K-means groups, one colour each) | attention heatmap (dark = low, yellow = high) |
groups x attention (group colour, brighter = more attention; roughly what the headset paints). One row per model, model A first.
With FeatUp each pixel takes the nearest patch-level group centroid, so groups follow object edges; without it they are
patch blocks (16x16 grid for DINOv2, 14x14 for the others). Attention stays per patch (paper), so the heatmap is blocky either way.
FeatUp ms = JBU upsampling plus the copy of the 224x224 features to the CPU. Memory = peak GPU memory, FeatUp included.

Peakedness = max / mean of the CLS-to-patch attention (1 = flat, useless for brightness).
Top-3 share = fraction of all patch attention taken by the 3 strongest patches. A high value with high peakedness
means a few 'sink' tokens soak up the attention (known for CLIP and supervised ViTs), not focus on objects:
check the heatmap column before reading peakedness as good.
ARI vs A = adjusted Rand index between the candidate's and DINOv2's 8-group maps (1 = same grouping, ~0 = unrelated).
