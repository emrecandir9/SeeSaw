# Y4: test record, user guide and demo checklist

Owner: Yernur (maintains it); every owner verifies their own rows. Binding plan: [v2, 25 November 2026](plan/SeeSaw_Implementation_Plan_v2.pdf), pages 9–13. A row passes only with **commit, tester, machine and evidence** recorded (plan p.11). Desktop evidence never replaces the lab-PC + headset run.

Last updated: 2 Dec 2026, from `main` at `cccfc93` plus open PRs #18 (Y1) and #20 (Y2). Rows A3, A4, A7 and A8 updated 11 Dec 2026 by Emre, from the headset session on `227dc66` (same code as `main` at `eabe450`).

A12 updated 15 Dec 2026 by Gloria: successful assisted fresh-checkout reproduction; [session evidence](evidence/headset-2026-12-15-gloria/README.md).

## Acceptance record

Status: **Pass** (lab PC + headset evidence recorded), **Desktop** (works on a development machine, headset/lab run pending), **Open** (not implemented yet), **Fail** (gate failed, out of the release).

| ID | Test | Owner | Status | Evidence so far | Missing |
| --- | --- | --- | --- | --- | --- |
| A1 | VR startup | Gloria | Pass | **Headset, 11 Dec:** `G1 tracking: head=true left=true right=true` in the app log; Meta OpenXR runtime 210.184.0, Compatibility renderer, native app over USB-C ([session review](evidence/headset-2026-12-11/quest-session-review.md)). **15 Dec:** the app starts on the headset and runs through the start menu, two rooms and Real world with the controller pointer ([15 Dec presentation run](evidence/headset-2026-12-15/README.md)). Desktop fallback: [g1-capture.md](g1-capture.md) | — |
| A2 | Probe and pose | Gloria | Pass | **Headset, 15 Dec (checked by hand, reported by Emre; no recording or log):** the head turned while a probe was running and the result landed on the captured view. `test_capture.gd` (frozen pose after moving); `test_client_loop.gd` (result lands on the saved capture after the head moved) | — |
| A3 | Real model and grouping | Emre | Pass | **11 Dec, Emre, Quest 3S + jessica (RTX 4000 Ada), build `227dc66`:** 87 of 87 probes answered by the real models in all four modes (living room, street, saloon, real world); card and HUD show `REAL · cuda · both models`, no mock output ([session review](evidence/headset-2026-12-11/quest-session-review.md)). **15 Dec:** every probe of the presentation run (street, living room, real world) answered by the real models with FeatUp ([15 Dec presentation run](evidence/headset-2026-12-15/README.md)). The server only answers from fixtures when started with `--mock`, and then every response says `mode: mock` and the HUD shows `MOCK BACKEND`. Earlier: real DINOv2 on CUDA, RTX 3060, 2 Dec ([preview_real_a.png](evidence/y2/preview_real_a.png)) | Repeat once on the tagged release commit |
| A4 | FeatUp | Emre | Pass | FeatUp JBU on CUDA with `nvcc`, checkpoint SHA-256 pinned, A4 record printed at startup ([sidecar/README.md](../sidecar/README.md)). Startup record on jessica (RTX 4000 Ada), 3 Dec: both models `upsampler=featup_jbu execution=cuda kernel` with checkpoint hashes ([jessica run](evidence/e3/jessica-bench-2026-12-03.md)). Same backend for the 11 Dec headset session: the HUD shows a FeatUp stage of 25–30 ms per model and no `(not FeatUp)` label ([session review](evidence/headset-2026-12-11/quest-session-review.md)) | Copy the two startup lines into the release notes at the tagged commit |
| A5 | Overlay channels | Biswarup | Pass | **Headset, 15 Dec:** real groups and attention painted on the street and living room surfaces ([15 Dec presentation run](evidence/headset-2026-12-15/README.md)). Desktop: `test_overlay.gd`, `test_demo_world.gd` ([overlay.md](overlay.md#evidence)) | — |
| A6 | Frustum and occlusion | Biswarup | Pass | **Headset, 15 Dec (checked by hand, reported by Emre; no recording or log):** after a sideways step, surfaces that were hidden at capture stay unpainted. Ray-cast oracle tests, sideways-step images ([overlay.md](overlay.md#evidence)). **Headset, 15 Dec:** groups end at the captured frame's edge; the street barriers in front of the wall take their own groups ([15 Dec presentation run](evidence/headset-2026-12-15/README.md)) | — |
| A7 | Stable colors | Emre | Pass | **Headset, 11 Dec, build `227dc66`:** in the saloon, 28 of 35 probes at about 2 per second on a still view kept the same color order; colors change when the view or the group count changes a lot (street: 11 orders in 34 probes while moving and changing groups), as expected for unsupervised groups ([session review](evidence/headset-2026-12-11/quest-session-review.md)). Each scene starts a new matching session (`reset_session` in `probe_client.gd`). Server: `tests/test_matching.py`, `tests/test_backend_matching.py` (nearby probes keep IDs, discarded late result, chained matches, unknown ID and reset, per-model history); real models + FeatUp 18/18 warm maps stable per model, match 1.5 ms ([jessica run, 3 Dec](evidence/e3/jessica-bench-2026-12-03.md)). The card says groups, not object classes | — |
| A8 | Comparison | Emre, Biswarup, Yernur | Pass | **Headset, 15 Dec (checked by hand, reported by Emre; no recording or log):** the lens lines up in both eyes (each eye checked alone). **Models (Emre):** A = DINO v1, B = DINOv2, chosen 2 Dec; both models get the same uploaded image bytes in one request; paired real inference with FeatUp on jessica, about 82 ms server time for both. **Headset, 11 Dec:** B inside the lens and A outside, labels, toggle, pin, resize and disagreement mode all used in the rooms ([session review](evidence/headset-2026-12-11/quest-session-review.md), 0:52, 1:52–2:22, 3:36–3:52). **15 Dec:** lens, labels and disagreement mode in the street (60 % agree), living room (84 %) and real world (86 %) ([15 Dec presentation run](evidence/headset-2026-12-15/README.md)). Desktop: B2 lens per eye (`test_lens.gd`), Y2 controls (`test_comparison_lens.gd`, `test_ui_loop.py`) | — |
| A9 | HUD and measurement | Yernur | Pass | **Readability, headset 15 Dec:** the card shows groups, attention per group, backend, models and per-probe times ([15 Dec presentation run](evidence/headset-2026-12-15/README.md)). **Timings, Biswarup, CREMI `moneo`:** warm medians 98.5 ms press to result with the lens off, 100.4 ms with it on; server 12.6 and 16.6 ms; no FeatUp in that run ([moneo run](evidence/headset-2026-12-11-moneo/README.md)). Desktop: Y1 HUD ([hud_real_applied.png](evidence/y1/hud_real_applied.png)) | — |
| A10 | Responsiveness | Gloria | Pass | **Headset, 15 Dec (checked by hand, reported by Emre; no recording or log):** the app stays smooth while the backend is slow; the frame rate number was not logged. Desktop responsiveness during slow requests ([g2-client.md](g2-client.md)) | — |
| A11 | Reliability | Gloria | Pass | **Headset, 15 Dec (checked by hand, reported by Emre; no recording or log):** unplugging the cable or stopping the backend, then reconnecting, works in the headset app. `tools/test_g2.py`: repeated triggers, invalid/late results, disconnect and retry | — |
| A12 | Reproduction | Gloria (Yernur backup) | Pass (assisted) | **15 Dec, Gloria:** fresh clone of `main` at `3e8f3e4`, built on Jessica (RTX 4000 Ada), installed and used natively on Quest 3S through Windows USB + SSH. Virtual rooms, real-world environment and capture inside rooms confirmed working; real/CUDA/both-model health verified. Existing backend environment reused; local package/name overrides preserved the original app. [Session, terminal evidence and setup fixes](evidence/headset-2026-12-15-gloria/README.md) | — (assistance and deployment adjustments documented; no unassisted README-only claim) |
| CAM | Camera feed (required since 2 Dec) | Yernur | Pass | **Quest 3S, 11 and 15 Dec:** Real world mode shows the camera feed upright with the permission granted, and the real models' groups and lens on the camera window ([15 Dec presentation run](evidence/headset-2026-12-15/README.md); [session review](evidence/headset-2026-12-11/quest-session-review.md)). Latency over USB: [moneo run](evidence/headset-2026-12-11-moneo/README.md) (virtual room). Y5 pipeline: [camera-probe.md](camera-probe.md) | — |
| MR | Optional extension | Yernur | Fail | Gate failed under Link, 2 Dec ([mr-gate.md](mr-gate.md)) | Out of the release |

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
| Lab session log (frame statistics) | `godot --headless --path godot --script res://scripts/lab/test_lab_log.gd` | — |
| Lab session summary | `cd sidecar && pytest tests/test_summarize_session.py`; a real session: [lab-session.md](lab-session.md) | — |

CI runs the repository checks, the sidecar tests, `test_g2.py`, the Godot import and a parse of every script. The rendered tests above run only locally.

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
- **The app runs on the Quest 3S** (native app over the USB cable, sidecar on jessica). Measured on 11 Dec: about 41 ms server time for one model and 82 ms for both, 0.25–0.6 s from capture to result; most of the difference is upload and network, not the GPU ([session review](evidence/headset-2026-12-11/quest-session-review.md), [upload format](evidence/y5/2026-12-11-upload-format.md)). Frame rate during slow inference is not measured yet (A10).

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

- **11 Dec 2026, Emre.** Commit `227dc66` (same code as `main` at `eabe450`, after PR #37) for the recorded session; the fixes from that review are PR #38, and its final build (`eff953a`, same code as `main` at `e555b5b`) was installed and used on the headset the same day. Quest 3S, Meta OpenXR runtime 210.184.0, Godot 4.7.2 Compatibility renderer (Adreno 740), native Quest app over the USB-C cable (`adb reverse`), then an ssh tunnel to the sidecar on jessica (CREMI, NVIDIA RTX 4000 Ada). Backend: real, CUDA, both models (DINO v1 ViT-S/16, DINOv2 ViT-S/14) with FeatUp JBU. A 6:24 headset recording through the start menu, living room, street, real world and saloon: 87 `POST /probe`, all 200, no reconnects. A second run the same day compared PNG and JPEG uploads (headset log: [godot-upload-format-run.log](evidence/headset-2026-12-11/godot-upload-format-run.log), results: [upload format](evidence/y5/2026-12-11-upload-format.md)). Rows covered: A3, A4, A7, model part of A8; the headset log shows head and both controllers tracked (`G1 tracking: head=true left=true right=true`, A1) and the recording shows the HUD timings (A9), for their owners to record. Problems found and their fixes: [session review](evidence/headset-2026-12-11/quest-session-review.md) and PR #38.

- **11 Dec 2026, Biswarup.** Repository `main` at `e555b5b`; the app is the build already on the headset (commit not logged). CREMI `moneo` (RTX 4000 Ada), headset on USB (reports Quest 3S), sidecar on the same machine, real models on CUDA, `--upsampler nearest` (no FeatUp), JPEG upload, Saloon. Warm medians over 65 probes: press to result 98.5 ms with the lens off and 100.4 ms with it on (difference 1.9 ms, 95 % bootstrap interval 1.6 to 2.2); server 12.6 and 16.6 ms (model B adds 4.0 ms, interval 3.3 to 4.8); capture to submit 71 ms, the largest part. Results arrive in steps of about 14 ms (one frame at 72 Hz, inferred: the refresh rate was not logged). A second session agrees (median 98.8 ms, 14 probes). Evidence and caveats: [headset-2026-12-11-moneo](evidence/headset-2026-12-11-moneo/README.md). It measures software latency only (A9 timings); no frame rate was recorded, so A10 is not covered.

- **15 Dec 2026, Emre.** App `build/seesaw-quest.apk` built 15 Dec from `07671a2` (PR #40; without PR #41). Quest 3S, native app, sidecar reached at `127.0.0.1:8765`. Backend: real, CUDA, both models with FeatUp (GPU machine not logged). A 4:31 headset recording, the presentation video: start menu, street, living room, real world; every probe real. Rows covered: A1, A3, A5, A8 and A9 (readability), CAM; part of A6. Latency is quoted from Biswarup's `moneo` run, not this recording. Evidence and limits: [headset-2026-12-15](evidence/headset-2026-12-15/README.md). Problem seen: the living room's TV screen sometimes stays black. After the recording, A2, A6, A8 (both eyes), A10 and A11 were checked by hand on the headset and all worked; these checks have no recording or log, and A10 has no frame rate number.

- **15 Dec 2026, Gloria — A12.** Fresh checkout at `3e8f3e4e83aa39b4ce9231d423602fcccf43100e`, Godot 4.7.2, Java 21; native Quest 3S app over USB to Windows, with the fresh real-model CUDA backend on Jessica (RTX 4000 Ada) port 8766 through an SSH forward on PC port 8765. Build, installation and functional headset run passed. Gloria confirmed virtual rooms, the real-world environment, capture inside rooms and all features visible. The existing documented Python environment was reused. Local package/name overrides (`org.seesaw.quest.gloria` / **SeeSaw Gloria**) avoided a signing conflict without uninstalling the old app; SCP and Windows-local ADB worked around remote ADB protocol faults. Evidence: [A12 session report](evidence/headset-2026-12-15-gloria/README.md). This is assisted reproduction, not an unassisted README-only installation. No new latency/FPS measurements or targeted failure-injection tests are claimed.
