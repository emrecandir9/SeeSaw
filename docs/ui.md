# Y1: latency HUD

Owner: Yernur. Binding plan: [v2, 25 November 2026](plan/SeeSaw_Implementation_Plan_v2.pdf), pages 4–5, 8–10. Acceptance ID: A9.

This is a desktop-tested increment against the mock sidecar. It is **not** lab-PC or headset acceptance: see [Evidence](#evidence).

## What it shows

After every completed probe:

- **Backend mode.** `MOCK BACKEND | fixture maps, not a model` in orange, or `REAL BACKEND` in green. A mock result is never presented as real.
- **Status.** `Ready`, `Busy | inference running 1.2 s` (counts up while the request runs), `Applied`, `Result not applied` (the consumer discarded it), `Error: <reason>` (timeout, transport, HTTP or validation failure; the previous result stays on screen), `Session reset`.
- **Timings, all in ms.** Client total (submit to validated reply, measured by the G2 client), capture to result (from the G1 capture timestamp, when the context has `captured_usec`), server total (no upload or network), and each model's `encode`, `cluster`, `featup`, `assign` and `match` stage. `-` means the stage did not run (`null` in the response). Times under 10 ms keep two decimals so a 0.03 ms stage does not read as zero.
- **Model identity.** Each result's model ID, its role (`A` or `B`, when `set_model_ids` was called) and its upsampler. `nearest` is shown as `(not FeatUp)`, because it does not satisfy A4.

The panel is a world-space node (`Label3D`s on a dark plate), not a `CanvasLayer`, because a `CanvasLayer` is not drawn into the XR view. It renders on top of the scene, in both eyes and on the desktop. All of it is on render layer 2, which the capture camera (cull mask 1) does not see, so the panel never appears in the image sent to the model.

## Wiring it in (assembly)

```gdscript
var hud: SeeSawLatencyHUD = preload("res://scenes/LatencyHUD.tscn").instantiate()
add_child(hud)
hud.follow = camera                  # XRCamera3D in the headset, DesktopHead on the desktop
hud.bind_client(probe_client)        # G2 ProbeClient: listens to result_ready and state_changed
hud.set_model_ids(model_a, model_b)  # optional: labels results "A" and "B", like the lens
```

The HUD only listens: it never acknowledges, applies or discards a result. `bind_client` accepts any node with the ProbeClient's `result_ready` and `state_changed` signals.

| Property | Default | Meaning |
| --- | --- | --- |
| `follow` | none | The panel follows this node. Unset: it stays where it was placed. |
| `offset` | `(-0.32, -0.14, -0.6)` | Top-left corner of the panel in the followed node's space, in metres (lower left, 0.6 m ahead), so the centre of view stays free for the overlay. |
| `scale` (Node3D) | `1` | Scale the whole node to change the text size after the headset readability check. |

## Test

```text
godot --headless --path godot --script res://scripts/ui/test_latency_hud.gd
```

`test_latency_hud.gd` drives the HUD through a stand-in client with the ProbeClient's signals and the contract fixture `paired_valid.json`. It checks ready, busy with counting time, applied, discarded, timeout error (the last timings stay), reset (not shown as an error), every stage and total with units for both models, the mock and real labels, the FeatUp label, a single-model result replacing a paired one, the panel following and facing the camera, and the plate fitting the text.

## Evidence

2 Dec 2026, Yernur: Linux, NVIDIA RTX 3060, Godot `4.7.2.stable.official.ed1daf0bf`, Compatibility renderer, desktop only. `test_latency_hud.gd`: PASS. Live run: the real G2 `ProbeClient` against `server.py --mock --delay-ms 800`, a paired A/B request, then a request to a closed port:

| Image | Shows |
| --- | --- |
| [hud_busy.png](evidence/y1/hud_busy.png) | Busy, 0.5 s into the 800 ms mock delay |
| [hud_mock_applied.png](evidence/y1/hud_mock_applied.png) | Mock paired result applied: client total 822.5 ms, server total 817.2 ms, both models' stages (the mock reports 0.00 for every stage) |
| [hud_error.png](evidence/y1/hud_error.png) | Backend unreachable: the error is shown and the previous timings stay |
| [hud_real_applied.png](evidence/y1/hud_real_applied.png) | Real backend (`server.py`, DINOv2 ViT-S/14 on CUDA, RTX 3060, torch 2.14.0+cu130), `sidecar/fixtures/images/image1.png`, 10th consecutive probe (warm): client total 62.7 ms, capture to result 63.9 ms, server total 46.0 ms, encode 6.71 ms, cluster 36.8 ms, assign 0.04 ms, FeatUp and matching not run |

The real-backend run is on a development machine, not the lab PC. Still open for A9: readability in the Quest headset (text size and position), and lab-PC timings once the assembly wires the HUD into `MainXR`.
