# A12: fresh-checkout Quest 3S reproduction — Gloria, 15 December 2026

## Result

**PASS — assisted reproduction from a fresh checkout.** Gloria García Cuenco built the project on Jessica, installed the resulting native app on her Quest 3S through her Windows PC, and confirmed that the virtual rooms, real-world environment and capture inside the rooms worked. She reported that everything displayed correctly and all features were visible.

The acceptance matrix in [docs/testing.md](../../testing.md#acceptance-record) defines **A12 — Reproduction**, owned by **Gloria (Yernur backup)**: “A teammate follows the README from a clean checkout on the lab PC (9 Dec)”. This session supplies the missing fresh-checkout reproduction evidence, with the assistance and deployment adjustments documented below. It does not claim an unassisted README-only installation or a clean installation of every backend dependency.

This record uses terminal output supplied by Gloria and her direct observations while wearing the headset. The assistant reviewed the output and guided setup; Gloria executed the commands and performed the physical test. This is separate from Emre's presentation session in PR #43.

## Tested configuration

| Item | Recorded value |
| --- | --- |
| Date / tester | 15 December 2026 / Gloria García Cuenco |
| Source commit | 3e8f3e4e83aa39b4ce9231d423602fcccf43100e (main, merge of PR #42) |
| Checkout | Fresh shallow clone on Jessica, SeeSaw-fresh-evEy0iEX |
| Engine | Godot 4.7.2.stable.official.ed1daf0bf, Linux standard editor |
| Java / Android SDK | OpenJDK 21.0.13.1; /opt/users/android/Sdk |
| Backend machine | CREMI Jessica, NVIDIA RTX 4000 Ada Generation, approximately 20 GB VRAM |
| Driver | NVIDIA 615.71.10 |
| Backend | Fresh checkout's sidecar/server.py, --host 127.0.0.1 --port 8766 --device cuda; existing documented Python environment reused |
| Health | status: ok; mode: real; device: cuda; dino_vits16 and dinov2_vits14 |
| Client / USB host | Native Quest 3S app; USB cable connected to Gloria's Windows PC |
| APK | build/seesaw-gloria.apk, reported size 275 MB |
| Package / display name | org.seesaw.quest.gloria / SeeSaw Gloria |
| Headset OS, runtime version, renderer | Not captured in this session |
| Upsampler | Default FeatUp requested; startup kernel/checkpoint lines were not retained, so this run does not independently certify A4 |

The checkout started clean. Two local export-preset values were changed for deployment: package/unique_name from org.seesaw.quest to org.seesaw.quest.gloria, and package/name from SeeSaw to SeeSaw Gloria. A new debug signing key was used. These deployment-specific changes allowed the original app to remain installed; no application logic or scenes were changed. Generated imports, Android build files, signing keys and APKs are not included in this documentation PR.

## Working connection

The app ran natively on the headset, not through Meta Link. Inference ran on Jessica.

| Hop | Forwarding |
| --- | --- |
| Quest → Windows PC (USB) | adb reverse tcp:8765 tcp:8765 |
| Windows PC → Jessica (SSH) | PC loopback port 8765 → Jessica loopback port 8766 |
| Initial remote ADB access | Jessica port 15037 → PC ADB server port 5037; detection worked, but installation repeatedly failed |
| Successful installation | SCP copied the APK from Jessica to Windows; Windows-local ADB installed and launched it |

An existing backend on Jessica port 8765 was left running. The fresh checkout's backend used port 8766 to avoid a conflict. The PC's forwarded health endpoint therefore targeted the fresh session.

The headset displayed a Wi-Fi warning during setup. Headset Wi-Fi was not required for this USB route, and the subsequent run succeeded. The launcher command's “0ms wifi ... not connected” statistics did not indicate failure of the ADB reverse/SSH backend path.

## Results and evidence

| Check | Result | Evidence |
| --- | --- | --- |
| Fresh checkout → Android build | PASS | Godot imported the assets and exported an APK from the fresh checkout with the documented package/name overrides |
| USB detection and forwarding | PASS | Quest 3S listed as device; reverse list contained UsbFfs tcp:8765 tcp:8765 |
| Backend reachability | PASS | PC health request returned real/CUDA/both-model status through SSH |
| Installation and launch | PASS | Local ADB returned Success; launch returned Events injected: 1; Gloria then confirmed visible app content |
| Virtual rooms | PASS — manual | Gloria entered the rooms and confirmed correct display |
| Capture inside rooms | PASS — manual | Gloria confirmed captures worked inside the rooms |
| Real-world environment | PASS — manual | Gloria confirmed the real-world environment was visible and working |
| Feature availability | PASS — tester report | Gloria reported seeing all features; individual controls were not enumerated separately |

Selected terminal excerpts, with device identifiers and personal local paths omitted:

~~~text
List of devices attached
[Quest serial] device product:panther model:Quest_3S device:panther transport_id:1

Performing Streamed Install
Success

adb reverse tcp:8765 tcp:8765
8765

curl --fail --max-time 5 http://127.0.0.1:8765/health
{"status":"ok","mode":"real","models":["dino_vits16","dinov2_vits14"],"device":"cuda"}

adb shell monkey -p org.seesaw.quest.gloria -c android.intent.category.LAUNCHER 1
Events injected: 1
~~~

The terminal evidence alone establishes installation, launch request and backend reachability. Gloria's subsequent headset observation establishes that the app rendered and could be used successfully.

## Problems encountered and resolution

| Problem | Resolution / outcome |
| --- | --- |
| No Godot executable or export/build templates found for this checkout | Downloaded standard Godot 4.7.2 and matching templates; configured isolated Godot settings, Java 21 and the existing Android SDK; installed the Android build template and exported |
| Remote ADB protocol faults / failure to read server response | Restarting the tunnel temporarily restored detection. Final workaround: SCP plus Windows-local ADB installation, keeping the SSH backend forward. Root cause was not established |
| INSTALL_FAILED_UPDATE_INCOMPATIBLE | The new debug key differed from the installed app's signing key. Exported as org.seesaw.quest.gloria / SeeSaw Gloria and installed alongside the original without deleting it |
| Black headset display during incomplete deployment | No successful new-app launch had occurred at that point. The headset was awakened and deployment completed; the final run displayed correctly. No rendering defect was diagnosed |
| Missing project icon and xr/openxr/extensions/hand_tracking warning during export | Messages remained; export and installation completed. Neither warning was fixed or established as a runtime blocker in this session |

## Repeating this deployment

Keep the fresh backend on Jessica running on port 8766. On the Windows USB host, keep an SSH local forward running (substitute your configured SSH destination):

~~~powershell
ssh -N -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -J cremi -L 8765:127.0.0.1:8766 <user>@jessica
~~~

In another Windows terminal, use the local Android SDK's ADB to install seesaw-gloria.apk, reverse port 8765 and launch org.seesaw.quest.gloria. Verify the forwarded health endpoint before probing. Reapply adb reverse after reconnecting the USB cable.

**Helper limitation:** tools/quest.sh hardcodes org.seesaw.quest. Its install/launch, backend settings and app-log commands do not target the Gloria variant correctly. Use direct ADB commands specifying org.seesaw.quest.gloria for this variant. The package rename is a local workaround, not a change to the shared default package.

## Scope of acceptance

A12 is recorded as **Pass (assisted)**, with the fresh source commit, tester, machines, results and setup deviations recorded. The reusable backend environment and package/signing overrides are explicit qualifications.

This also adds functional headset evidence for startup, capture, real-model connectivity, virtual rooms and the real-world mode. It does not replace other sessions' detailed acceptance evidence. No new quantitative latency/FPS measurements, probe-count reliability test, injected-failure recovery test, both-eye alignment check or FeatUp kernel verification is claimed. No video, screenshots, runtime log or APK checksum were retained for this session.
