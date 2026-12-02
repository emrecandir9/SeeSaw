# Sidecar repeatability run on jessica, 3 Dec 2026

- **Commit:** `cacb2c3` (branch `emre/E3-matching`), synced to `~/SeeSaw/sidecar`
- **Machine:** CREMI `jessica`, NVIDIA RTX 4000 Ada, torch 2.15.0+cu134, FeatUp @ `6b5a6c0` with its CUDA kernel
- **Tester:** Emre
- **Command:** `python server.py --port 8765`, then `python -m tools.bench_probe --runs 10 --json jessica-bench-2026-12-03.json` ([raw records](jessica-bench-2026-12-03.json))
- **Tests:** `pytest -q`: 165 passed, none skipped (FeatUp, CUDA and real-model tests included)

## Startup (A4 record)

Server ready 3.1 s after launch (weights cached). Warm-up: DINO v1 550 ms, DINOv2 49 ms.

```
model=dino_vits16 upsampler=featup_jbu execution=cuda kernel checkpoint=.../dino16_jbu_stack_cocostuff.ckpt sha256=407dff491058280abfbf38647e9365bf6397bc53d03b13251ed5a6715ef8d1b2
model=dinov2_vits14 upsampler=featup_jbu execution=cuda kernel checkpoint=.../dinov2_jbu_stack_cocostuff.ckpt sha256=438dad4dedb3c3ba4b7fa13d1c8eb465dafd323dadc039afd04b15178ea7b38c
```

## Timings

Two fixture images × 10 probes. Every probe requests both models (lens on), and each one is matched against the previous probe, as the client does. Stage times are per model. `server_total` and `client_total` cover the whole paired probe, so they appear in both models' rows. The client ran on jessica itself, so no network time is included.

| Model | Stage | Cold (ms) | Warm median (ms) | Warm min–max (ms) | n |
| --- | --- | --- | --- | --- | --- |
| dino_vits16 | encode | 5.4 | 3.4 | 3.4–3.7 | 19 |
| dino_vits16 | cluster | 13.9 | 13.8 | 13.5–14.2 | 19 |
| dino_vits16 | featup | 26.0 | 24.8 | 24.4–25.8 | 19 |
| dino_vits16 | assign | 7.6 | 2.9 | 2.8–6.1 | 19 |
| dino_vits16 | match | – | 1.5 | 1.4–1.6 | 18 |
| dinov2_vits14 | encode | 3.7 | 3.2 | 3.0–3.8 | 19 |
| dinov2_vits14 | cluster | 16.5 | 15.9 | 15.2–17.7 | 19 |
| dinov2_vits14 | featup | 30.0 | 29.8 | 29.1–30.7 | 19 |
| dinov2_vits14 | assign | 3.2 | 2.9 | 2.8–5.5 | 19 |
| dinov2_vits14 | match | – | 1.5 | 1.4–1.6 | 18 |
| both | server_total | 118.6 | 103.2 | 100.8–107.0 | 19 |
| both | client_total | 120.2 | 104.6 | 102.3–108.4 | 19 |

## Matching (E3)

- 18 of 18 warm label maps per model were identical to the previous probe's map.
- All 36 matches kept the IDs (`ids=[0..7]`), as expected for repeated probes of the same image.

This shows that matching is stable and cheap with the real models and FeatUp. It is not the headset A7 test, which still needs nearby viewpoints from the Quest.
