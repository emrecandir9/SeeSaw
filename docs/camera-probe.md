# Y5: SeeSaw Quest app: virtual room or real world (camera feed, CAM stage 1)

Owner: Yernur. Binding plan: [v2, 25 November 2026](plan/SeeSaw_Implementation_Plan_v2.pdf), page 12 (Quest camera feed), page 11 (CAM row). Made a required feature on 2 Dec 2026 (it was optional in the plan).

The app starts on a **menu with two modes**: **Virtual room** (`UIPreview.tscn`: groups painted on the room's surfaces, comparison lens, HUD) and **Real world** (`CameraProbe.tscn`). **Virtual room** then opens a **room picker**: four cards with a preview picture and a name (Test room, Living room, Saloon, Street) and a **< Back** card. Point at a card with the right controller (the line stops at the card, with a dot where it meets it) and pull the trigger. Inside a room, point the right controller at the **Rooms** or **Menu** tab centred under the info card (a pointer line with a dot shows where the ray meets the card, and the card holds still while you point; a tab counts as hit up to 1.5 cm past its edge and stays selected through small slips of the hand, so pulling the trigger does not lose it; in a room the orange aiming beam hides meanwhile, so only that line shows; elsewhere it ends in a dot on the surface it hits) and pull the trigger to go back to the picker or the first page; the real world has **Menu**. While a tab is pointed at, the trigger presses it instead of probing. The left **☰** button opens the help panel in both modes. The menu is the project's main scene, so on the desktop just press **Play** (F5): click a card or press its number, Backspace goes back a page; in a room the **< Rooms** / **< Menu** buttons at the top right, Backspace and **M** do the same. The CC0 props of the Living room, Saloon and Street are committed in `godot/assets/props` (`tools/fetch_props.py` downloads them again or at another resolution). The previews are `godot/assets/previews/*.png`; rerender them after changing a scene with `godot --path godot --script res://scripts/ui/render_room_previews.gd` (needs a window). Gloria's G1 capture harness is still there: open `scenes/MainXR.tscn` and press F6.

In **Real world**, one panel in front of you (in passthrough, so the room stays visible) has three states:

- **LIVE**: the camera's centre square, exactly what will be sent.
- **PROBING 0.4 s**: that frame, frozen, while the model runs.
- **RESULT**: the same frame with its 8 groups painted on it, brighter where the model's attention is higher, and one bar per group on the info card showing how attention is shared. The latency HUD hangs to the right of the card while help is on.

Groups are unsupervised clusters of the model's features (not object labels); the colors are the same as in the virtual room. Painting the groups on the real room itself (stage 2) is future work: it needs camera calibration, timestamp-matched poses and the room mesh.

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
2. Let the Quest reach it over the USB cable: `tools/quest.sh connect` (it runs `adb reverse tcp:8765 tcp:8765`; once per connection).
3. In Godot, click the **Remote Deploy** button (Android icon, top right) and choose *SeeSaw Quest*. It builds, installs and starts the app (named *SeeSaw*) on the headset, on the menu.
4. In the headset, allow the camera permission the first time (there may also be an eye-tracking prompt; it can be refused).

Menu: point with the right controller, **trigger** chooses, **B** recenters. The backend's state is a pill under the subtitle: a green dot when ready (orange for the mock), red with the addresses tried when not reachable.

Both modes use the same controls and the same **info card** (`SeeSawInfoCard`, below the line of sight: state, settings, one hint, the lens models, the attention per group, and the backend; the timings panel opens above it). Centred under the card are the navigation tabs: **Rooms** and **Menu** in the virtual room, **Menu** in the real world; point at one with the right controller and pull the trigger. The **left hand holds the lens**, the **right hand probes**. The comparison lens (model B, DINOv2) starts **off** in both modes, so a probe asks model A alone; turning it on fills it for the picture on screen. Settings (groups, lens size and distance, disagreement mode, paint strength) carry over between rooms and modes.

| | Virtual room | Real world |
| --- | --- | --- |
| Left trigger | lens on/off | lens on/off |
| Left X | pin / pick up lens | pin / pick up lens |
| Left Y | only where models differ | only where models differ |
| Left stick ←→ | lens size | lens size |
| Left stick ↑↓ | lens distance | (none) |
| Left stick click | timings on/off | timings on/off |
| Left ☰ | help | help |
| Right trigger | probe; presses a card tab when pointed at it | same |
| Right grip | number of groups | number of groups |
| Right stick | walk | ↑↓ paint strength (10–100 %) |
| Right stick click | (none) | camera image |
| Right A | (none) | show / hide result |
| Right B | (none) | pinned / follows you |

**Help:** ☰ on the left controller opens a panel 1 m ahead with every control, left hand and right hand side by side and grouped (lens, panels, probe, moving or the result window, card buttons); ☰ again closes it. Probing waits while it is open. The first time each mode opens in an app session, a hint at eye level points to ☰ and fades after 5 s.

Desktop, both modes: Space or click probes, L lens, F pin lens, B disagreement, [ ] lens size, G groups, H help, T timings, M menu. Real world also: the mouse aims the lens, Tab live / result, P result pinned / follows, Up/Down paint strength, K camera image, N camera, V flip. Virtual room also: WASD, right mouse look, wheel lens distance, R reset, Backspace room picker.

### Quest on another computer (for example a MacBook), Godot and the sidecar on a remote GPU machine

The camera works only in the app installed on the headset, so the headset must get the app from Godot and reach the sidecar. One ssh command on the computer the Quest is plugged into does both: it lends that computer's adb to the remote machine and brings the sidecar and Godot's debugger ports back.

On the computer with the Quest (macOS: `brew install --cask android-platform-tools` for adb):

```bash
adb devices            # starts adb; the headset must be listed as "device" (accept USB debugging in the headset)
ssh -N -R 15037:127.0.0.1:5037 -L 8765:127.0.0.1:8765 -L 6007:127.0.0.1:6007 <you>@<GPU machine>
```

Leave it running. Then on the GPU machine, with `SEESAW_ADB_PORT=15037`:

```bash
tools/quest.sh check                    # lists the headset
tools/quest.sh install                  # installs build/seesaw-quest.apk, connects port 8765, starts the app
```

or start the Godot editor with `ANDROID_ADB_SERVER_PORT=15037` and use **Remote Deploy** as above, then `tools/quest.sh connect`. Open the tunnel **before** starting the editor or the script: an adb that finds no server starts its own on that port and blocks the tunnel (the script checks for this). `tools/quest.sh logs` follows the app's log.

Over Wi-Fi instead of USB: run the backend with `--host 0.0.0.0` (or, with the sidecar on a remote GPU machine, bind the ssh tunnel to the PC's Wi-Fi address: `-L <PC address>:8765:127.0.0.1:8765`), then `tools/quest.sh backend http://<PC address>:8765/probe`. The PC firewall must allow port 8765, and the Wi-Fi network must let devices reach each other.

Cable first, Wi-Fi when it is unplugged: `tools/quest.sh backend usb http://<PC address>:8765/probe`. Every probe (and the menu's and virtual room's backend check) tries the cable address first and, when nothing answers there, sends the same request to the Wi-Fi address. After plugging the cable back in, run `tools/quest.sh connect` again: the headset drops `adb reverse` when it is unplugged.

## How it works

| Step | What happens |
| --- | --- |
| Permission | `OS.request_permissions()` asks for `android.permission.CAMERA` and `horizonos.permission.HEADSET_CAMERA` (the plugin adds the second when the preset's camera permission is on). |
| Camera | `CameraServer.monitoring_feeds`; the largest format up to 1280 wide; `CameraTexture` for RGB or separate Y/CbCr planes. |
| Crop | A 224 × 224 `SubViewport` draws the centre square of the frame through a shader (YCbCr → RGB when needed, the feed's own transform, optional flip). Those exact pixels are shown live and sent. |
| Probe | The G2 `ProbeClient`, model A, unchanged `/probe` API. |
| Display | One panel: a shader shows the live square, or the probed frame mixed with the groups (paint strength adjustable). Groups use the overlay's palette, darker where attention is lower (the overlay's 0.3 floor); bars show attention per group. A shown result is acknowledged as applied, so matching follows what is on screen. |
| Menu | `Launcher.tscn` hit-tests the controller ray against the cards of the current page (no physics), shows the backend's `/health`, and switches scene; the chosen room is kept in `SeeSawLauncher.room` for `UIPreview`, which starts at the room's start position. Leaving the real world turns passthrough off again. |
| Desktop | Without a camera (desktop, Link, CI), a fixture photo is used instead, labeled **TEST IMAGE, not a camera**, so the loop can still be tested. |

Project and export changes (reviewed with Gloria, who owns `project.godot` and the Android export):

- `godot/export_presets.cfg`: Android, Gradle build, arm64, OpenXR, Meta plugin, passthrough optional, camera and internet permissions, custom feature `seesaw_quest`, package `org.seesaw.quest`, app name *SeeSaw*.
- `godot/project.godot`: `run/main_scene` is the menu (`Launcher.tscn`) everywhere; `xr/openxr/enabled.seesaw_quest` and `xr/openxr/extensions/meta/passthrough.seesaw_quest` apply **only** to that export, so the desktop and Link still start without OpenXR. `rendering/textures/vram_compression/import_etc2_astc=true` is required for any Android export.

## Tests

```text
python tools/test_ui_loop.py --godot <godot> --test camera [--shots DIR]
godot --path godot --script res://scripts/ui/test_launcher.gd
```

It starts the mock sidecar and runs `test_camera_probe.gd`: centre-crop and format choice, group colors and attention dimming, the panel facing the user, live → probing → result, the tallest bar on the group with the most attention, live/result toggle, paint strength clamped, the sent pixels equal to the image (not flipped), the HUD applied, matching history advanced. Point `SEESAW_ENDPOINT` at a real sidecar and run the script directly to check the real model. `test_launcher.gd`: the ray hits each card and nothing else, the cards face the user, keys choose, the copy (subtitle, the real world's window, US spelling), hover as an outline plus a 1 cm lift with the fill unchanged, the backend pill, the upload format read from the backend file, the room picker shows four previews and a working Back card, and a real round trip menu → Real world → M → menu → Virtual room → Living room → Backspace → picker → M → menu.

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
| HUD: *Error … transport* | Backend not reachable: start it and run `tools/quest.sh connect` again after reconnecting the cable (with a remote GPU machine: is the ssh tunnel still open?) |
| The panel shows the same photo every time, labeled TEST IMAGE | The scene runs on a computer without a camera (for example the editor's Play on the GPU machine): install the app on the headset instead |
| Image upside down or mirrored | Left trigger flips it; note it in the test record so the default can be fixed |
