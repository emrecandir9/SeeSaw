# Headset latency on a CREMI machine, 11 Dec 2026

Tester: Biswarup. Machine: CREMI `moneo`, NVIDIA RTX 4000 Ada. Headset (reports `Quest 3S`; `ro.build.version.release` = 14, the Android base of Horizon OS) plugged into the same machine by USB, `adb reverse tcp:8765 tcp:8765`. Sidecar on the same machine: `python server.py --upsampler nearest` (real models, CUDA, **no FeatUp**, so this does not count for A4). Upload: JPEG (the app's default). Room: Saloon, virtual room. Repository commit on the machine: `e555b5b` (`main` after PR #38); the app build is the one already installed on the headset, its commit was not logged.

Each probe is one `seesaw probe=` line of the app's log, read live with `adb logcat`. The lens state is not logged; it is read from the reply size (about 1000 bytes: model A only, about 1890 bytes: A and B). `markers.txt` gives the line ranges. Every number below is recomputed from the raw lines by `python summarize_probes.py` (standard library only); its full output, with spread and intervals, is [summary.md](summary.md).

## What each number measures

From `godot/scripts/network/probe_client.gd` and `sidecar/server.py`:

- **Capture to submit**: from the press (frame grabbed) to the moment the client hands the picture over: GPU readback and resize on the headset. JPEG encoding comes after it and is reported separately.
- **Client total**: from sending the request to the validated reply.
- **Server total**: the sidecar's own `server_total_ms` (decode, models, grouping). No network.
- **Network**: client total minus server total.
- **Press to result**: capture to submit plus client total. It leaves out the JPEG encode (about 1 ms) and painting, so it is not motion-to-photon.

## Medians (warm)

| ms | Lens off, A only (33 probes) | Lens on, A + B (32 probes) | Difference, lens on - off (95 % interval) |
| --- | --- | --- | --- |
| Press to result | 98.5 | 100.4 | +1.9 (+1.6 to +2.2) |
| Capture to submit (readback, resize) | 71.2 | 71.9 | +0.7 (-1.3 to +2.1) |
| Client total (send to validated reply) | 27.5 | 29.1 | +1.6 (-0.2 to +3.9) |
| Server total | 12.6 | 16.6 | +4.0 (+3.3 to +4.8) |
| Network (client - server) | 14.9 | 12.8 | -2.2 (-3.8 to -0.6) |
| JPEG encode | 0.9 | 0.9 | 0.0 (0.0 to +0.1) |

The interval is a bootstrap over probes (10 000 draws, fixed seed) on the difference of medians. Spread (interquartile range, 90th percentile, min and max) is in [summary.md](summary.md). Excluded: line 1 of the log (a slower second probe, not warm), one probe whose capture took 25 s (it happened when the lens was switched on; cause not confirmed), and two probes taken during a screen recording. The true first (cold) probe of the session is not in `probes-session1.log`; its raw line is [probe-cold-start.log](probe-cold-start.log): client 335.8, server 313.2.

## Evaluation

- **Where the time goes.** About 71 of the 98 ms from press to result is the capture readback on the headset. The models take 13 to 17 ms and the cable round trip about 13 to 15 ms. The server is not the cost here.
- **The second model is cheap.** Model B adds 4.0 ms of server time (interval +3.3 to +4.8) and 1.9 ms from press to result. The press-to-result difference is small but not zero, and its interval excludes zero. The difference in client total and in capture to submit is within noise.
- **The result arrives in steps of about 14 ms.** Press to result is not spread out: with the lens off, 26 of 33 probes fall between 96.8 and 99.8 ms, 4 sit at 112.3 to 113.3 ms, 1 at 126.6 ms and 2 at 84.7 ms. With the lens on, 29 of 32 fall between 99.3 and 100.9 ms and the others are 114.2, 114.4 and 128.5 ms. The steps are one frame at 72 Hz (13.9 ms). This is consistent with the app picking up the reply on a frame boundary, but the display refresh rate was not logged in this session, so it is an inference. If it holds, a few milliseconds of server time are hidden by the frame and only show up when they push a probe over a frame edge (the slow tail).
- **The tail is the server.** The lens-off median server time is 12.6 ms but its 90th percentile is 28.2 ms (maximum 39.8). All 6 warm probes with a server time above 20 ms came after a pause of 27 s or more (27 s to 458 s); the other probes followed a median gap of 1 to 2 s. The GPU may be idling or clocking down during a pause; this was not tested.
- **Reproduction in a second session.** A second session logged by a script (`probes-video2.csv`, lens off, taken while the headset recorded video, 14 probes after excluding the first and an 11 s capture outlier) gives a median of 98.8 ms from press to result, 72.6 ms capture, 12.4 ms server. It agrees with session 1. It is not used in the table because of the recording and the small count.
- **Why these are lower than the 11 Dec jessica run** ([session review](../headset-2026-12-11/quest-session-review.md): about 41 ms and 82 ms server time, client total 107 to 383 ms above server time). Server time: FeatUp is 25 to 30 ms per model in that run and is absent here, which accounts for the gap (41 to 13 ms for A, 82 to 17 ms for A and B). Client minus server: that run went through a PNG upload and a cable, Mac, proxy and ssh tunnel to jessica; here the upload is JPEG and the sidecar is on the same machine. The two effects were not separated by a controlled run. The sidecar tunnel cannot change the server time.

## Limits

- Software times only. No head-motion-to-photon time and no frame rate is measured (A10 not covered).
- One headset, one room, one person, one machine, 65 warm probes in session 1. 53 of the 68 gaps between probes are 3.5 s or shorter (median 1.4 s), with pauses of up to several minutes between bursts.
- No FeatUp. With FeatUp the server time would be higher by about 25 to 30 ms per model (the jessica run's FeatUp stage); a run with FeatUp on this machine was not done.
- The app build on the headset was not logged; the repository was at `e555b5b`.

## Files

- `probes-session1.log`: raw probe lines (first session). `markers.txt`: which lines are lens off or on. `probe-cold-start.log`: the first probe of the session, from the headset's own log.
- `summarize_probes.py` and its output `summary.md`.
- `probes-video2.csv`, `meta.json`: the second session, logged by a script (`reports` outside the repository); not used in the table.
- The screen recordings (83 MB and 208 MB) are not in the repository.
