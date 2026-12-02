# Y5: SeeSaw Quest app: virtual room or real world (camera feed, CAM stage 1)

Owner: Yernur. Binding plan: [v2, 25 November 2026](plan/SeeSaw_Implementation_Plan_v2.pdf), page 12 (Quest camera feed), page 11 (CAM row). Made a required feature on 2 Dec 2026 (it was optional in the plan).

The app starts on a **menu with two modes**: **Virtual room** (the demo room: groups painted on its surfaces, comparison lens, HUD; `UIPreview.tscn`) and **Real world** (`CameraProbe.tscn`). Point at a card with the right controller and pull the trigger; the **left menu button** returns to the menu from either mode. The menu is the project's main scene, so on the desktop just press **Play** (F5): click a card or press 1 / 2, and **M** returns to the menu. Gloria's G1 capture harness is still there: open `scenes/MainXR.tscn` and press F6.

In **Real world**, a live frame from the Quest 3 passthrough camera goes through the unchanged `/probe` API and the real model. The headset shows three panels in front of you: the live camera (its centre square is what gets sent), the last probe input, and the 8 groups colored by attention. The latency HUD sits at the lower left. The room stays visible through passthrough. Stage 2 (painting the groups on the real room) remains future work: it needs camera calibration, timestamp-matched poses and the room mesh.

The camera image exists only for an app **running on the headset**, not over Link ([mr-gate.md](mr-gate.md)), so this is a native Quest app. The editor's one-click deploy builds it, installs it and starts it on the Quest: after a one-time setup, it is one button.

## One-time setup

On the PC that runs Godot (Windows, Linux or macOS):

1. **Android SDK and JDK.** Install Android Studio. In its SDK Manager, install *Android SDK Platform 36*, *Android SDK Build-Tools 36.1.0*, *Platform-Tools* and *Command-line Tools*. Android Studio's bundled JDK (version 21) works.
2. **Godot editor settings.** Editor → Editor Settings → Export → Android: set *Java SDK Path* (Android Studio's `jbr` folder) and *Android SDK Path*.
3. **Export templates.** Editor → Manage Export Templates → *Download and Install* (4.7.2).
4. **Build template.** Project → *Install Android Build Template…*. It creates `godot/android/`, which git ignores.
5. **Quest 3 in developer mode.** In the Meta Horizon phone app: your headset → Headset settings → Developer mode → on (it needs a Meta developer account). The headset needs Horizon OS v74 or later. Connect it to the PC by USB-C and accept *Allow USB debugging* in the headset.

Everything else is in the repository: the Meta OpenXR plugin (`godot/addons/godotopenxrvendors`, v5.2.0), the export preset *SeeSaw Quest* (`godot/export_presets.cfg`), and project settings scoped to that preset.

## Every time

1. Start the backend on the PC, from `sidecar/`: `python server.py` (real model with FeatUp), or `python server.py --upsampler nearest` without FeatUp.
2. Let the Quest reach it over the USB cable: `adb reverse tcp:8765 tcp:8765` (once per connection; `adb` is in the SDK's `platform-tools`).
3. In Godot, click the **Remote Deploy** button (Android icon, top right) and choose *SeeSaw Quest*. It builds, installs and starts the app (named *SeeSaw*) on the headset, on the menu.
4. In the headset, allow the camera permission the first time (there may also be an eye-tracking prompt; it can be refused).

Menu: point with the right controller, **trigger** chooses, **B** recentres. Real world: **right trigger** probes, **A** switches camera (left / right passthrough camera), **B** recentres the panels in front of you, **left trigger** flips the image vertically if it shows upside down, **left menu button** back to the menu. Virtual room: as in [ui.md](ui.md#in-a-quest-3-over-link-no-android-export), plus the **left menu button** back to the menu.

Over Wi-Fi instead of USB: run the backend with `--host 0.0.0.0`, open `scenes/CameraProbe.tscn`, and set the root node's *Endpoint* to `http://<PC address>:8765/probe`. The PC firewall must allow port 8765. (The virtual room and the menu's backend check use 127.0.0.1:8765, so USB with `adb reverse` is the simple path.)

## How it works

| Step | What happens |
| --- | --- |
| Permission | `OS.request_permissions()` asks for `android.permission.CAMERA` and `horizonos.permission.HEADSET_CAMERA` (the plugin adds the second when the preset's camera permission is on). |
| Camera | `CameraServer.monitoring_feeds`; the largest format up to 1280 wide; `CameraTexture` for RGB or separate Y/CbCr planes. |
| Crop | A 224 × 224 `SubViewport` draws the centre square of the frame through a shader (YCbCr → RGB when needed, the feed's own transform, optional flip). Those exact pixels are shown live and sent. |
| Probe | The G2 `ProbeClient`, model A, unchanged `/probe` API. |
| Display | Labels colored with the overlay's palette, darker where the group's attention is lower (the overlay's 0.3 floor). A shown result is acknowledged as applied, so matching follows what is on screen. |
| Menu | `Launcher.tscn` hit-tests the controller ray against the two cards (no physics), shows the backend's `/health`, and switches scene. Leaving the real world turns passthrough off again. |
| Desktop | Without a camera (desktop, Link, CI), a fixture photo is used instead, labeled **TEST IMAGE, not a camera**, so the loop can still be tested. |

Project and export changes (reviewed with Gloria, who owns `project.godot` and the Android export):

- `godot/export_presets.cfg`: Android, Gradle build, arm64, OpenXR, Meta plugin, passthrough optional, camera and internet permissions, custom feature `seesaw_quest`, package `org.seesaw.quest`, app name *SeeSaw*.
- `godot/project.godot`: `run/main_scene` is the menu (`Launcher.tscn`) everywhere; `xr/openxr/enabled.seesaw_quest` and `xr/openxr/extensions/meta/passthrough.seesaw_quest` apply **only** to that export, so the desktop and Link still start without OpenXR. `rendering/textures/vram_compression/import_etc2_astc=true` is required for any Android export.

## Tests

```text
python tools/test_ui_loop.py --godot <godot> --test camera [--shots DIR]
godot --path godot --script res://scripts/ui/test_launcher.gd
```

It starts the mock sidecar and runs `test_camera_probe.gd`: centre-crop and format choice, group colors and attention dimming, the panels facing the user, a probe from the test image (the sent pixels equal the image, not flipped), the result shown, the HUD applied, matching history advanced. Point `SEESAW_ENDPOINT` at a real sidecar and run the script directly to check the real model. `test_launcher.gd`: the ray hits each card and nothing else, the cards face the user, keys choose, and a real round trip menu → Real world → M → menu → Virtual room → M → menu.

## Evidence

2 Dec 2026, Yernur: Linux, RTX 3060, Godot 4.7.2.

- `test_camera_probe.gd`: PASS against the mock and the real backend (DINOv2 ViT-S/14 on CUDA, nearest upsampling, test image): [camera_probe_real_test_image.png](evidence/y5/camera_probe_real_test_image.png).
- The *SeeSaw Quest* APK builds headless (`--export-debug`), 84 MB. Its manifest has `CAMERA`, `horizonos.permission.HEADSET_CAMERA`, `INTERNET`, `com.oculus.feature.PASSTHROUGH`, `android.hardware.camera2.any`, the OpenXR loader and the VR intent; the packed settings start `Launcher.tscn`. `test_launcher.gd`: PASS.

**Not yet verified on the headset** (CAM is not passed): the virtual room running natively on the Quest (so far it ran only on the desktop and was meant for Link), which camera feeds the Quest exposes to Godot and in which image format, the image orientation, the permission flow, and the measured latency over USB. Record these in [testing.md](testing.md#test-session-record) at the first session.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| No Remote Deploy button | The headset is not seen by `adb`: check the cable, developer mode and *Allow USB debugging*; `adb devices` must list it |
| Export fails: SDK path conflict | `ANDROID_SDK_ROOT` and `ANDROID_HOME` point at different SDKs (seen on CREMI machines): unset one before starting Godot |
| Panels say *Waiting for camera permission* | Answer the prompt in the headset; if denied: Settings → Apps → SeeSaw camera probe → Permissions |
| *No camera feed found* | Needs a Quest 3/3S on Horizon OS v74+ |
| HUD: *Error … transport* | Backend not reachable: start it and run `adb reverse tcp:8765 tcp:8765` again after reconnecting the cable |
| Image upside down or mirrored | Left trigger flips it; note it in the test record so the default can be fixed |
