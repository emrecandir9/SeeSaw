# Desktop correctness improvements — 12 December 2026

Base: main `785f3cc8b52a4ff8bd70c32dce90096ab128b3c3`, including merged PRs #39
(API freeze and headset evidence) and #40 (lab logging). Open G3 PR #31 is not
included or superseded. No scene files, project settings, model selection, API
payloads, capture-depth conventions or lab acceptance statuses were changed.

## Changes and review routing

- **Biswarup — overlay/shader:** use the current eye offset transformed by the shared
  inverse view matrix for the world-space lens. In mono the offset is zero.
  CPU pointing uses the same 6x6 Gaussian winner as the display shader, with clamped
  texels and lower-ID tie breaking. Raw maps remain intact for scientific statistics.
  A/B alignment now uses exact maximum-overlap assignment (256 subset states) rather
  than greedy matching; ties are deterministic. Agreement describes raw grouping
  overlap, not semantic/model accuracy. Smoothing is cosmetic and can remove thin regions.
- **Yernur — UI, Gloria — lifecycle review:** reserve camera readback before awaiting
  the frame, so another trigger or lens fill cannot claim the client. Busy presses
  retain the existing ignored-trigger logging; no queue or concurrent request added.
  Reset clears cached/queued captures, fill flags, group statistics and pending
  client work. Readbacks captured before reset are rejected. Failed health checks
  invalidate previously cached success across modes.
- **Emre — sidecar:** bound history to 128 least-recently-used sessions, retaining
  the existing ten probes per model/session. Successful history reads refresh recency;
  eviction removes every model of the session. An evicted reference uses the existing
  unknown-history behavior. Lab summary input/output uses explicit UTF-8, fixing a
  Windows UnicodeEncodeError discovered in the new #40 test suite.

Only scripts, shader, tests and this document changed. Scene edits remain exclusively
with their named owners. Owner review and the team's normal teammate approval/CI
policy still apply before merging; no release or hardware acceptance is claimed.

## Validation

Windows desktop, Intel Arc graphics, Godot 4.7.2 stable official ed1daf0bf,
OpenGL Compatibility, Python 3.12; local mock sidecar. No headset, real-model GPU
inference or FeatUp acceptance run in this task.

Passed:

- Changed/new GDScripts parse with `--headless --check-only`.
- `scripts/overlay/test_display_groups.gd`: exact assignment counterexample
  (16/25 optimum versus 9/25 greedy), deterministic matching, isolated texel,
  5,625 CPU-versus-production-shader pixel comparisons across edges/junctions.
- `scripts/overlay/test_lens.gd`: existing per-camera oracle plus simulated shared
  view and separate eye offsets through the production helper, including rotated
  views. The simulated test demands zero errors outside the oracle exclusion band.
  Negative control: temporarily removing the eye offset fails; restoring it passes.
- `scripts/overlay/test_overlay.gd`: palette, attention, occlusion and smooth borders.
- `scripts/ui/test_backend_check.gd`: fallback and stale-success invalidation.
- `tools/test_ui_loop.py`: room loop, reset then lens, old-capture rejection.
- `tools/test_ui_loop.py --test camera`: camera/test-image loop and same-frame
  readback/second-trigger/lens-toggle race.
- `tools/test_g2.py`: existing transport/lifecycle regressions.
- Sidecar `python -m pytest -q`: 133 passed, 5 skipped (optional dependencies).

Run rendered scripts with:

```text
godot --path godot --script res://scripts/overlay/test_display_groups.gd
godot --path godot --script res://scripts/overlay/test_lens.gd
godot --path godot --script res://scripts/overlay/test_overlay.gd
godot --headless --path godot --script res://scripts/ui/test_backend_check.gd
python tools/test_ui_loop.py --godot <godot>
python tools/test_ui_loop.py --godot <godot> --test camera
python tools/test_g2.py --godot <godot>
```

The engine emits an existing missing hand_tracking setting warning in desktop tests.
Deliberately invalid lens inputs also emit expected warnings. These are not test failures.

## Quest follow-up and deferred work

Use the new docs/lab-session.md workflow: check the lens rim independently in both
eyes (near/far and tilted), pointing at thin borders, repeated/reset inputs, unplug
and reconnect, then frame-time measurements in all furnished rooms. The synthetic
stereo test verifies the math; it does not certify the OpenXR runtime or visual comfort.

Do not infer Quest speed from desktop timings. GPU smoothing cost, readback cost,
physics cadence, calibration/exposure timestamps and transport keep-alive need
target measurements before tuning. Existing JPEG default and lab logging are preserved.
The unmerged G3 integration and full physical-surface MR remain separate work.
