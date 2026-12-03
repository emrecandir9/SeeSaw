# G3 release assembly — 2 December 2026

Status: implementation prepared; acceptance is pending the rendered integration/regression run.
Physical Quest and real two-model lab validation are separate, unexecuted gates for this revision.
Do not treat earlier APK evidence or another owner's real-backend results as acceptance of this build.

## Integrated baseline and ownership

Baseline: main `6005ba20ea44f6d02f994deac7ea12ca599ae9da`, including the launcher/camera
(Y5), environment builder (B3), and final model decision (E4).
Git fetch is unavailable in this sandbox. The GitHub connector supplied the pinned upstream delta.
Every upstream text file applied locally was checked against its Git blob SHA; only Gloria's
project/network integration changes differ. Publishing uses main's tree as the base, preserving
all other files, including vendor binaries and evidence images. Publishing was attempted but
the connector rejected source writes with HTTP 403. No remote integration commit or PR has
been created for these changes. The prepared patch applies on the pinned main revision.

No colleague-owned scene or script is authored by G3. DemoWorld, HUD, ComparisonLens,
Launcher, CameraProbe, UIPreview, MRMode, the overlay shaders and the sidecar remain as merged.
The only new behavior outside Gloria's areas is the shared test runner and CI acceptance step.
Task branches PR into main; merge still requires green CI, a current teammate approval and
resolved review conversations. This work opens a PR and does not merge or tag a release.

## Assembly

The project still starts at Launcher.tscn. G3Assembly specializes the menu's script before
its ready callback using a subclass in scripts/xr/. All owner visuals, pointing and controls
remain inherited. Virtual room opens MainXR; Real world opens the existing CameraProbe.
Returning with M or the left menu button uses the same adapter again. --owner-preview disables
the release adapters for independent owner preview tests.

MainXR instances DemoWorld, LatencyHUD and ComparisonLens through their public interfaces.
It attaches the same-frame capture depth and aim source, follows the active desktop/XR camera,
binds the left controller, and wires capture -> ProbeClient -> overlay -> acknowledgement.
Owner scenes embedding MainXR do not start a second world or transport, even with G2 flags.
--g1-only keeps the independent calibration harness.

Final slots are fixed: **A = dino_vits16 (DINO v1 ViT-S/16)** and
**B = dinov2_vits14 (DINOv2 ViT-S/14)**. Health must advertise exactly these two models and the
selected real/mock mode. Unknown, incomplete, duplicate and wrong-mode configurations are errors.
Lens off requests A; lens on requests A and B on one frozen capture. Discarded results never
advance matching history. Changing lens state invalidates its outstanding reply.

Environment keys 1–4 select test_room, living_room, saloon, street; right B cycles them in XR.
Initial scene precedence is --scene=NAME, SEESAW_SCENE, seesaw/scenario (exportable project setting).
Each transition uses the owner's spawn/yaw, clears overlay, lens pin,
preview and matching history, and starts a fresh session. Results and GPU readbacks from
the previous environment cannot paint the new one. XR placement preserves physical head height.
Missing downloaded props are reported by the owner; empty shells are not full scene acceptance.

## Running and configuration

Use Godot 4.7.2-stable and a Python environment with sidecar/requirements.txt.
Start the backend from sidecar/: python server.py --mock for fixture testing, or
python server.py --device cuda --upsampler featup on the lab PC with both models/checkpoints.

From the repository root:

```text
godot --path godot -- --desktop --g2-mock
godot --path godot --xr-mode on -- --g2-real
python tools/fetch_props.py
python tools/test_g3.py --godot GODOT_EXECUTABLE --output build/g3-tests
```

Default backend mode is real. --g2-mock/--g2-real override SEESAW_BACKEND_MODE, then project
seesaw/backend_mode. Supplying both flags is invalid. The endpoint precedence in both release
modes is --endpoint=URL, SEESAW_ENDPOINT, then seesaw/endpoint.
Use a /probe URL; default http://127.0.0.1:8765/probe. Mock fixtures remain labeled MOCK.
The camera mode preserves its owner's test-image fallback and single-model panel.
It is not a spatial reconstruction of the physical room.

Controls: WASD, hold right mouse to look, click/Space/right trigger capture; L/left trigger lens;
F/X pin; wheel/[ ] or left stick distance/size; R reset; 1–4 environment; M/left menu start menu.

## Deployment

The reviewed SeeSaw Quest export preset is authoritative: custom feature seesaw_quest,
Meta XR plugin, Internet/camera permissions, package org.seesaw.quest.
build_native.py now stages this preset rather than generating an incompatible generic one:

```text
python godot/scripts/xr/build_native.py --godot GODOT_EXECUTABLE --templates GODOT_TEMPLATES_DIRECTORY --stage NEW_STAGE_DIRECTORY --output build/seesaw-quest.apk
adb install -r build/seesaw-quest.apk
adb reverse tcp:8765 tcp:8765
adb shell monkey -p org.seesaw.quest -c android.intent.category.LAUNCHER 1
```

Install the matching Android export templates, Android SDK/Java and Gradle dependencies first.
The stage must be new and outside godot/. USB reverse reaches the USB-connected PC; a remote
backend needs a reachable LAN endpoint or an explicit tunnel. Configure seesaw/endpoint before
export because desktop environment variables are not inherited by an installed APK.
Rebuild after model/config changes; no previous APK represents this revision.
See LAB_ACCEPTANCE.md for target-machine validation.

## Acceptance and evidence

tools/test_g3.py starts a delayed paired mock, imports/parses scripts, runs sidecar and G2
regressions, capture/depth/overlay/lens/HUD/viewer/launcher/UI/camera checks, and the actual
G3 launcher round trip. G3 assertions include ten consecutive probes, correct final slots,
paired shared capture, late-lens discard, failure retention/retry, all four environments,
scene-change cancellation during request/readback, and fresh re-entry into virtual mode.
Each run writes logs, source SHA256 values and results.json; timeouts and script errors fail.
The prop geometry suite reports SKIPPED if assets are missing; a skip fails the full acceptance gate.
The --offline option runs only independent checks and always records acceptance_passed=false.
GitHub CI downloads the props, runs the same command under Xvfb/Mesa and uploads
the g3-acceptance artifact; its outcome gates the existing required CI passed job.

Local sandbox limitations: localhost socket connections fail with WinError 10013, blocking
the backend acceptance loop here. Direct Git/DNS is blocked. The connector can publish source
and trigger CI. The Windows debug vendor library was retrieved and hash-checked for desktop
checks; unneeded platform binaries are preserved in GitHub rather than reconstructed locally.
Real CUDA/FeatUp execution, physical Quest stereo/tracking/FPS/camera, and a fresh APK export
have not been validated in this execution environment.

The dated result report and PR record the checks actually completed. G3 must not be marked
complete while an applicable integration acceptance test fails or lacks evidence. Hardware
gates remain explicitly separate even if automated desktop acceptance passes.
