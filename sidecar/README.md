# Sidecar

Python server that runs the vision models for See/Saw. The Godot client posts a 224 × 224 capture to `POST /probe` and gets back an 8-group label map and per-group attention for each requested model. The contract is in [docs/api.md](../docs/api.md).

Owner: Emre. Status: contract draft, mock mode, model A (DINO v1 ViT-S/16) and model B (DINOv2 ViT-S/14) with FeatUp JBU pixel labels (E2; nearest labels where FeatUp is not installed), paired inference and the model B comparison script (E4), and temporal color matching against the client's last applied probe (E3).

## Models

| | Model | ID | Patch grid | Where it shows |
| --- | --- | --- | --- | --- |
| A | DINO v1 ViT-S/16 | `dino_vits16` | 14 × 14 | Painted on the room everywhere |
| B | DINOv2 ViT-S/14 | `dinov2_vits14` | 16 × 16 | Inside the comparison lens |

The team chose these on 2 Dec 2026, after the 30 Nov model B comparison (below). Until then DINOv2 was model A and the server ran it alone. The IDs are set in one place, `MODEL_A` and `MODEL_B` in `models/candidates.py`; the Godot client's `MODEL_A` constants must match. The server loads both at startup; `/health` lists A first. A probe runs only the models it asks for, so with the lens off it costs one model, with the lens on two (warm on jessica with FeatUp, 3 Dec: about 46 ms for DINO v1 and 53 ms for DINOv2, 103 ms server total for a paired probe; see [the run](../docs/evidence/e3/jessica-bench-2026-12-03.md)).

## Setup

Python **3.11** (same as CI). From this folder:

```bash
python3.11 -m venv .venv
source .venv/bin/activate          # Windows: .venv\Scripts\activate
```

Then pick one:

```bash
pip install -r requirements.txt     # mock mode and tests only (Godot developers)
```

```bash
pip install -r requirements-ml.txt  # real model too (lab PC, Emre)
```

`requirements-ml.txt` includes Mark Hamilton's CLIP fork (the one FeatUp uses), whose `setup.py` needs `pkg_resources`. Install it with build isolation off:

```bash
pip install "setuptools<81" wheel
pip install --no-build-isolation -r requirements-ml.txt
```

On the lab PC, install the CUDA build of torch 2.15 first, following pytorch.org for the installed CUDA version, then the two commands above. If Hugging Face downloads fail (seen on some networks), set `HF_HUB_DISABLE_XET=1`.

## Run

Mock mode, no model or GPU needed:

```bash
python server.py --mock
```

Real models with FeatUp pixel labels (lab machine; downloads the DINO v1 and DINOv2 weights, about 90 MB each, and FeatUp's 2 MB checkpoint per model into the torch hub cache on first start, then warms both up):

```bash
python server.py
```

Without FeatUp (Mac, Windows laptops): the default `--upsampler featup` refuses to start, so choose the coarse labels explicitly:

```bash
python server.py --upsampler nearest
```

Useful flags: `--host 0.0.0.0` to accept other machines, `--port 8765`, `--device auto|cuda|mps|cpu`, `--upsampler featup|nearest`, and for mock mode `--scenario NAME` and `--delay-ms N`. See `python server.py --help` and the mock section of [docs/api.md](../docs/api.md).

Check it is up:

```bash
curl http://127.0.0.1:8765/health
```

## FeatUp (E2, CUDA machines only)

FeatUp's JBU upsampler needs its compiled CUDA kernel, so it installs only where `nvcc` matches torch's CUDA version. After `requirements-ml.txt`:

```bash
pip install --no-deps --no-build-isolation -r requirements-featup.txt
```

On the CREMI machine jessica (RTX 4000 Ada) the environment lives on the local disk: `. /local/mucandy/seesaw/env.sh` activates it and sets `CUDA_HOME=/usr/local/cuda-13.4`, the only CUDA install there with `nvcc`; torch is `2.15.0+cu134` from `https://download.pytorch.org/whl/cu134`.

How a probe is computed for each requested model (paper §2, plan p.5): the patch tokens go through FeatUp's ChannelNorm (a LayerNorm without trained weights); K-means (K=8) runs on those, L2-normalized; FeatUp's JBU upsamples them 16 times guided by the input image (DINO v1 14×14 → 224×224, DINOv2 16×16 → 256×256); they are resized to 224×224, L2-normalized, and each pixel takes its nearest patch-level centroid. Group attention stays the mean of the patch attention over each group's patches.

A4 record, printed at startup for each model: `model=<id> upsampler=featup_jbu execution=cuda kernel checkpoint=<url> sha256=<hash>`. Pinned: FeatUp commit `6b5a6c0e91f75e69194807128dcbc39c3084a30d`, checkpoints `dino16_jbu_stack_cocostuff.ckpt` (A) and `dinov2_jbu_stack_cocostuff.ckpt` (B) (SHA-256 checked before loading, see `models/featup_jbu.py`). Each of our pinned backbones gives the same features and upsampled output as FeatUp's own hub model (`tests/test_featup.py`, to 1e-4).

## Tests

```bash
pytest -q
```

CI installs only `requirements.txt`, so the real-model tests (`tests/test_dinov2.py`, `test_encoders.py`, `test_featup.py`) are skipped there. Run them locally with `requirements-ml.txt` installed; `SEESAW_DEVICE=cpu pytest -q tests/test_dinov2.py` forces the CPU path.

## Repeatability run (plan p.11)

With the server running (real models, FeatUp, on the lab machine):

```bash
python -m tools.bench_probe --runs 10 --json bench.json
```

Probes each fixture image `--runs` times in its own session, matching each probe against the previous one as the client does (E3). Prints the first probe of the run as cold and the warm median and min–max per model and stage (encode, cluster, featup, assign, match, server total, client round trip), plus how many warm label maps equal the previous one. It prints a warning against a mock server. The server's warm-up runs the encoders, FeatUp, K-means and the matching table, so the cold probe no longer pays the scikit-learn import (about 10 s on a Mac before 3 Dec).

## Model B comparison (E4, 30 Nov; decided 2 Dec)

```bash
python tools/compare_models.py --device auto                      # lab machine, with FeatUp
python tools/compare_models.py --device auto --upsampler nearest  # laptop, without FeatUp
```

This is the record of how model B was chosen, so it keeps DINOv2 (model A at the time) as its reference. Runs DINOv2 and the candidates CLIP ViT-B/16 (`clip_vitb16`), DINO v1 ViT-S/16 (`dino_vits16`) and supervised ViT-S/16 (`vit_s16_sup`) on `fixtures/images/*.png` (or `--images ...`, each 224 × 224), 10 probes each (`--runs`). Writes `comparison-out/` (git-ignored): one grid per image (input, groups, attention heatmap, groups × attention) and `metrics.md` / `metrics.json` with encode, K-means and FeatUp time, peak GPU memory, attention checks and agreement with DINOv2 (adjusted Rand index).

As plan p.7 asks ("FeatUp where available"), every model gets its own FeatUp JBU checkpoint (`clip`, `dino16`, `vit` next to `dinov2`, SHA-256 pinned in `models/featup_jbu.py`) and the same pixel labels as the server: ChannelNorm, K-means on patches, nearest patch-level centroid per pixel; attention stays per patch. All candidates use ImageNet normalization and the token path FeatUp's upsamplers were trained on; `tests/test_featup.py` checks each against FeatUp's own hub model (to 1e-4). Without FeatUp the default `--upsampler featup` exits with a hint, as the server does.

## Fixtures

`fixtures/contract/` holds the contract fixtures used by mock mode and client tests. Regenerate with:

```bash
python tools/make_fixtures.py               # synthetic maps; keeps the real model A in paired_valid.json
```

```bash
python tools/make_fixtures.py --with-real   # also recompute model A with DINO v1 (needs requirements-ml.txt)
```

`fixtures/images/` holds the two test images from the paper's scenes; see `fixtures/images/ATTRIBUTION.md`.

## Layout

| Path | Purpose |
| --- | --- |
| `server.py` | FastAPI app and command line |
| `contract.py` | Request parsing and validation, response bodies |
| `mock.py` | Mock backend and scenarios |
| `models/base.py` | Shared encoder pieces: output type, devices, input normalization, CLS attention hook |
| `models/dinov2.py` | DINOv2 (model B) loading and the real backend, which serves both models |
| `models/featup_jbu.py` | FeatUp JBU upsamplers: pinned checkpoints per model, availability check |
| `models/dino_v1.py` | DINO v1 (model A) loading |
| `models/candidates.py` | Encoder registry and the chosen `MODEL_A` / `MODEL_B` |
| `models/clip_vit.py`, `vit_sup.py` | The other model B candidates (comparison only) |
| `tools/compare_models.py` | Model B comparison script |
| `processing/grouping.py` | K-means, group numbering, group attention, upsampling, PNG (numpy only) |
| `processing/history.py` | Centroids of recent probes per session and model |
| `processing/matching.py` | E3 matching: one-to-one group assignment by centroid cosine similarity (numpy only) |
| `tools/make_fixtures.py` | Fixture generator |

## Attributions

| Component | Source | License |
| --- | --- | --- |
| DINO v1 ViT-S/16 (model A) | [facebookresearch/dino](https://github.com/facebookresearch/dino), Caron et al., *Emerging Properties in Self-Supervised Vision Transformers*, ICCV 2021 | Apache 2.0 |
| DINOv2 ViT-S/14 (model B) | [facebookresearch/dinov2](https://github.com/facebookresearch/dinov2), Oquab et al., *DINOv2: Learning Robust Visual Features without Supervision*, TMLR 2024 | Apache 2.0 |
| FeatUp JBU upsamplers | [mhamilton723/FeatUp](https://github.com/mhamilton723/FeatUp), Fu et al., *FeatUp: A Model-Agnostic Framework for Features at Any Resolution*, ICLR 2024 | MIT |
| CLIP fork (comparison only) | [mhamilton723/CLIP](https://github.com/mhamilton723/CLIP) | MIT |
| Test images | the paper's scenes, see `fixtures/images/ATTRIBUTION.md` | see that file |

## Notes

- DINO v1 and DINOv2 come from the `facebookresearch/dino` and `facebookresearch/dinov2` torch hubs at pinned commits (`HUB_REPO` in `models/dino_v1.py` and `models/dinov2.py`); only the upsampler comes from FeatUp. Plan p.7 allows another copy of the backbone if it gives the same features, which `tests/test_featup.py` checks.
- Groups are numbered by image-space height (top group = 0) on a reset; with `match_against` they take the matched probe's IDs ([docs/api.md](../docs/api.md)).
- Timings measured on a laptop are for debugging only. Reported latencies come from the lab PC.
