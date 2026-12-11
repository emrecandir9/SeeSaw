# Physical Quest validation — current G3 revision

Status: **NOT RUN** for the 9 December 2026 recovery candidate.
No tester observation, headset log, stereo image, target-machine timing or current APK evidence
was collected. Earlier headset logs/APKs belong to earlier revisions and are not reused as a pass.

| Field | Record |
| --- | --- |
| Target hardware | Meta Quest 3S and lab PC (RTX 4000 Ada), per project plan |
| Tested integration commit | Pending hardware run; source hashes are in recovery-2026-12-09/results.json |
| APK SHA256 and export log | Not available; fresh export pending |
| Connection/runtime | Not observed; record native USB/LAN or Link and OpenXR runtime during validation |
| Head/controller tracking and trigger | Not tested |
| Both-eye projection/depth/occlusion/gamma | Not tested |
| Lens labels, left-hand controls and both model slots | Not tested |
| Launcher, camera permission/feed and return paths | Not tested on headset |
| Right B environment cycle and scene spawns | Not tested on headset |
| Disconnect/reconnect, stale reply/reset and responsiveness | Not tested on headset |
| Sustained FPS and warm/cold real-model latency | Not measured |

Follow [LAB_ACCEPTANCE.md](../../../godot/scripts/xr/LAB_ACCEPTANCE.md) and attach the commit,
versions, machine, connection mode, observations and raw logs. Keep backend-only, desktop
rendering and physical Quest acceptance as distinct records.
