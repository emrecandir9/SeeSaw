# Lab session: measuring on the headset

One session of about 20 minutes, with the Quest 3S plugged into jessica (the sidecar runs there too), gives the numbers for A1, A2, A3, A4, A7, A9, A10 and A11 in [the acceptance record](testing.md#acceptance-record). The app and the sidecar log everything themselves; you follow the steps below so that every situation the rows need actually happens.

## What is recorded

| Where | Line | What it gives |
| --- | --- | --- |
| `session.txt` | written by `session-start` | Date, machine, headset model and OS, battery, app install time, GPU and driver |
| App log | `seesaw session` | Build (commit baked in by `tools/quest.sh build`), Godot, renderer, device |
| App log | `seesaw xr` | Display refresh rate (72, 90 or 120 Hz) |
| App log | `seesaw startup`, `seesaw scene`, `event=room_ready`, `event=camera_ready`, `event=backend_check` | App start, every scene switch and how long it froze the picture, first camera frame, backend check time |
| App log | `seesaw probe=` | Per request: upload format and size, capture to submit, encode, client total, server total |
| App log | `seesaw done` | Per request: mode or room, probe or lens fill, models, real or mock backend, applied or discarded, apply time, capture to painted, head movement and turn during the probe, frame rate and longest frame during the probe and before it |
| App log | `seesaw slow_frame` | Any frame longer than 1.5 refresh intervals, with the last button or stick used before it |
| App log | `event=probe_failed`, `fallback`, `late_discarded`, `trigger_ignored`, `recovered` | Every failure and its reason, ignored triggers, time to recover |
| `sidecar.log` | startup lines | Python, torch, CUDA, GPU, FeatUp path and checkpoint hashes (A4) |
| `sidecar.log` | `stages` | Per model and probe: encode, cluster, FeatUp, assign, match, group count, first (cold) probe, colour-match similarity (A7) |
| `sidecar.log` | `request` | Per request: status, models, image format and size, server total |

What the logs cannot show is whether the picture looks right (lens aligned in both eyes, colours on the right surfaces). Record the headset screen for those: the recording is also video footage.

## Before the lab (on the Mac)

1. Merge or check out the commit to test, with no uncommitted changes.
2. Build and install the app with the headset on the Mac's cable:
   ```bash
   tools/quest.sh build
   ```
   ```bash
   tools/quest.sh install
   ```
   `build` prints the commit and the APK's SHA-256; the app writes the commit into its log.
3. Copy the repository to jessica as usual (`~/SeeSaw`), so it has this `tools/quest.sh` and `sidecar/`.

## On jessica, once

`adb` is not installed on jessica. Google's platform-tools need no admin rights: download `platform-tools-latest-linux.zip` from developer.android.com, unzip it into `/local/mucandy/`, then in every terminal:

```bash
export ADB=/local/mucandy/platform-tools/adb
```

If `$ADB devices` lists the headset as `no permissions (missing udev rules?)`, the lab machine does not let a normal user open it, and only an admin can change that. Then use the 11 Dec setup instead: headset on the Mac, ssh tunnel to jessica ([camera-probe.md](camera-probe.md)); the numbers then include the tunnel, so say so in the record.

## The session

Terminal 1, in `~/SeeSaw`:

```bash
tools/quest.sh session-start lab
```

It records the session header, moves older app logs aside, connects the cable and restarts the app. It prints the sidecar command for terminal 2, with the session folder filled in:

```bash
cd ~/SeeSaw/sidecar && . /local/mucandy/seesaw/env.sh && python server.py 2>&1 | tee <session folder>/sidecar.log
```

Wait for the FeatUp lines and `Uvicorn running`, then put the headset on and start the screen recording.

| Step | Do | For |
| --- | --- | --- |
| 1 | Start menu → Virtual room → Living room | Load times, backend check |
| 2 | Stand still, aim at the same view, 10 probes about 3 s apart | Warm medians (A9), colour stability (A7) |
| 3 | Take a step sideways, then 5 probes while turning slowly | Head movement during probes (A2), matching over small view changes (A7) |
| 4 | Step so a surface hidden by furniture comes into view, probe | Newly revealed surface stays unpainted (A6, on the recording) |
| 5 | Lens on (left trigger), 5 probes; move, pin and resize it; Y for disagreement | Paired A+B timings, lens fill time (A8, A9) |
| 6 | Change the group count (right grip) to auto and to 4, probe after each | Auto vs fixed cluster time |
| 7 | Press the trigger quickly several times during one probe | Ignored triggers (A11) |
| 8 | Rooms → Street, then Saloon, 3 probes each | Room load times, cold first probe per room |
| 9 | Menu → Real world: 5 probes, lens on, 3 more | Camera start time, real-world timings |
| 10 | Stop the sidecar (Ctrl+C in terminal 2), probe twice, start it again, probe | Failure, reconnect, time to recover (A11) |
| 11 | Stop the sidecar and start the slow mock: `python server.py --mock --delay-ms 3000 2>&1 \| tee <session folder>/sidecar-mock.log`. Probe 5 times; walk and move the lens during each 3 s wait | Frame rate during slow inference (A10) |

Then, in terminal 1:

```bash
tools/quest.sh session-end
```

It copies the app's logs into the session folder and writes `summary.md`: session header, request counts, latency per mode and kind (cold apart, then warm median and range), server stages per model, frame rate during requests and idle (real and slow), slow frames by control, load times, head movement, colour-match similarity, and reliability. Copy the folder to the Mac (`scp -r jessica:~/SeeSaw/reports/lab/<session> reports/lab/`) along with the recording; the numbers then go into the acceptance record.

To summarize a folder again, or one from another machine:

```bash
python sidecar/tools/summarize_session.py reports/lab/<session>
```
