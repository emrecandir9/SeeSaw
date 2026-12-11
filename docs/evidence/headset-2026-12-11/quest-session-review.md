# Quest session review, 11 Dec 2026

Source: a 6:24 headset recording (640×360, 30 fps), the sidecar log from the same run (jessica, RTX 4000 Ada, both models with FeatUp), and the code where a finding needed checking. The Godot log on the headset had already been overwritten (256 KiB buffer), so causes that need it are marked as likely, not confirmed.

Video time = sidecar log time − 01:29:16.5 (eight HUD probe numbers agree within about 1 s).

Second opinion: Gemini (gemini-4-neon-high) watched the same video at 1 fps (it could not hear the audio) with the same logs and docs. Its extra findings are folded in below after checking them against the frames and the code. Two of its claims were corrected: it calls the real world's request for both models a bug, but `camera_probe.gd:691` sends both on purpose (it is listed here as an inconsistency); and it blames the Saloon's dark ovals on missing depth occlusion, but the overlay uses capture depth.

Correction (after the review): an earlier version listed "the card rolls with the head". It does not: the card follows head yaw only (`info_card.gd`, `follow`); in the video the head itself was rolled.

## What the session covered

| Video | Where | Shown |
| --- | --- | --- |
| 0:00–0:12 | Start menu, room picker | Backend line, 2 modes, 4 room thumbnails, Back |
| 0:12–2:23 | Living room | First probe, lens, pin, disagreement mode, groups 8 → 2 → 4, help on/off |
| 2:24–2:29 | Room picker | |
| 2:30–3:53 | Street | Auto groups, groups 4/6/8, fast repeated probes, lens resize, pin, disagreement |
| 3:54–4:59 | Real world (dark room, orange lamp) | Camera window, pin, paint 0/39/60/100 %, groups 3/5/7 |
| 5:00–5:05 | Menu, room picker | |
| 5:06–6:19 | Saloon | Groups 3–8, lens, disagreement, about 2 probes/s at the end |
| 6:20 | Quest system menu | |

The Test room was not visited.

## Statistics

### From the sidecar log

87 `POST /probe`, all `200 OK`. 9 `GET /health`, all `200 OK`. No reconnects, no missing probe numbers.

| Mode | Time in mode | Probes | Logged probes with the lens on (both models) | Median time between probes | Colour orders of model A |
| --- | --- | --- | --- | --- | --- |
| Living room | 2:11 | 7 | 5 of 6 | 16.8 s | 5 different orders in 6 probes |
| Street | 1:23 | 35 | 7 of 34 | 0.74 s | 11 in 34 |
| Real world | 1:03 | 9 | 8 of 8 (always both, by design) | 3.95 s | 5 in 8 |
| Saloon | 1:13 | 36 | 3 of 35 | 0.62 s | 3 in 35 (28 probes kept the same order) |

The first probe of each session is not logged (nothing to match yet): 83 logged + 4 first probes = 87.

Time from entering a mode to the first result: Living room about 7 s, Street about 13 s, real world about 9 s, Saloon about 9 s. All three virtual entries include the false backend error described below.

### Read off the HUD (zoomed)

| Video | Mode | Probe | Client total | Capture to result | Server total | Stages |
| --- | --- | --- | --- | --- | --- | --- |
| 0:20 | Living room | 1 (A) | 720.5 ms | 817.1 ms | 131.2 ms | encode 14.2, cluster 79.1, featup 26.4, assign 4.8 |
| 2:12 | Living room | 7 (A+B) | 274.2 ms | 387.6 ms | 82.0 ms | A: encode 4.24, cluster 2.12, featup 25.2, assign 4.6, match 1.5; B: encode 2.92, cluster 1.91, featup 30.0 |
| 4:06 | Real world | 1 (A+B) | 327.3 ms | 381.0 ms | 209.1 ms | |
| 6:00 | Saloon | 12 (A+B) | 464.9 ms | 580.6 ms | 81.5 ms | A: encode 4.15, cluster 2.04, featup 25.3; B: encode 2.93, cluster 1.79, featup 29.9 |
| 6:06 | Saloon | 15 (A) | 147.8 ms | 246.3 ms | 40.7 ms | |
| 6:08 | Saloon | 18 (A) | 184.1 ms | 289.6 ms | 40.6 ms | |
| 6:12 | Saloon | 25 (A) | 150.6 ms | 244.8 ms | 40.5 ms | |
| 6:14 | Saloon | 28 (A) | 399.3 ms | 495.7 ms | 41.7 ms | |
| 6:18 | Saloon | 36 (A) | 151.6 ms | 244.8 ms | 40.7 ms | |

What the numbers say:

- Warm server time is steady: about 41 ms for one model, about 82 ms for both. FeatUp is the largest stage (25–30 ms per model). K-means is about 2 ms once warm.
- The GPU is not the bottleneck. Client total minus server total is 107–383 ms: that is PNG encoding, upload and the cable → Mac → CREMI proxy → jessica tunnel. It also varies the most (148 ms to 465 ms at the same server time).
- Capture to result is about 100 ms more than client total every time: the time on the Quest between grabbing the frame and handing it to the client.
- The first probe of a mode is slower on the server: 131 ms in the Living room (cluster 79 ms instead of 2 ms) and 209 ms in the real world.

Agreement % shown in disagreement mode: Living room 44 % (0:50–0:54), 52 % (1:52–1:58), 75 % (2:00–2:02), 94 % (2:04–2:22); Street 70 % (3:28–3:30), 65 % (3:32); Saloon 60 % (5:44), 51 % (5:50–5:52). The Living room went from 52 % to 94 % in 12 s on similar views.

## Working well

- **Start menu and room picker.** Clear backend line (REAL · cuda · both models · address), two large mode tiles, thumbnails with one-line descriptions, Back button, highlight under the pointer (0:00–0:10, 2:24–2:28, 5:02).
- **The real pipeline end to end.** Both models with FeatUp on CUDA in both modes; 87 of 87 probes answered.
- **Groups follow the geometry in the virtual rooms.** Street shutter, awning, bricks and door come out as separate groups (2:44–2:52); the lens splits the door from the wall cleanly (3:36–3:52); the Living room bookshelf is one group (0:40–1:06).
- **Lens.** Inside and outside labels, pinned state with the light blue rim (0:52, 3:36–3:40), resizing (small at 3:44, large at 3:46), disagreement mode with an agreement % (1:52–2:22).
- **Info card.** Short and useful: "N groups found", a settings line (groups, lens, paint, pinned, last time), the attention-per-group bars, backend line, and "last probe X s total, Y s on the server".
- **Busy feedback.** "Looking 0.1 s · The transformers are grouping this view" while a probe runs (2:48, 3:04, 6:10).
- **Colour stability on a still view.** In the Saloon (6:04–6:18), 24 probes at about 2/s kept the same colours (28 of 35 probes, same order).
- **Real-world controls.** Paint opacity, show/hide result and pin/follow head work and appear on the card ("paint 60 % · pinned", 4:08–4:20).

## Not working well

1. **"< Rooms" and "< Menu" cover the card.** They float at a different depth from the card, so they slide over its title and text as the head moves: 0:38–0:46, 1:00, 2:02–2:10, 3:22–3:26, 5:40. At 3:26 they sit large in the middle of the view; at 2:08 "< Menu" drops below the card. They hide "8 groups found", the one line people read first.
2. **False "backend not reachable" on entering every virtual room.** Living room 0:14–0:16, Street 2:33–2:36, Saloon 5:08–5:09: the HUD says "Error: no sidecar at http://127.0.0.1:8765" and the card says "Backend: not reachable at 10.5.5.102:8765", although the sidecar answered every request. It clears 1–3 s later. The message names the old Wi-Fi fallback address, not the cable, which points the user the wrong way. Likely cause (not confirmed without the Godot log): the 3 s `HTTPRequest` timeout (`ui_preview.gd:125`) starts while the room is still loading, then the fallback fails. The real world did not show it.
3. **The help list has no background.** White text straight on the scene, unreadable on light walls, and it sits over the lens and its labels (2:12–2:18, 5:36–5:46). Help stayed on for most of the Saloon (6:00–6:16).
4. **Right-hand hints show through the HUD.** "Trigger probe / Grip number of groups / Stick walk" is visible behind "REAL BACKEND" (0:20, 6:00).
5. **The HUD is too small and too far right.** It is often cut off at the edge of the view (2:12, 6:00), and its numbers were only readable after a 3× zoom of the recording.
6. **Lens in the virtual room is empty until the next probe.** After turning it on: "(no B result yet: probe to fill)" and a clear disc at 1:34–1:44, 3:12–3:16, 5:36–5:38. It costs an extra trigger press each time. The real world does not have this (see the consistency section).
7. **The group count and the title disagree.** The card keeps saying "4 groups found" while the setting steps through 5, 8, auto, 7 (5:18–5:28), and "8 groups found" with "groups 2" (1:14). Nothing says the new count applies at the next probe.
8. **Jagged paint edges.** Group borders are visible staircases on large surfaces (2:44 bricks, 5:16 and 6:00 ceiling edge, 1:24–1:30 wall). The label map is 224×224 stretched over a whole wall.
9. **Paint only where the last probe looked.** After turning away, surfaces are bare and old borders cut straight across walls from the previous viewpoint (1:10–1:18 bare wall, 1:46–1:50 diagonal border). Nothing shows where the last probe's view ended, so it looks like paint is missing.
10. **Real world: paint stops lining up after moving.** The result is a flat panel at the camera window, not paint on the room. After a head move the painted lamp shape sits above and left of the real light (4:34–4:38), and the window frame skews into a trapezoid with two frame outlines, white and green, that no longer overlap (4:40–4:52). This is the known limit of the flat window (`camera_probe.gd:14`: only things at about `WINDOW_DISTANCE` line up; painting real surfaces needs the room mesh, "stage 2"). Still, it is the largest visible difference from the virtual room.
11. **Real world: "paint 0 %" looks like nothing happened.** At 4:26–4:46 the card says "3/5/7 groups found" but nothing is painted. In a dark room this reads as a failure.
12. **Colours reshuffle.** Street: 11 different colour orders for model A in 34 probes; the door changes from yellow (3:06) to blue (3:22). Part of this comes from changing the group count; the rest from moving the view.
13. **Agreement % jumps on nearly the same view** (52 % → 75 % → 94 % in 12 s, Living room). As a measure for the study it needs a note on how stable it is, or averaging over a few probes.
14. **Model names differ between panels.** The HUD says `dino_vits16` / `dinov2_vits14`; the card and the lens say DINO v1 / DINOv2.
15. **Lens labels are sometimes too small to read** (0:52–0:56, 3:12), sometimes fine (1:56–2:04), depending on lens distance. They have no backing, wash out on light walls (0:46–0:50, 1:38), and tilt with the wrist (3:49–3:50). In the real world there are no labels above the lens at all (4:04–4:05).
16. **Help turns itself back on in every mode.** It was on at each entry (0:12, 2:30, 3:56, 5:06), and the user switched it off four times.
17. **Two different times on the card, neither labelled.** The settings line says 0.29 s and the footer "0.27 s total" for the same probe (2:13; 0.29 vs 0.24 s at 4:39). One is the time from capture, the other the client total, but the card does not say which is which.
18. **Small card layout issues.** "help" wraps onto its own line when the settings line is long (1:52–2:18, 3:21–3:33, 5:48–5:56). The launcher says "colours" and "recentres" while the card says "color".
19. **The launcher oversells the real world.** "groups painted on the room" (0:01, 3:53), when stage 1 paints a flat window in front of the room.
20. **Dark oval patches on the Saloon's far wall** (5:49–5:52, 6:00–6:18), shaped like the chandeliers in front of it. The overlay does use capture depth (`capture_depth_provider.gd`), so they are either the chandeliers' own group or the wall the chandeliers hid from the capture; they read as stains either way.
21. **A latency spike in the Street:** "Looking 0.7 s" and 0.76 s total at 3:07–3:08, against 0.16–0.35 s around it.

## UX and UI improvements

1. Put "< Rooms" and "< Menu" in the card's header row, at the card's depth, so they cannot drift over its content. Or put them on the left wrist.
2. Give the help list a dark plate like the card, and attach it to the controllers: left-hand help on the left controller, right-hand help on the right. Turn it off by default after the first successful probe.
3. Merge the HUD into the card as a details row that can be expanded (same plate, same font scale). That leaves one panel instead of three, and the timings stay readable.
4. On room entry, show "Backend: checking…" until both addresses have failed twice. Start the check after the room has loaded, or give it a longer timeout. Name the address that was actually tried first. Clear the stale `10.5.5.102` fallback on the headset if Wi-Fi is not in use (`tools/quest.sh backend usb`).
5. When the group count changes, say "groups 5 · applies at next probe" in the title, or probe again automatically.
6. In the virtual room, request both models every probe (as the real world does), so the lens shows model B the moment it is turned on. Cost: about +40 ms of server time per probe.
7. Smooth the border between groups in the overlay shader (filtered label edges), so large surfaces do not show the pixel grid.
8. Show where the last probe looked (a faint outline of its view, or fade the paint outside it).
9. Use DINO v1 / DINOv2 on the HUD too.
10. Real world: when paint is 0 %, show "paint off (stick up to show)" on the card.
11. Hold the trigger to keep probing, with the rate on the card. The user pressed repeatedly to reach about 2 probes/s (Street, Saloon); doing that on purpose is a better demo.
12. Remember the help on/off choice across modes and rooms.
13. Show one time on the card ("0.27 s, 0.08 s on the server") and leave the breakdown to the HUD.
14. Give the lens labels a dark pill behind them and keep them upright (world up), not rolled with the wrist. Add them in the real world too.
15. In disagreement mode at high agreement (94 % at 2:04–2:22 leaves the lens almost clear), mark the lens faintly so it is not mistaken for an empty lens.
16. Change the launcher's real-world line to what stage 1 does: "groups painted on a window over the camera view".
17. Cut the time outside the server (107–383 ms): send JPEG or raw RGB instead of PNG (PNG encoding on the Quest CPU is the likely part of the ~100 ms before submit), and keep one HTTP connection open between probes (the log shows a new client port per request).

## Real world and virtual room compared

### Consistent

- The same info card layout, the same busy and result text, the same backend line and "last probe" line.
- The same lens controls on the left controller (trigger, X pin, Y disagreement, stick left/right size, stick click help).
- The same HUD contents and the same right-trigger probe and right-grip group count.
- "< Menu" goes back to the start menu from both. The virtual room adds "< Rooms".
- Similar latency once warm.

### Inconsistent

| | Virtual room | Real world |
| --- | --- | --- |
| Where results go | Painted onto 3D surfaces | A flat panel at the camera window, which stops lining up after the head moves |
| Models per probe | Model A only; B only with the lens on | Always A and B (`camera_probe.gd:705`), so twice the server time but the lens is instant |
| Lens when turned on | Empty until the next probe | Shows B at once |
| Right stick | Walk | Up/down paint opacity, click camera image |
| A / B buttons | Not used | Show/hide result, pin/follow head |
| Paint opacity, show/hide | Not available | Available |
| Lens | A 3D disc in front of the left controller; distance 0.15–3 m with left stick up/down | A 2D circle inside the camera image (`camera_probe.gd:129`): size only, no distance |
| Card settings line | groups · lens · time | groups · paint % · lens · pinned · time |
| Backend check on entry | False error on all three rooms | No error |
| Lens labels above the rim | Yes | None |

Proposed alignment: same models per probe in both, and paint opacity and show/hide in the virtual room too (the A and B buttons are free there; the right stick is taken by walking). Painting onto real surfaces with the room mesh (the planned "stage 2") would remove the largest difference, and with it the different lens; it is a large piece of work.
