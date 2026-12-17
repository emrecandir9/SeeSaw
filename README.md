<h1 align="center">See/Saw</h1>

<p align="center">
  Probing Vision Transformer attention inside a 3D scene, on a Meta Quest 3S.
</p>

<p align="center">
  <img src="docs/evidence/headset-2026-12-15/040s_street_groups.jpg" width="32%" alt="Street scene with DINO v1 feature groups painted on the walls, door and props">
  <img src="docs/evidence/headset-2026-12-15/159s_living_room_wall_4_groups.jpg" width="32%" alt="Living room wall with four DINO v1 groups: the wall, the side wall, the TV and furniture, and the floor">
  <img src="docs/evidence/headset-2026-12-15/187s_real_world_groups_paint60.jpg" width="32%" alt="Passthrough camera view of a lab desk with DINO v1 groups painted at 60 percent opacity over the monitors, wall and desk">
</p>
<p align="center">
  <sub>Captured in the headset with DINO v1 groups. Left: street scene. Middle: living room wall with four groups: wall, side wall, TV and furniture, floor. Right: real world through the passthrough camera, painted at 60 % so the room stays visible.</sub>
</p>

## Overview

The user aims a controller and captures a view. A Python server runs a frozen ViT on the capture, groups its patch features into clusters, upsamples them with FeatUp, and returns each group with its attention. The Godot client paints the groups back onto the scene geometry, brighter where attention is higher. A world-space lens shows a second model's grouping of the same capture, so the two models can be compared on the same surfaces.

- **Model A:** DINO v1 ViT-S/16, painted on the scene.
- **Model B:** DINOv2 ViT-S/14, shown inside the lens, with an optional mode that shows only where the models disagree.
- **Modes:** Virtual room (test room, living room, street, saloon) and Real world (Quest passthrough camera, groups shown on a window over the camera view).

This is a reimplementation of *See/Saw: Embodied Probing of Vision Transformer Attention in Virtual Reality* (Xie and Lin, SIGGRAPH Posters 2026), built from scratch for the Augmented and Virtual Reality course at the University of Bordeaux.

## Latency

Quest 3S connected over USB to a GPU machine, with FeatUp on (warm medians):

| | Lens off (model A) | Lens on (models A and B) |
| --- | --- | --- |
| Trigger press to result | about 123 ms | about 155 ms |
| Server time | about 37 ms | about 71 ms |

These combine the [headset run](docs/evidence/headset-2026-12-11-moneo/README.md) (FeatUp off: 98.5 and 100.4 ms press to result, 12.6 and 16.6 ms on the server) with the FeatUp stage measured on the GPU server: 24.8 ms for DINO v1 and 29.8 ms for DINOv2 ([bench](docs/evidence/e3/jessica-bench-2026-12-03.md)).

## Installation

Requirements:

- A machine with an NVIDIA GPU, CUDA and `nvcc` for the server (FeatUp compiles a CUDA kernel). Without a GPU the server runs with coarser labels or in mock mode.
- Python 3.11
- Godot 4.7.2-stable, standard build
- For the headset: a Meta Quest 3S in developer mode, Android Studio (SDK Platform 36, Build-Tools 36.1.0, Platform-Tools, Command-line Tools) and a USB-C cable

### 1. Server

```bash
git clone https://github.com/emrecandir9/SeeSaw.git
cd SeeSaw/sidecar
python3.11 -m venv .venv
source .venv/bin/activate
```

Install the CUDA build of PyTorch for your CUDA version from [pytorch.org](https://pytorch.org), then:

```bash
pip install "setuptools<81" wheel
pip install --no-build-isolation -r requirements-ml.txt
pip install --no-deps --no-build-isolation -r requirements-featup.txt
```

`requirements-featup.txt` needs `nvcc` matching PyTorch's CUDA version. To work on the Godot client only, `pip install -r requirements.txt` is enough for mock mode.

### 2. Godot client for the Quest

1. In Godot, open **Editor → Editor Settings → Export → Android** and set *Java SDK Path* (Android Studio's `jbr` folder) and *Android SDK Path*.
2. Install the export templates: **Editor → Manage Export Templates → Download and Install**.
3. Open `godot/project.godot`, then **Project → Install Android Build Template**.
4. Turn on developer mode for the headset in the Meta Horizon phone app, connect it by USB-C and accept *Allow USB debugging* in the headset.

The OpenXR plugin and the *SeeSaw Quest* export preset are already in the repository. Details and troubleshooting: [docs/camera-probe.md](docs/camera-probe.md#one-time-setup).

## Running

Start the server from `sidecar/`. On first start it downloads the DINO v1 and DINOv2 weights (about 90 MB each) and the FeatUp checkpoints.

```bash
python server.py                       # real models with FeatUp
python server.py --upsampler nearest   # real models without FeatUp (no CUDA)
python server.py --mock                # fixture answers, no models
```

Check that it answers with `curl http://127.0.0.1:8765/health`.

**On the Quest:** let the headset reach the server over the cable, then deploy from Godot with the **Remote Deploy** button (Android icon, top right), preset *SeeSaw Quest*. Allow the camera permission the first time.

```bash
tools/quest.sh connect
```

To install a prebuilt APK instead, export it to `build/seesaw-quest.apk` and run `tools/quest.sh install`, which also connects the headset and starts the app.

**On the desktop** (no headset): open `godot/project.godot` and press Play.

Controls for both are listed in [docs/camera-probe.md](docs/camera-probe.md#every-time). To run the server on a remote GPU machine or over Wi-Fi, see the same document.

## Repository layout

| Path | Contents |
| --- | --- |
| `sidecar/` | Python server: models, clustering, FeatUp, `/probe` endpoint, tests |
| `godot/` | Godot client: XR rig, scenes, shaders, lens, UI |
| `tools/` | Quest install script, prop downloader, client test loops |
| `docs/` | API contract, testing, implementation plan, headset evidence |

## Documentation

- [API contract](docs/api.md) for `/probe`
- [Testing](docs/testing.md): how to run every suite, and the acceptance record
- [Implementation plan](docs/plan/SeeSaw_Implementation_Plan_v2.pdf)
- [Contributing](CONTRIBUTING.md)

## Team

| Member | Area |
| --- | --- |
| Emre Candir ([@emrecandir9](https://github.com/emrecandir9)) | Python server: models, attention, clustering, FeatUp, matching |
| Gloria García Cuenco ([@gloriacuenco](https://github.com/gloriacuenco)) | XR, capture rig, networking, final assembly |
| Biswarup Mukherjee ([@BiswarupMukherjee1](https://github.com/BiswarupMukherjee1)) | Scenes, shaders, projection and overlay |
| Yernur Polatbek ([@KurosJS](https://github.com/KurosJS)) | Comparison lens, latency HUD, test documentation |

## Credits

| Component | Source | License |
| --- | --- | --- |
| See/Saw paper (Xie and Lin, SIGGRAPH Posters 2026) | Design reference, no code reused | Cited |
| DINO ViT-S/16 (Caron et al., 2021) | [facebookresearch/dino](https://github.com/facebookresearch/dino) | Apache-2.0 |
| DINOv2 ViT-S/14 (Oquab et al., 2023) | [facebookresearch/dinov2](https://github.com/facebookresearch/dinov2) | Apache-2.0 |
| FeatUp JBU upsamplers (Fu et al., ICLR 2024) | [mhamilton723/FeatUp](https://github.com/mhamilton723/FeatUp) | MIT |
| CLIP fork used by FeatUp | [mhamilton723/CLIP](https://github.com/mhamilton723/CLIP) | MIT |
| timm (model B comparison only) | [huggingface/pytorch-image-models](https://github.com/huggingface/pytorch-image-models) | Apache-2.0 |
| Godot Engine 4.7.2 | [godotengine.org](https://godotengine.org) | MIT |
| Godot OpenXR Vendors plugin | [GodotVR/godot_openxr_vendors](https://github.com/GodotVR/godot_openxr_vendors) | MIT; vendor loaders Apache-2.0; Meta OpenXR SDK under its own license |
| 55 furniture and street props | [Poly Haven](https://polyhaven.com/models), authors in [CREDITS.md](godot/assets/props/CREDITS.md) | CC0 1.0 |

Other Python dependencies are listed in [sidecar/requirements*.txt](sidecar) under their own licenses.
