# Y4: test record, user guide and demo checklist

Owner: Yernur (maintains it); every owner verifies their own rows. Binding plan: [v2, 25 November 2026](plan/SeeSaw_Implementation_Plan_v2.pdf), pages 9–13. A row passes only with **commit, tester, machine and evidence** recorded (plan p.11). Desktop evidence never replaces the lab-PC + headset run.

Last updated: 2 Dec 2026, from `main` at `cccfc93` plus open PRs #18 (Y1) and #20 (Y2).

## Acceptance record

Status: **Pass** (lab PC + headset evidence recorded), **Desktop** (works on a development machine, headset/lab run pending), **Open** (not implemented yet), **Fail** (gate failed, out of the release).

| ID | Test | Owner | Status | Evidence so far | Missing |
| --- | --- | --- | --- | --- | --- |
| A1 | VR startup | Gloria | Open | Desktop fallback only ([g1-capture.md](g1-capture.md)) | First headset run: stereo, head and both controllers tracked; record runtime, renderer, connection mode |
| A2 | Probe and pose | Gloria | Desktop | `test_capture.gd` (frozen pose after moving); `test_client_loop.gd` (result lands on the saved capture after the head moved) | Aim/trigger in the headset; a delayed result after real movement |
| A3 | Real model and grouping | Emre | Desktop | Real DINOv2 ViT-S/14 on CUDA (RTX 3060, 2 Dec): `pytest` incl. `test_dinov2.py` passes; real groups painted on the room ([preview_real_a.png](evidence/y2/preview_real_a.png)) | Lab-PC run; confirm no mock output in release mode |
| A4 | FeatUp | Emre | Desktop | E2 merged: FeatUp JBU on CUDA with `nvcc`, checkpoint SHA-256 pinned, A4 record printed at startup ([sidecar/README.md](../sidecar/README.md)); both models `execution=cuda kernel` on jessica (RTX 4000 Ada), lines recorded in the [jessica run, 3 Dec](evidence/e3/jessica-bench-2026-12-03.md) | Same line on the lab PC used for the headset run, if that is another machine |
| A5 | Overlay channels | Biswarup | Desktop | `test_overlay.gd`, `test_demo_world.gd` ([overlay.md](overlay.md#evidence)) | Headset view; real map on the room |
| A6 | Frustum and occlusion | Biswarup | Desktop | Ray-cast oracle tests, sideways-step images ([overlay.md](overlay.md#evidence)) | Corners, occluders and newly revealed surfaces in the headset |
| A7 | Stable colors | Emre | Desktop | Client side ready (`match_against` from the last applied probe, G2). E3 server matching (3 Dec): `tests/test_matching.py`, `tests/test_backend_matching.py` cover nearby probes keeping IDs, a discarded late result, chained matches, unknown ID and reset, per-model history. Real models + FeatUp: 18/18 warm maps stable per model, match 1.5 ms ([jessica run, 3 Dec](evidence/e3/jessica-bench-2026-12-03.md)) | Nearby probes in the headset with the real models; reset at scene change |
| A8 | Comparison | Emre, Biswarup, Yernur | Desktop | B2 lens rendering per eye (`test_lens.gd`); Y2 controls (`test_comparison_lens.gd`, `test_ui_loop.py`, [preview_mock_lens.png](evidence/y2/preview_mock_lens.png)) | Both eyes on hardware. Done 2 Dec: A = DINO v1, B = DINOv2 chosen; paired real inference with FeatUp on jessica (`test_ui_preview.gd` PASS against it) |
| A9 | HUD and measurement | Yernur | Desktop | Y1 HUD with real per-stage and client totals ([hud_real_applied.png](evidence/y1/hud_real_applied.png)): warm client total 62.7 ms, server 46.0 ms | Readability in the headset; lab-PC timings |
| A10 | Responsiveness | Gloria | Desktop | Desktop responsiveness during slow requests ([g2-client.md](g2-client.md)) | Measured headset frame rate on the lab PC during slow inference |
| A11 | Reliability | Gloria | Desktop | `tools/test_g2.py`: repeated triggers, invalid/late results, disconnect and retry | Same in the integrated headset app |
| A12 | Reproduction | Gloria (Yernur backup) | Open | — | A teammate follows the README from a clean checkout on the lab PC (9 Dec) |
| CAM | Camera feed (required since 2 Dec) | Yernur | Desktop | Y5 native Quest app: APK builds; pipeline tested with a labeled test image against the mock and the real model ([camera-probe.md](camera-probe.md)) | First run on the Quest 3: camera feeds, orientation, permission, latency over USB |
| MR | Optional extension | Yernur | Fail | Gate failed under Link, 2 Dec ([mr-gate.md](mr-gate.md)) | Out of the release |

The 9 December G3 recovery passed local desktop HTTP/mock integration, including furnished scenes. This does not upgrade the hardware acceptance rows above; A12 and the lab/headset gates remain pending. See [the dated recovery evidence](evidence/g3/TEST_RESULTS.md).

## Running every test

From the repository root, with Godot 4.7.2 and a Python environment with `sidecar/requirements.txt` (add `requirements-ml.txt` for the real model). Rendered tests need a display and GPU, not `--headless`.

| Area | Command | Needs |
| --- | --- | --- |
| Sidecar (E) | `cd sidecar && pytest -q` | Real-model tests are skipped without `requirements-ml.txt` |
| Network client (G2) | `python tools/test_g2.py --godot <godot>` | Starts its own mock sidecars |
| Capture (G1) | `godot --path godot --xr-mode off --script res://scripts/xr/test_capture.gd -- --desktop` | Display |
| Thumbstick walking | `godot --headless --path godot --script res://scripts/xr/test_walk.gd` | — |
| Overlay (B1/B2) | `godot --path godot --script res://scripts/overlay/test_<depth\|overlay\|demo_world\|lens\|demo_viewer>.gd` | Display |
| Client loop (B) | `python tools/test_overlay_loop.py --godot <godot>` | Display; starts the mock |
| HUD (Y1) | `godot --headless --path godot --script res://scripts/ui/test_latency_hud.gd` | — |
| Lens (Y2) | `godot --headless --path godot --script res://scripts/ui/test_comparison_lens.gd` | — |
| Real-world result window: border lines, disagreement outline | `godot --path godot --script res://scripts/ui/test_window_lines.gd` | Display |
| Session, backend check, help, card tabs, card layout | `godot --headless --path godot --script res://scripts/ui/test_<session\|backend_check\|help_panel\|card_tabs\|info_card>.gd` | — |
| Start menu | `godot --headless --path godot --script res://scripts/ui/test_launcher.gd` (without `--headless` and with `SEESAW_SHOTS=<dir>`: screenshots) | — |
| UI loop (Y1/Y2) | `python tools/test_ui_loop.py --godot <godot>` and `--test camera` (real world) | Display; starts the mock |

The G3 recovery workflow runs repository checks, sidecar tests, `test_g2.py`, Godot import/parsing and the rendered G3 acceptance runner with downloaded props under Xvfb/Mesa. The runner is required by `CI passed` and uploads its logs. Local recovery results are in [G3 verification](evidence/g3/TEST_RESULTS.md); a new remote CI pass is still pending.

## User guide (demo)

**Lab PC, before the session:** Windows, Meta Horizon Link app, Quest connected (USB-C Link or Air Link), Link set as the active OpenXR runtime (Link app → Settings → General).

1. Backend, from `sidecar/`: `python server.py` (real model with FeatUp; on a machine without FeatUp add `--upsampler nearest`, which does not satisfy A4). Wait for the warm-up and check `curl http://127.0.0.1:8765/health`.
2. Godot 4.7.2: open `godot/project.godot` and press **Play**: the start menu offers **Virtual room** and **Real world**. Over Link, add `--xr-mode on` in **Debug → Customize Run Instances…** ([ui.md](ui.md#in-a-quest-3-over-link-no-android-export)); the real-world camera needs the native SeeSaw Quest app ([camera-probe.md](camera-probe.md)).
3. Headset controls: **right trigger** captures the view you are looking at; the overlay paints the groups on the room, brighter where attention is higher, and the aimed group is highlighted. **Right thumbstick** walks forward, back, left and right in the direction you look and stops at walls and furniture (you can also walk for real inside the Quest boundary). **Left controller** holds the lens: trigger on/off, **X** pins it in the world, **Y** switches the optional disagreement mode (B only where it differs from A), thumbstick moves and resizes it; the lens starts off. **☰ on the left controller** opens the help panel with every control; **left stick click** opens the timings above the info card. Full table: [camera-probe.md](camera-probe.md#every-time).
4. Desktop (no headset): WASD, hold right mouse to look, click or Space to capture, L lens, F pin, B lens disagreement mode, wheel distance, [ ] size, H help, T timings, R reset.

**Troubleshooting**

| Symptom | Cause and fix |
| --- | --- |
| HUD: `Error: no sidecar at …` | Backend not running, or another port: start it, or set `SEESAW_ENDPOINT` |
| `server.py` exits about FeatUp | FeatUp not installed: install it (CUDA + `nvcc`, [sidecar/README.md](../sidecar/README.md)) or use `--upsampler nearest` |
| HUD: `MOCK BACKEND` | The sidecar runs with `--mock`: fixture maps, not a model. Never use for evidence of A3–A9 |
| Lens shows nothing inside | No model B on this backend yet, or no probe since the lens was switched on: capture again |
| Need the headset's own log (timings per probe) | `tools/quest.sh pull-logs`: copies the Godot logs to `reports/logs/`; each probe has a `seesaw probe=` line with upload format, bytes, encode, client and server time |
| First probe takes ~2 s | Cold start (K-means and CUDA warm-up). Report warm median separately |
| App starts on the desktop, not in the headset | `--xr-mode on` missing, Link not active, or Link not the active OpenXR runtime |

## Known limitations (so far)

- **Groups are unsupervised clusters**, renumbered per probe; they are not object classes. E3 matching keeps IDs across nearby probes, not across large view changes.
- **The capture camera follows the head**, not the controller; the controller ray only selects the aimed group.
- **Only one probe at a time.** A trigger while busy is ignored, and the HUD shows busy.
- **Client total excludes painting and display.** It runs from submit to the validated reply; capture-to-result adds the capture readback.
- **Nearest upsampling is not FeatUp.** Labels marked `(not FeatUp)` on the HUD never count for A4.
- **Models: A = DINO v1 ViT-S/16 (`dino_vits16`), B = DINOv2 ViT-S/14 (`dinov2_vits14`)**, chosen by the team on 2 Dec. In mock mode B's map is a mirrored stand-in, not DINOv2 output.
- **No MR over Link.** The camera feed runs only as the separate native Quest app ([camera-probe.md](camera-probe.md)), shown on 2D panels; painting the real room is future work ([mr-gate.md](mr-gate.md)).
- **Nothing has run in a headset yet** (2 Dec). Text size, lens comfort and frame rate are unmeasured.

## Video and defense checklist

The plan's defense sequence (p.13). For each shot, note the take, the commit and the machine.

- [ ] VR startup on the lab PC: headset view, both controllers tracked
- [ ] Aim and trigger: the capture, then the groups painted on the room
- [ ] Attention: brighter groups where attention is higher; the aimed group highlighted
- [ ] Movement and occlusion: step sideways; a surface the capture camera could not see stays unpainted
- [ ] A nearby probe keeps its colors (needs E3)
- [ ] The two-model lens: model B inside, A outside; toggle, move, pin, resize
- [ ] The latency HUD: real per-stage and total times, model names, a busy state during a probe
- [ ] Optional: backend disconnected and reconnected, the HUD shows the error and the retry works
- [ ] Technical choices and difficulties: model B choice, FeatUp path, Link deployment
- [ ] Camera feed on the Quest 3 (native app): live square, probe, the frame with its groups painted and the attention bars, HUD (only if verified)
- [ ] Limitations and future work, including painting the real room (MR)
- [ ] Attributions: CC-BY scenes, DINOv2, FeatUp, model B

## Test session record

Copy this block for every session that produces evidence and add it below.

```text
Date / tester:
Commit (git rev-parse --short HEAD):
Machine (lab PC / laptop), GPU, OS:
Godot version, renderer (gl_compatibility / forward_plus):
Headset, Link app and headset OS versions, connection (USB-C / Air Link):
Backend: mode (real / mock), device, upsampler, models:
Tests run and results:
Rows covered (A1–A12) and evidence files:
Problems found:
```

### Sessions

- **2 Dec 2026, Yernur.** Commit `2278e65`/`874bd05` (PR #18/#20 branches). Linux development machine, NVIDIA RTX 3060, Godot 4.7.2 Compatibility, no headset. Backend: real DINOv2 ViT-S/14 on CUDA, torch 2.14.0+cu130, nearest upsampling (no FeatUp here); and the mock. All suites in the table above pass. Sidecar on `main` `cccfc93`: 121 passed, 30 skipped (FeatUp, `timm` and model B candidate tests need packages not installed here). Evidence: [ui.md](ui.md#evidence). Covers the desktop part of A3, A8 (controls), A9.
