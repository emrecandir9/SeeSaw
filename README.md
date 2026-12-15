# See/Saw

A Meta Quest 3S VR proof of concept for probing Vision Transformer attention in a 3D scene. The user aims a controller and captures a view. A Python sidecar runs a frozen DINO v1 ViT-S/16 (model A) on the capture, groups the patch features into eight clusters, upsamples them with FeatUp, and returns the groups with their attention. The Godot client paints those groups back onto the scene geometry and colors them by attention. A world-space lens shows a second model's grouping of the same capture (model B, DINOv2 ViT-S/14), so the two models can be compared on the same surfaces.

The project reimplements *See/Saw: Embodied Probing of Vision Transformer Attention in Virtual Reality* (Xie and Lin, SIGGRAPH Posters 2026) for the Augmented and Virtual Reality course, University of Bordeaux. Everything is built from scratch in this repository.

## Status

Updated 15 Dec 2026. The mandatory features run together in the headset, and every acceptance row except A12 has headset evidence.

- **Works on the Quest 3S** as a native app: a start menu with two modes, **Virtual room** (four rooms: test room, living room, street, saloon) and **Real world** (the Quest passthrough camera, groups shown on a window over the camera view). Both use the real models with FeatUp on a GPU machine reached over the USB cable or Wi-Fi.
- **Latency on the headset** (Biswarup, CREMI machine, headset on USB): median 98.5 ms from trigger press to result with the lens off and 100.4 ms with it on; 12.6 and 16.6 ms on the server. That run had no FeatUp, which adds about 25–30 ms of server time per model. Evidence: [latency run](docs/evidence/headset-2026-12-11-moneo/README.md).
- **Headset sessions:** [11 Dec](docs/evidence/headset-2026-12-11/quest-session-review.md) and [15 Dec, the presentation run](docs/evidence/headset-2026-12-15/README.md).
- **Still open:** a clean-checkout run by a teammate (A12). Status per row: [acceptance record](docs/testing.md#acceptance-record).
- **Out of scope:** painting the real room's surfaces (MR, stage 2); the real world uses a flat window instead. See [known limitations](docs/testing.md#known-limitations-so-far).

## Quick start

1. **Backend** (GPU machine, Python 3.11): set up `sidecar/` as in [sidecar/README.md](sidecar/README.md), then `python server.py` from `sidecar/` (real models with FeatUp). For Godot work without the model stack, `python server.py --mock` answers with fixtures; mock output is never evidence.
2. **Desktop** (no headset): open `godot/project.godot` in Godot 4.7.2 and press Play. The start menu opens; controls are in [docs/camera-probe.md](docs/camera-probe.md#every-time).
3. **Quest 3S:** one-time Android setup and deployment in [docs/camera-probe.md](docs/camera-probe.md#one-time-setup). Build and install with Godot's Remote Deploy, or export an APK to `build/seesaw-quest.apk` (not in git) and run `tools/quest.sh install`, which also connects the headset to the backend over USB. `tools/quest.sh pull-logs` copies the app's logs.
4. **Tests:** every suite and its command is in [docs/testing.md](docs/testing.md#running-every-test). The `/probe` contract is [docs/api.md](docs/api.md).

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

## Credits and licenses

| What | Used for | Source | License |
| --- | --- | --- | --- |
| *See/Saw: Embodied Probing of Vision Transformer Attention in Virtual Reality*, Xie and Lin, SIGGRAPH Posters 2026 | The design this project reimplements | Paper | Cited, no code reused |
| DINO ViT-S/16 (Caron et al., 2021) | Model A, code and pretrained weights | [facebookresearch/dino](https://github.com/facebookresearch/dino), loaded with `torch.hub` at a pinned commit | Apache-2.0 |
| DINOv2 ViT-S/14 (Oquab et al., 2023) | Model B, code and pretrained weights | [facebookresearch/dinov2](https://github.com/facebookresearch/dinov2), loaded with `torch.hub` at a pinned commit | Apache-2.0 |
| FeatUp JBU upsamplers (Fu et al., ICLR 2024) | Pixel labels for both models; pretrained `dino16` and `dinov2` JBU checkpoints, SHA-256 pinned | [mhamilton723/FeatUp](https://github.com/mhamilton723/FeatUp) | MIT |
| CLIP (fork used by FeatUp) | Model B comparison script only | [mhamilton723/CLIP](https://github.com/mhamilton723/CLIP) | MIT |
| timm | Supervised ViT candidate in the model B comparison | [huggingface/pytorch-image-models](https://github.com/huggingface/pytorch-image-models) | Apache-2.0 |
| PyTorch, torchvision, scikit-learn, FastAPI and the other Python packages | Sidecar | [sidecar/requirements*.txt](sidecar) | Their own open-source licenses |
| Godot Engine 4.7.2 | Client | [godotengine.org](https://godotengine.org) | MIT |
| Godot OpenXR Vendors plugin | Quest build | [GodotVR/godot_openxr_vendors](https://github.com/GodotVR/godot_openxr_vendors), in `godot/addons/godotopenxrvendors/` | MIT; vendor loaders under Apache-2.0, and the Meta OpenXR SDK under its own license (`meta/LICENSE-SDK`) |
| 55 furniture and street props | Living room, street and saloon scenes | [Poly Haven](https://polyhaven.com/models), downloaded by `tools/fetch_props.py`; authors in [godot/assets/props/CREDITS.md](godot/assets/props/CREDITS.md) | CC0 1.0 |
