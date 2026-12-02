# G2 asynchronous probe client and desktop integration

Owner: Gloria. Plan v2 (25 Nov), pages 5–6, 8, 10–11. Target: 1 Dec real single-model loop; A10/A11 remain pending integrated headset/lab-PC evidence.

The initial increment added isolated network scripts and lifecycle tests after E1 and the Godot CI pin. The second increment integrates G1 captures with the asynchronous client through capture_bridge.gd and main_xr.gd. G2 now includes the commits from G1 PR #11. No Biswarup-owned, Yernur-owned or sidecar implementation files were edited. The isolated test runner remains available.

## Consumer interface

Instantiate `godot/scripts/network/probe_client.gd` as a Node. Configure `endpoint`, `timeout_seconds` and `allow_mock` before submission. Mock acceptance defaults to false; explicitly enable it for desktop development. The 15-second timeout is provisional, not a lab measurement.

- `submit(rgb_png, capture_context, models, mock_scenario="") -> String`: returns a new transport probe ID or an empty string if rejected. Supply a 224×224 RGB8/RGBA8 PNG and one or two distinct model IDs. Request model B only while the lens is enabled. Both requested models receive the same image part.
- `result_ready(probe_id, response, capture_context)`: emits a fully validated response, including decoded L8 `labels` images and measured `client_total_ms` (submit through validation; excludes application/render time). Keep `mode`, `upsampler`, model IDs and server timings visible in downstream UI. Nearest upsampling never satisfies A4.
- `acknowledge(probe_id, applied)`: call after the consumer applies all requested model results, or pass false to discard. Only a true acknowledgment advances matching history for the included models. Requests remain blocked until this decision. Do not acknowledge texture receipt as application.
- `reset_session()`: call on scene changes, backend changes or switching mock/real mode. Cancels transport and invalidates pending callbacks/acknowledgments, starts a new session and clears per-model matching history. The consumer must clear its old overlay too.
- `state_changed(state, detail)`: `idle`, `requesting`, `awaiting_apply`. Yernur can use this for Busy/error text. Failures return to idle with a reason, preserve matching history and leave the consumer's last valid overlay alone. Retry is explicit: submit again with a fresh transport ID; there is no automatic retry storm.

G1's capture ID and the transport probe ID are separate: include the capture ID in `capture_context`, along with saved camera transform, view/projection, depth Image and capture timestamp. Values and Resources are deep-copied at submission. Bind replies to this saved context, never the live headset. This separation gives every retry a unique server identity while preserving the original capture identity.

The client can fetch maps for RGB-only desktop development. **B1 must reject surface application when actual capture depth is missing** and call `acknowledge(id, false)` if no result was applied. This client does not pretend to implement capture-depth rendering or overlay acceptance. The diagnostic G1-to-G2 bridge is implemented. Depth-aware spatial application remains a follow-up after B1 is available.

## Validation and lifecycle

The HTTP request is asynchronous and bounded by a deadline and 2 MiB response limit. A generation token rejects callbacks after timeout/reset. Replies must match schema/status/probe ID, requested model order/count, dimensions, mode, matching reference, attention ranges, timing shapes and upsampler. Labels must be 224×224 8-bit grayscale PNG with values 0–7. IHDR is checked before decode to bound image allocations. Validation is all-or-nothing across models. `matched_to: null` is valid and means history reset; it is not a stale transport response.

Run from the repository root with Python dependencies from `sidecar/requirements.txt` installed:

```text
python tools/test_g2.py --godot /path/to/Godot-4.7.2
```

The runner starts two loopback-only mock servers, runs headless Godot in a temporary project, then terminates its servers. Tests cover multipart exchange, asymmetric label origin, frozen nested/image context, busy rejection, apply/discard bookkeeping, per-model history, wrong IDs/labels/HTTP errors, malformed second-model data, reset/late callbacks, timeout with a continuing main loop, explicit retry, mock rejection in real mode, disconnect and reconnect. The existing required Godot CI job now runs these checks even before G1's project is merged.

27 Nov local evidence: Windows laptop, Python 3.12, Godot 4.7.2.stable.official.ed1daf0bf, mock backend: lifecycle suite PASS. This is not measured headset frame-rate or lab performance evidence. CI uses Python 3.11.

## API freeze and outstanding gates

`docs/api.md` remains a draft. This increment uses its current multipart image + metadata form field, port 8765, top-left grayscale labels and per-model max-normalized attention. It does not unilaterally declare the 27 Nov freeze complete. Emre/Gloria must confirm the open contract decisions; Biswarup must verify texture/projection conventions; timeout needs cold/warm lab measurements. Model B is still the 1 Dec team decision.

Before G2 completion: connect the implemented capture bridge to B1's depth-aware application; connect Y1 status and end-to-end timing through actual display; test a real backend on the lab PC; measure headset responsiveness during slow inference; record A10/A11 with commit, machine, tester and evidence.
## Integrated desktop evidence - 30 Nov 2026

### Environment

- Tester: Gloria.
- Machine: Windows 11 laptop, Intel Arc integrated graphics.
- Godot: 4.7.2.stable.official.ed1daf0bf.
- Renderer: OpenGL Compatibility.
- Python: 3.12.10.
- PyTorch: 2.15.0+cpu.
- Backend: E1 DINOv2 ViT-S/14, CPU, nearest upsampling.
- Tested G2 branch baseline: 818ab949.
- No active XR headset.

### Launch

Start the backend from sidecar/:

    python server.py --mock

Or, for the current E1 real backend:

    python server.py --device cpu

From the repository root:

    godot --path godot --xr-mode off -- --desktop --g2-mock
    godot --path godot --xr-mode off -- --desktop --g2-real

SEESAW_ENDPOINT can override the default endpoint
http://127.0.0.1:8765/probe.

The diagnostic bridge is opt-in. Without either G2 launch flag,
the original standalone G1 behavior is preserved.

### Integration behavior

G1 capture_completed submits the actual RGB PNG and frozen
capture context to ProbeClient. Capture and transport IDs are
distinct. Additional triggers are rejected while busy.

Validated label maps are displayed in a diagnostic 2D preview.
Backend mode, model ID, upsampler and timing information are
reported. No spatial overlay is applied.

The bridge acknowledges diagnostic results with applied=false.
Therefore, matching history never advances merely because
a label preview was displayed.

### Test results

| Test | Result |
| --- | --- |
| Godot import and script parsing | PASS |
| G1 rendered capture regression suite | PASS |
| G2 isolated lifecycle suite | PASS |
| Windows mock process cleanup | PASS |
| Integrated mock capture and response | PASS |
| Artificial backend delay of 3 seconds | PASS |
| Artificial backend delay of 8 seconds | PASS |
| Busy-state trigger rejection | PASS |
| Sequential requests with unique IDs | PASS |
| Frozen context in automated tests | PASS |
| Different camera poses and live-view movement | Observed |
| Real DINOv2 CPU inference | 8/8 successful |
| Image-dependent label maps | PASS |
| Unexpected backend mode rejection | PASS |
| Wrong probe ID rejection | PASS |
| Invalid cluster labels rejection | PASS |
| HTTP 500 handling | PASS |
| Backend disconnection | PASS |
| Reconnection in the same Godot session | PASS |
| Visual retention of previous preview during failures | Not conclusively recorded |

The isolated suite also covers timeout, late callbacks, reset,
matching bookkeeping, malformed responses and explicit retry.

### Development latency measurements

All values are milliseconds. These are laptop debugging
measurements, not final XR or lab-PC performance figures.

| Probe | Encode | Cluster | Server | Client | Capture-to-preview |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 1 (first) | 47.91 | 2776.95 | 2848.03 | 2880.03 | 2900.94 |
| 2 | 50.75 | 36.00 | 89.88 | 116.54 | 137.51 |
| 3 | 49.77 | 60.39 | 113.50 | 130.82 | 153.09 |
| 4 | 51.75 | 47.25 | 101.59 | 133.86 | 153.88 |
| 5 | 50.63 | 57.33 | 111.84 | 150.72 | 172.57 |
| 6 | 55.23 | 52.15 | 110.91 | 131.56 | 149.37 |
| 7 | 49.06 | 52.35 | 105.44 | 133.24 | 155.87 |
| 8 | 49.77 | 56.08 | 108.95 | 130.04 | 152.96 |
| Warm mean | 50.99 | 51.65 | 106.02 | 132.40 | 153.61 |

Warm capture-to-preview median: 153.09 ms.
Warm capture-to-preview range: 137.51-172.57 ms.

The first clustering call was substantially slower than
subsequent calls, suggesting initialization overhead.
The exact cause was not profiled.

Capture-to-preview measures the update of a diagnostic
texture, not physical display latency or spatial application.

### Remaining acceptance gates

- A10: desktop responsiveness evidence collected. Headset
  rendering, input and measured lab-PC frame rate are pending.
- A11: desktop lifecycle and failure recovery evidence collected.
  Integrated spatial-result reliability remains pending.
- A2: automated frozen-pose evidence exists, but final XR
  capture and real depth validation remain pending.
- A4: nearest upsampling is not FeatUp acceptance.
- A9: console/debug timing is not the final headset HUD.

B1 depth-aware overlay, Y1 HUD, E2 FeatUp and E3 matching
integration remain outstanding. Model B paired inference
depends on the team decision and E4 implementation.

Native Quest testing is blocked by ADB authorization.
Laptop PCVR Link is blocked by GPU compatibility.

The plan's final repeatability protocol still requires ten
consecutive probes, a disconnect/reconnect cycle, warm median
and range, and evidence on the lab PC with the integrated app.
