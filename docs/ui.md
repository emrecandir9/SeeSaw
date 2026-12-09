# Y1/Y2: latency HUD, comparison lens and UI preview

Owner: Yernur. Binding plan: [v2, 25 November 2026](plan/SeeSaw_Implementation_Plan_v2.pdf), pages 4–5, 8–10. Acceptance IDs: A9 (HUD) and the controls part of A8 (lens).

Desktop-tested against the mock and the real DINOv2 sidecar. It is **not** lab-PC or headset acceptance: see [Evidence](#evidence).

## Try it: open Godot, press F6

1. Start a sidecar from `sidecar/`: `python server.py --mock` (fixture maps, labeled MOCK on the HUD; has a model B) or `python server.py` (the real model with FeatUp; on a machine without FeatUp, `python server.py --upsampler nearest`). The real server serves model A (DINO v1) and model B (DINOv2).
2. Open `godot/project.godot` in Godot 4.7.2 and press **Play** (F5): the start menu opens; choose **Virtual room**, then a room. (Or open `scenes/UIPreview.tscn` and press **F6**.)

Desktop controls: WASD move, hold the right mouse button to look, click or Space capture, **L** lens on/off, **F** pin the lens in the world, **B** lens disagreement mode, mouse wheel lens distance, **[ ]** lens size, **R** reset. The backend is `http://127.0.0.1:8765/probe` unless the `SEESAW_ENDPOINT` environment variable says otherwise.

`UIPreview` is a preview, not the release assembly (that is `MainXR`, G3). It puts DemoWorld in MainXR's `WorldSlot` like Biswarup's `DemoWorldViewer`, but each capture goes through the real `ProbeClient` to the running sidecar and the response is painted on the room, with the HUD and the lens attached. It asks the sidecar's `/health` which models it serves; model B is the first one that is not model A.

### In a Quest 3 over Link (no Android export)

The project runs on the PC and streams to the headset, so the editor's Play button is enough.

1. A **Windows** PC with the **Meta Horizon Link** app (Link is Windows-only). Connect the Quest by USB-C (Link) or Wi-Fi (Air Link) and enter Link from the headset.
2. In the Link app: Settings → General → set Meta Horizon Link as the **active OpenXR runtime**.
3. In Godot: **Debug → Customize Run Instances…**, put `--xr-mode on` in the main run arguments. This is stored in your local editor data, not in `project.godot` (Gloria's file), so it changes nothing for the team.
4. Start the sidecar, open `scenes/UIPreview.tscn`, press **F6**, put the headset on.

Headset controls: the right trigger captures (MainXR); the right thumbstick walks forward, back, left and right in the direction you look (MainXR, 1.5 m/s), stopping at walls and furniture and sliding along them; the left controller holds the lens: trigger on/off, **X** pin/unpick, **Y** disagreement mode, thumbstick up/down further/nearer, left/right smaller/bigger, thumbstick click help; the right grip steps the number of groups (auto, 2..8). The same controls and the same info card as the real world ([camera-probe.md](camera-probe.md)): the card sits below your line of sight, with the latency HUD to its right while help is on.

Not yet verified on hardware: no one on the team has run any scene in a headset yet (G1/B2 notes say the same).

## Y1: latency HUD

After every completed probe:

- **Backend mode.** `MOCK BACKEND | fixture maps, not a model` in orange, or `REAL BACKEND` in green. A mock result is never presented as real.
- **Status.** `Ready`, `Busy | inference running 1.2 s` (counts up while the request runs), `Applied`, `Result not applied` (the consumer discarded it), `Error: <reason>` (timeout, transport, HTTP or validation failure; the previous result stays on screen), `Session reset`.
- **Timings, all in ms.** Client total (submit to validated reply, measured by the G2 client), capture to result (from the G1 capture timestamp, when the context has `captured_usec`), server total (no upload or network), and each model's `encode`, `cluster`, `featup`, `assign` and `match` stage. `-` means the stage did not run (`null` in the response). Times under 10 ms keep two decimals so a 0.03 ms stage does not read as zero.
- **Model identity.** Each result's model ID, its role (`A` or `B`, when `set_model_ids` was called) and its upsampler. `nearest` is shown as `(not FeatUp)`, because it does not satisfy A4.

The panel is a world-space node (`Label3D`s on a dark plate), not a `CanvasLayer`, because a `CanvasLayer` is not drawn into the XR view. It renders on top of the scene, in both eyes and on the desktop. All of it is on render layer 2, which the capture camera (cull mask 1) does not see, so the panel never appears in the image sent to the model.

```gdscript
var hud: SeeSawLatencyHUD = preload("res://scenes/LatencyHUD.tscn").instantiate()
add_child(hud)
hud.follow = camera                  # XRCamera3D in the headset, DesktopHead on the desktop
hud.bind_client(probe_client)        # G2 ProbeClient: listens to result_ready and state_changed
hud.set_model_ids(model_a, model_b)  # optional: labels results "A" and "B", like the lens
hud.set_status("error", "...")       # optional: the assembly's own messages, in the same place
```

The HUD only listens: it never acknowledges, applies or discards a result. `bind_client` accepts any node with the ProbeClient's `result_ready` and `state_changed` signals.

| Property | Default | Meaning |
| --- | --- | --- |
| `follow` | none | The panel follows this node. Unset: it stays where it was placed. |
| `offset` | `(-0.32, -0.14, -0.6)` | Top-left corner of the panel in the followed node's space, in metres (lower left, 0.6 m ahead), so the centre of view stays free for the overlay. |
| `scale` (Node3D) | `1` | Scale the whole node to change the text size after the headset readability check. |

## Y2: comparison lens controls

The lens is a disc held in front of a holder: model B inside, model A outside. Biswarup's overlay draws it ([overlay.md](overlay.md#comparison-lens-b2)); this scene owns the controls, the rim, the A/B labels and the interface values (plan p.4): centre (world), plane normal, radius, enabled flag, model A/B IDs.

```gdscript
var lens: SeeSawComparisonLens = preload("res://scenes/ComparisonLens.tscn").instantiate()
add_child(lens)
lens.attach(overlay, model_a, model_b)  # SeeSawOverlay; sets its model IDs, then set_lens every frame
lens.holder = left_controller           # or the desktop camera (then set_distance(1.3), set_radius(0.4))
lens.bind_controller(left_controller)   # headset buttons; desktop keys work without this
client.submit(png, context, lens.requested_models())  # [A] while off, [A, B] while on
```

| Control | Headset (left controller) | Desktop |
| --- | --- | --- |
| Lens on/off | trigger | L |
| Pin in the world / pick back up | X | F |
| Disagreement mode on/off (optional) | Y | B |
| Further / nearer | thumbstick up / down | mouse wheel |
| Bigger / smaller | thumbstick right / left | ] / [ |

Behavior:

- **Toggle.** Off: the overlay shows A everywhere, only model A is requested, and the B layer is cleared so an old B result cannot reappear when the lens comes back on.
- **Positioning.** Held: the disc hangs `distance` metres along the holder's forward axis and faces along it. Pinned: it stays where it is in the world (rim turns light blue) so the user can walk around it. A held lens on a controller that loses tracking is hidden rather than left at a stale pose.
- **Resizing.** Radius 0.05–0.8 m, distance 0.15–3 m.
- **Labels.** Above the rim: `Inside: <model B>` and `Outside: <model A>`, with readable names for the chosen models (`DINO v1` for `dino_vits16`, `DINOv2` for `dinov2_vits14`; any other ID as it is), `(no B result yet: probe to fill)` until a B result exists, `no model B on this backend` when there is none, the disagreement line (while the mode is off, a hint: `Y: show only where the models disagree` with a controller bound, `B key: …` on the desktop), and `pinned`. The label grows with the distance so it reads the same size.
- **Disagreement mode** (optional, off by default). Inside the lens, B is painted only where its grouping differs from A's; where the two models agree the lens stays clear. The overlay matches each B group to the A group it overlaps most (one-to-one, largest overlaps first, about 1 ms per paired result), and a painted B pixel takes the color of its matched A group, so equal colors mean "the same group". The label adds `Disagreement: shown where the models differ (NN% agree)`, the share of the capture where both models put a pixel in matching groups. The matching needs A and B from the same capture, which every probe taken while the lens is on gives; until then the label says `probe to compare the models` and the lens shows B as usual. The mode stays set when the lens is switched off and on. Nothing changes in the `/probe` API or the sidecar.
- The rim and labels are on render layer 2, so the capture camera never sees them.

The default action map already binds every action used here (`trigger_click`, `ax_button`, `primary` on the left hand), so `project.godot` and the action map need no change.

## Tests

```text
godot --headless --path godot --script res://scripts/ui/test_latency_hud.gd
godot --headless --path godot --script res://scripts/ui/test_comparison_lens.gd
python tools/test_ui_loop.py --godot <godot executable> [--shots DIR]
```

- `test_latency_hud.gd` drives the HUD through a stand-in client with the ProbeClient's signals and `paired_valid.json`: ready, busy with counting time, applied, discarded, timeout error (the last timings stay), reset (not shown as an error), every stage and total with units for both models, mock and real labels, FeatUp label, a single-model result replacing a paired one, following and facing the camera, the plate fitting the text, every visual on layer 2.
- `test_comparison_lens.gd` checks the values reaching a real `SeeSawOverlay`: model IDs, centre in front of the holder, normal, radius, enabled; requested models off/on/without B; following, pinning, unpinning; resize and distance with clamping; switching off clears B; disagreement mode via B and Y, reaching the overlay, its label lines with and without an aligned pair; the left controller's trigger and X; an untracked controller hides the lens; labels; layer 2.
- `tools/test_ui_loop.py` starts the mock sidecar and runs `test_ui_preview.gd` (needs a display): models come from `/health`, a capture is painted and timed on the HUD and advances model A's matching history, the lens adds model B to the next probe and both layers are painted, R clears everything. Run `test_ui_preview.gd` directly with `SEESAW_ENDPOINT` pointing at a real sidecar to check the real loop.

## Evidence

2 Dec 2026, Yernur: Linux, NVIDIA RTX 3060, Godot `4.7.2.stable.official.ed1daf0bf`, Compatibility renderer, desktop only. Real backend: `server.py` (nearest upsampling, no FeatUp on this machine), DINOv2 ViT-S/14 on CUDA, torch 2.14.0+cu130. `test_latency_hud.gd`, `test_comparison_lens.gd`, `test_ui_loop.py` (mock) and `test_ui_preview.gd` (real backend): all PASS.

| Image | Shows |
| --- | --- |
| [hud_busy.png](evidence/y1/hud_busy.png) | Busy, 0.5 s into an 800 ms mock delay (`--delay-ms 800`) |
| [hud_mock_applied.png](evidence/y1/hud_mock_applied.png) | Mock paired result applied: client total 822.5 ms, server total 817.2 ms, both models' stages (the mock reports 0.00 for every stage) |
| [hud_error.png](evidence/y1/hud_error.png) | Backend unreachable: the error is shown and the previous timings stay |
| [hud_real_applied.png](evidence/y1/hud_real_applied.png) | Real backend, `sidecar/fixtures/images/image1.png`, 10th consecutive probe (warm): client total 62.7 ms, capture to result 63.9 ms, server total 46.0 ms, encode 6.71 ms, cluster 36.8 ms, assign 0.04 ms, FeatUp and matching not run |
| [preview_mock_a.png](evidence/y2/preview_mock_a.png) | `UIPreview`, mock: lens off, model A painted on the room |
| [preview_mock_lens.png](evidence/y2/preview_mock_lens.png) | `UIPreview`, mock: lens on, model B (mirrored stand-in) inside the rim, A outside, labels, both models on the HUD |
| [preview_real_a.png](evidence/y2/preview_real_a.png) | `UIPreview`, real backend: DINOv2 groups of the captured view painted on the room; first (cold) probe: client total 1856.6 ms, of which cluster 1826.2 ms |

Disagreement mode, 6 Dec 2026, Emre: macOS (Apple M5), Godot `4.7.2.stable.official.ed1daf0bf`, Compatibility renderer, desktop only. Real backend on jessica (RTX 4000 Ada, both models with FeatUp JBU on CUDA) through an SSH tunnel. `test_ui_preview.gd` against it: PASS, A/B agreement on the test-room capture 80.1 %. `test_comparison_lens.gd`, `test_lens.gd`, `test_ui_loop.py` and `test_overlay_loop.py` (mock): PASS.

| Image | Shows |
| --- | --- |
| [real_lens.png](evidence/lens-disagreement/real_lens.png) | Real models, lens on: DINOv2's groups inside the rim in its own colors |
| [real_disagreement.png](evidence/lens-disagreement/real_disagreement.png) | The same capture with disagreement mode on: the brick wall both models group alike stays clear; only the strips where DINOv2 groups differently are painted, in the matched DINO v1 colors; label "80% agree" |
| [test_lens_disagreement.png](evidence/lens-disagreement/test_lens_disagreement.png) | `test_lens.gd` with known maps: inside the lens only the region where B differs from A is painted |

These runs are on a development machine, not the lab PC. Still open: readability of the HUD and lens labels in the headset, the lens in both eyes on hardware (A8 with the chosen real model B), and lab-PC timings once the assembly wires the HUD and lens into `MainXR`.
