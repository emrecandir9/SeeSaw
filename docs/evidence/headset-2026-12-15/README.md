# Presentation run on the headset, 15 Dec 2026

Tester: Emre. Headset: Quest 3S, native app (`org.seesaw.quest`). App: `build/seesaw-quest.apk`, built 15 Dec 14:44 from a checkout at `07671a2` (`emre/lab-logging`, merged into `main` as PR #40; it does not contain PR #41). Backend: real models on CUDA, DINO v1 ViT-S/16 and DINOv2 ViT-S/14, both with FeatUp, reached at `127.0.0.1:8765` from the headset (the card says `Backend: REAL · cuda · DINO v1, DINOv2` and `DINO v1 FeatUp` / `DINOv2 FeatUp` on every probe). The GPU machine was not logged.

The headset screen recording (`org.seesaw.quest-20261215-154143-0.mp4`, 4:31, 1920×1080, no sound, 411 MB) is the video used for the presentation. It is not in the repository. The stills below are taken from it.

## What the recording shows

| Time | Scene | What happens |
| --- | --- | --- |
| 0:00–0:20 | Start menu | Virtual room / Real world choice, then the room picker; the menu reports `Backend ready · cuda · DINO v1, DINOv2`. The first 4 s show the Quest system bar over the app. |
| 0:25–1:55 | Street | Help card; 8 and 5 groups painted on walls, door, barriers and props; lens (DINOv2 inside, DINO v1 outside) and disagreement mode (60 % agree). |
| 2:00–2:55 | Living room | 8, 3 and 4 groups as the group count changes; lens and disagreement mode (84 % agree). |
| 3:00–4:20 | Real world | Camera window in the lab, upright, pinned; 4 and 7 groups; lens and disagreement mode (86 % agree). |
| 4:25 | Start menu | Back to the start menu. |

Every probe in the recording is answered by the real models; no `MOCK BACKEND` appears.

## Latency

The latency figures for this release are Biswarup's measurement on CREMI `moneo` ([headset-2026-12-11-moneo](../headset-2026-12-11-moneo/README.md)), not this recording: warm medians of 98.5 ms from press to result with the lens off and 100.4 ms with it on; server 12.6 and 16.6 ms (model B adds 4.0 ms). That run had no FeatUp; with FeatUp the server time is about 25 to 30 ms higher per model ([11 Dec session review](../headset-2026-12-11/quest-session-review.md)).

## Rows covered

- **A1:** the app starts on the headset and runs through all three modes with the right controller's pointer; together with the 11 Dec log (head and both controllers tracked, runtime, renderer, connection) this covers the row.
- **A3:** real models answer every probe in three scenes (not on a tagged commit).
- **A5:** groups and attention painted on the room surfaces in the headset (street, living room).
- **A6 (part):** groups end at the edge of the captured frame, and the barriers in front of the street wall take their own groups. Newly revealed surfaces after a sideways step are not shown.
- **A8:** lens, labels and disagreement mode in all three scenes. The recording is one eye only.
- **A9:** the result card with groups, attention bars, backend, models and per-probe times is readable in the headset.
- **CAM:** camera feed in Real world mode, upright, permission granted, groups on the camera window.

Not in the recording: A2 (a delayed result after real movement), A6 (newly revealed surfaces), A10 (frame rate), A11 (disconnect and retry), A12, and the lens in both eyes for A8. A2, A6, A8 (both eyes), A10 and A11 were checked by hand on the headset after the recording and all worked (reported by Emre; no recording or log, no frame rate number). A12 is still open.

## Notes

- The living room's TV screen sometimes stays black instead of taking a group color (2:20–2:25, 2:50–2:55).
- Classmates are visible in the Real world part of the recording; the stills here avoid them.

## Files

- `040s_street_groups.jpg`, `095s_street_lens_disagreement.jpg`
- `135s_living_room_groups.jpg`, `159s_living_room_wall_4_groups.jpg`, `170s_living_room_lens_disagreement.jpg`
- `187s_real_world_groups_paint60.jpg` (paint at 60 %), `215s_real_world_groups.jpg`, `245s_real_world_lens.jpg`
