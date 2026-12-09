# See/Saw

A Meta Quest 3S VR proof of concept for probing Vision Transformer attention in a 3D scene. The user aims a controller and captures a view. A Python sidecar runs a frozen DINO v1 ViT-S/16 (model A) on the capture, groups the patch features into eight clusters, upsamples them with FeatUp, and returns the groups with their attention. The Godot client paints those groups back onto the scene geometry and colors them by attention. A world-space lens shows a second model's grouping of the same capture (model B, DINOv2 ViT-S/14), so the two models can be compared on the same surfaces.

The project reimplements *See/Saw: Embodied Probing of Vision Transformer Attention in Virtual Reality* (Xie and Lin, SIGGRAPH Posters 2026) for the Augmented and Virtual Reality course, University of Bordeaux. Everything is built from scratch in this repository.

## Status

G3 recovery integrates the launcher, capture/depth, asynchronous client, four environments,
surface overlay, HUD and comparison lens on current main. Local desktop acceptance with
a delayed HTTP mock passes; real-model lab-PC, Quest and teammate clean-checkout acceptance
remain pending. See [verification and remaining gates](docs/evidence/g3/TEST_RESULTS.md).

For setup, backend modes, controls and deployment, follow
[G3 integration instructions](godot/scripts/xr/INTEGRATION.md) and
[the lab checklist](godot/scripts/xr/LAB_ACCEPTANCE.md).
The project starts at the launcher; Virtual room opens the integrated MainXR assembly.
Use explicit mock mode for a laptop demonstration; release mode defaults to real inference.

From the repository root, install `sidecar/requirements.txt` and `pytest`, then run:

```text
python tools/fetch_props.py
python tools/test_g3.py --godot PATH_TO_GODOT --output build/g3-tests
```

To explore manually, start `python server.py --mock` from `sidecar/`, then in a second
terminal at the repository root run `godot --path godot -- --desktop --g2-mock`.
This uses synthetic responses and is not real-model acceptance.

Engine: **Godot 4.7.2-stable** (standard build).

| Date | Milestone |
| --- | --- |
| 1 Dec | Single-model end-to-end VR loop on the lab PC with measured latency; model B chosen (decided 2 Dec: A = DINO v1, B = DINOv2) |
| 8 Dec | All mandatory features integrated and tested |
| 9 Dec | Clean-checkout acceptance and release candidate |
| 15 / 18 Dec | Defense / final submission |

## Plan

The full implementation plan is in [docs/plan/SeeSaw_Implementation_Plan_v2.pdf](docs/plan/SeeSaw_Implementation_Plan_v2.pdf). It covers scope, hardware, ownership, architecture, the `/probe` API contract, the model B options, the day-by-day schedule, the issue register and the acceptance matrix (A1 to A12).

## Team

| Member | Area |
| --- | --- |
| Emre Candir ([@emrecandir9](https://github.com/emrecandir9)) | Python sidecar: models A and B, attention, K-means, FeatUp, matching, mock mode |
| Gloria García Cuenco ([@gloriacuenco](https://github.com/gloriacuenco)) | XR, capture rig, project settings, networking, final assembly |
| Biswarup Mukherjee ([@BiswarupMukherjee1](https://github.com/BiswarupMukherjee1)) | Demo scene, shaders, projection and overlay |
| Yernur Polatbek ([@KurosJS](https://github.com/KurosJS)) | Comparison lens, latency HUD, optional MR, test documentation |

Each Godot scene has exactly one editor. Ask the owner to change a scene you don't own.

## Working on this repository

- `main` is the only shared branch. Keep it runnable.
- Branch from `main` as `<name>/<issue>-<short-description>`, for example `emre/E1-sidecar-baseline`.
- Open a pull request into `main`. CI must pass and one teammate must approve before it can merge.
- Releases are tags on `main` named `vX.Y.Z` (for example `v0.1.0-rc1`).

See [CONTRIBUTING.md](CONTRIBUTING.md) for the full rules.
