# G3 recovery verification - 9 December 2026

**Local desktop/mock acceptance passed. G3 release acceptance remains incomplete.**

Baseline: main `4f84e221267e81b0af97b54ac6031f3d051eaf31`, with the G3 implementation
from PR #29 (`ff0ff421`) applied to branch `gloria/G3-recovery-20261209`.
The tested source is identified by the SHA-256 manifest in
[results.json](recovery-2026-12-09/results.json); this is an uncommitted local candidate.
Machine: Windows laptop, Intel Arc graphics, OpenGL Compatibility,
Godot 4.7.2.stable.official.ed1daf0bf, Python 3.12.10. This is not lab-PC acceptance.

## Verified

- 60 runner checks passed, with no skipped runner suites; `acceptance_passed=true`.
- Sidecar: 98 tests passed, 5 optional tests skipped. This lightweight environment does
  not establish real-model or FeatUp acceptance.
- Runner regressions: 6 passed (error detection, required markers, skip reporting,
  timeout diagnostics and missing executable).
- G2 and assembled G3 ran against a real local HTTP mock server with delayed replies.
  No in-process fixture transport was substituted.
- G3 covered ten probes, paired results on one capture, applied-result matching history,
  stale lens replies, disconnect/retry, all four environments, reset/readback races and
  launcher return/re-entry.
- All 55 downloaded CC0 props were present; furnished-scene tests passed.
- Capture, depth, overlay, highlight, lens rendering/controls (including current-main
  disagreement behavior), HUD, launchers, camera loop and walking checks passed.
- Native staging tests passed using simulated export; no APK was built.

## Corrections and limits

The initial run on this main baseline reproduced the world palette failure (84.86%)
and skipped props; its G3 HTTP acceptance suite passed. The palette adapter disables
highlight blending only for the exact-color oracle. The owner's separate highlight
tests remain enabled and pass. No owner scene or overlay/UI implementation is modified.

Responsiveness is checked over multiple frames while the delayed mock request is in
flight, rather than expecting immediate connection refusal to last multiple frames.
The runner prints failing log tails and retains partial timeout output. Rendered G3
checks restore a drawable window and stop with diagnostics if depth cannot calibrate.
These are local results, not a claim that the historical CI failure was fully diagnosed.

## Remaining gates

1. Publish the recovery candidate and obtain green GitHub `CI passed` plus current
   teammate approval and resolved discussions before merging into main.
2. Run real DINO v1 + DINOv2 with FeatUp on the RTX 4000 Ada lab PC, recording checkpoint,
   execution path, cold/warm timing and the exact tested commit.
3. Validate Quest 3S stereo, tracking, capture, occlusion, lens/HUD, reliability and FPS.
4. Have another teammate reproduce backend and headset demo from a clean checkout
   using README only (A12), then record evidence in docs/testing.md.
5. Tag the tested main commit only after all mandatory gates pass. Build and hash a
   fresh APK if native deployment is selected; Link does not require an APK.

The `offline/` evidence is historical (2 December), not evidence for this revision.
Physical Quest validation remains NOT RUN; see [QUEST_VALIDATION.md](QUEST_VALIDATION.md).
