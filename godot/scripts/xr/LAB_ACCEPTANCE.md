# Next lab and native session

Status for this integrated revision: NOT EXECUTED in the sandbox. A reachable lab
backend and physical Quest must be provided on the target machine.
This procedure separates backend protocol checks, desktop rendering, and native
hardware acceptance; passing one does not sign off the others.

## 1. Record the machine and backend

Use the reviewed integration commit on the actual RTX 4000 Ada lab PC. Record
commit, OS, GPU/driver, Python, torch/CUDA, Godot 4.7.2, connection mode and tester.
The repository describes the existing lab environment on jessica:
`. /local/mucandy/seesaw/env.sh`. Confirm with its owner before using that path.

Start `python sidecar/server.py --device cuda --upsampler featup --port 8765`.
Keep its startup record: FeatUp checkpoint SHA, execution path, device and models.
Do not silently substitute `nearest` if FeatUp fails. Check `/health` from the client.

Backend-only gate, from the repository root:

```text
python godot/scripts/network/check_backend_acceptance.py --endpoint http://127.0.0.1:8765/probe --require-featup --require-matching --output NEW_EVIDENCE_FILE.json
```

The final pair is A=dino_vits16 and B=dinov2_vits14 (now the checker defaults).
The checker deliberately leaves one response
unaccepted, so the following request references the earlier accepted result.
It validates fixture responses, not rendered application or actual screen latency.
The merged backend implements both models and matching. Record fresh results here;
prior teammate evidence is not a run of this integrated revision.

## 2. Run the actual desktop assembly

```text
godot --path godot --script res://scripts/xr/test_integration.gd -- --desktop --g2-real
godot --path godot -- --desktop --g2-real
```

For a remote lab sidecar, set `SEESAW_ENDPOINT` to its reachable `/probe` URL.
Check the HUD says REAL and FeatUp, the expected A/B IDs and non-null matching
timings after the first applied probe. Capture one RGB image and verify both models
are bound to that capture. Test lens off/on, pin, size, distance and old-B clearing.
Record warm median/range on this machine and ten consecutive successful probes.

## 3. Connect the native app

Build a fresh APK using INTEGRATION.md, package `org.seesaw.quest`.
No earlier APK validates this integrated revision.

For a backend running on the USB-connected PC:

```text
adb devices -l
adb install -r NEW_APK_PATH
adb reverse tcp:8765 tcp:8765
adb shell monkey -p org.seesaw.quest -c android.intent.category.LAUNCHER 1
```

USB reverse reaches the connected PC, not an unrelated lab machine. If the backend
is elsewhere, use its reachable LAN address in `seesaw/endpoint` before export,
or an explicitly configured PC-to-lab tunnel. Bind the server to `0.0.0.0` only
when using LAN and allow the port on that private network. Do not expose it publicly.

Record fresh logs continuously with `adb logcat -v threadtime -s godot` to a new
evidence file. Avoid overwriting earlier evidence. Verify head and both controllers,
right trigger, current eye-independent square capture and attached depth. Confirm
the HUD and capture label can be read in both eyes at the comfortable distance.
Test the left trigger, X and thumbstick for the lens with the real chosen B.
Test both launcher cards, return to menu from both modes, re-enter virtual mode,
and switch all four environments. A switch while inference/readback is pending must
clear old results, reset the matching session and place the viewer at the new start.

## 4. Native disconnect and recovery

1. Apply a valid capture. Record its capture/transport IDs and visible overlay.
2. Remove only the backend link: `adb reverse --remove tcp:8765` (USB mode).
3. Press the right trigger. Require an error followed by idle, with the old overlay
   retained, no matching-history advance, and responsive head/controller tracking.
4. Restore `adb reverse tcp:8765 tcp:8765`; press the right trigger again.
5. Require a new successful result and matching to the last applied result before
   failure, never the failed or discarded request.
6. Repeat with a delayed response and rapid triggers. Only one probe may be in
   flight. Toggle the lens while waiting: old paired replies must not restore B.
7. Test a real cable disconnect/reconnect, re-establish authorization/forwarding,
   and confirm a fresh request works without restarting the app.

## 5. Remaining visual/performance gates

Record both-eye projection and lens alignment, RGB chart orientation/gamma, saved
view after head movement, depth rejection behind the pillar after stepping sideways,
and the absence of HUD/lens/overlay in captured RGB. Measure sustained native FPS
and busy-state responsiveness. The earlier runtime disabled subsampled foveation;
check its effect rather than treating an isolated FPS log as acceptance.

Keep A1-A12 open wherever these observations or backend capabilities are missing.
Yernur owns the shared `docs/testing.md` record; hand over the evidence for that
record without editing their scenes. No release merge is authorized by this checklist.
