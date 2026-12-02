# G3 integration checkpoint - 2 December 2026

## Branch and ownership

Worktree: `SeeSaw-integration`, branch `gloria/G3-xr-integration`.
Base: `069f87a` (remote main snapshot, read only). Nothing was merged or pushed to main.
`develop` remains at `151299a`. Main already contains G1/G2 plus Biswarup B1/B2 through
PRs 15/16; G1 PR 11 and G2 PR 14 are still open against develop. The branch
`emre/remove-develop` proposes a different workflow. Resolve the team's intended
integration target before publishing a PR; do not silently retarget to main.

The v2 plan PDF hash was verified against `docs/project-context.md`:
`a3df17c2eda2417445a681cbaa35c50962bb753713a84f06f6b29f3de4bf15d3`.
Only Gloria's project settings and XR/network directory files are changed.
Biswarup's scenes, depth provider and shaders are consumed unchanged. The separate
native and G2 checkouts under `Documents/VR_XR` retain their uncommitted settings,
export presets and APKs. The older workspace G1/G2 checkouts are also untouched.

## Behavior

`--g2-real` or `--g2-mock` assembles DemoWorld in MainXR, attaches same-frame capture
depth and per-frame aim, and submits frozen captures to the asynchronous client.
The bridge applies the entire response through `overlay.apply_response` before
acknowledging it. Failed or refused responses keep the previous overlay/history.
R resets the session and overlay together on desktop.

A small diagnostic label 1.2 metres ahead of the headset, below the view centre, shows Ready, Processing,
Applied #N, or the failure reason. It is excluded from capture layer 1 and does
not replace Yernur's latency HUD. It was added after the headset tester reported
that the trigger's effect was unclear despite successful backend results. The
wearer confirmed Applied #N increases per capture; the label was moved away from
the controller after they reported it was too close to read comfortably.

Android defaults to native OpenXR and real inference. Desktop without a G2 flag
retains the calibration harness, preserving Biswarup's standalone viewer/tests.
Endpoint precedence: `--endpoint=URL`, `SEESAW_ENDPOINT`, project `seesaw/endpoint`.
Android settings are read with `get_setting_with_override`.

Head capture gating uses the `head` tracker's `default` pose with high confidence.
Godot 4.7.2 OpenXR updates that pose but does not update the generic tracking status;
the old generic-status check blocked valid native captures.
Source: https://github.com/godotengine/godot/blob/4.7.2-stable/modules/openxr/openxr_interface.cpp

## Run

From the repository root, using Godot 4.7.2 and a Python environment containing
the sidecar requirements (plus ML requirements for real inference):

```text
python sidecar/server.py --device cpu --port 8765
godot --path godot -- --desktop --g2-real
```

For mocks, start the server with `--mock` and Godot with `--g2-mock`.
For automated rendered checks (not headless):

```text
godot --path godot --script res://scripts/xr/test_integration.gd -- --desktop --g2-real
python tools/test_g2.py --godot GODOT_EXE
python tools/test_overlay_loop.py --godot GODOT_EXE
```

The MainXR integration test performs ten probes, a deliberately unreachable
endpoint, overlay/history retention, successful retry and session reset.

## Native build and USB connection

Configure the Android SDK and Java SDK in the selected Godot editor. Install the
matching 4.7.2 export templates. Build in a fresh staging directory:

```text
python godot/scripts/xr/build_native.py --godot GODOT_EXE --templates TEMPLATES_DIR --stage NEW_STAGE_DIR --output NEW_APK_PATH
adb install -r NEW_APK_PATH
adb reverse tcp:8765 tcp:8765
adb shell am start -n com.seesaw.integration/com.godot.game.GodotAppLauncher
```

The script uses Gradle, arm64, native XR and Internet permission, with a separate
`com.seesaw.integration` package. It does not overwrite local export presets.
The built-in OpenXR template initialized successfully on Quest 3S without an
additional vendor plugin for this mandatory VR path. This does not establish MR
or camera-feed support. No headset camera images are captured: these are virtual
scene RGB/depth captures, as required for the mandatory plan.

USB reverse allows the native app to use `http://127.0.0.1:8765/probe` on the PC.
For LAN, bind the backend to `0.0.0.0`, set `seesaw/endpoint` to the PC's reachable
LAN address before export, and allow that port on the private network. LAN has not
been tested in this checkpoint. USB authorization intermittently dropped; restarting
the local ADB service restored an authorized transport after the user accepted it.

## Evidence and remaining gates

- Desktop: Intel Arc, Godot 4.7.2 Compatibility, real DINOv2 CPU inference. Ten
  probes, failure retention, retry and reset PASS. Mock ten-probe/reset PASS.
- Existing G2 lifecycle suite PASS; existing B1/B2 rendered client-loop suite PASS.
- Fresh staged Android build using `build_native.py` PASS.
- Quest 3S: native OpenXR 1.1.54 / Oculus runtime 210.137.0 / Adreno 740.
  Head and both controllers tracked. At least 16 controller-triggered real probes
  completed over adb reverse, each with depth and successful spatial apply/history
  acknowledgment. The final-build capture log is in the workspace
  `tmp/g3-quest-feedback.log`; early successful probe events were also inspected
  directly through ADB. The wearer confirmed the furnished colored room and
  changing aim highlight. Formal visual capture/depth acceptance is still open.
- Desktop logs: `tmp/g3-desktop-feedback.log`, `tmp/g3-desktop-mock.log`,
  `tmp/g3-lifecycle.log`. These paths are relative to the parent workspace.
- The backend is E1: nearest upsampling; `matched_to` and match timings remain null.
  Client history is correct, but real temporal matching (E3), FeatUp (E2), and
  paired real model B are not implemented by this backend. Emre owns these changes.
- Yernur's ComparisonLens, LatencyHUD and MRMode scenes are absent from this base.
  B2's rendering interface exists; no replacement owner scenes were invented.
- All latency measurements are laptop debugging evidence, not lab-PC acceptance.
  Lab RTX 4000 Ada performance, measured native FPS, systematic stereo/depth/gamma
  acceptance, real model-B/lens, final headset HUD and optional MR remain open.
- Quest logs report subsampled foveation was disabled due to rendering features;
  it did not prevent successful probes, but performance needs target-machine review.
- Native visual disconnect/reconnect acceptance remains unconfirmed. The temporary
  USB forwarding removal was restored; desktop failure/retry assertions passed.
  The backend is left listening on PC loopback port 8765 for continued headset use.
