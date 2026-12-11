# Quest review fixes: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the logic problems from the 11 Dec headset session, add a ☰ help panel, card tabs and a first-entry hint, run model B only while the lens is on, add the chosen extras, and give the start menu and room picker dark purple-accented cards.

**Architecture:** Two small new session-wide helpers (`SeeSawSession` settings/health cache, `SeeSawBackendCheck` health check) are shared by the virtual room (`ui_preview.gd`) and the real world (`camera_probe.gd`). Two new UI nodes (`SeeSawHelpPanel`, `SeeSawEntryHint`) are built in code like `SeeSawInfoCard`, and the info card gains top-edge tabs and a pointer. The sidecar learns JPEG and a fuller warm-up; the client logs per-probe timings so the JPEG default is chosen from headset numbers.

**Tech Stack:** Godot 4.7.2 (GDScript, Compatibility renderer, OpenXR, Quest 3S), Python 3 FastAPI sidecar with Pillow and pytest.

**Spec:** [docs/superpowers/specs/2026-12-11-quest-review-fixes-design.md](../specs/2026-12-11-quest-review-fixes-design.md) (approved 11 Dec). Read it with this plan; section letters (A–M) below refer to it.

## Global Constraints

- Godot 4.7.2, Compatibility renderer; the desktop (no headset) must keep working in both modes.
- Every new visual node on render layer 2 only (`layers = 2`); the capture camera's cull mask is 1.
- Model B (`dinov2_vits14`) is never requested while the lens is off, in either mode. The lens starts off every time a mode opens.
- UI copy in US English. No uppercase tracked labels, gradients, glows or emoji in new UI.
- Start menu and room picker: refined dark cards, one accent: dark purple, used for hover/focus outline only.
- Existing tests keep passing, updated only where the spec changes behaviour on purpose.
- Match the existing code style (tabs, `##` doc comments at the top of each script, typed GDScript, `class_name` for shared nodes).
- Teammates' files are touched (Yernur: `info_card.gd`, `ui_preview.gd`, `comparison_lens.gd`, `launcher.gd`, `menu_button.gd`, `latency_hud.gd`; Biswarup: `seesaw_overlay.gdshader`, `overlay_controller.gd`). Keep their public functions; add, do not rename.
- No commits without the user's go-ahead (user rule). The "Commit" steps below mean: stage the task's files and record the message; commit when the user has approved committing for this branch.

**Commands used below**

```bash
GODOT=~/Downloads/Godot.app/Contents/MacOS/Godot
```

- Headless test: `$GODOT --headless --path godot --script res://scripts/<dir>/<test>.gd` (exit 0 = pass).
- Rendered tests (need the display, start the mock sidecar themselves): `python tools/test_ui_loop.py --godot $GODOT` (virtual room) and `python tools/test_ui_loop.py --godot $GODOT --test camera` (real world); overlay: `$GODOT --path godot --script res://scripts/overlay/test_<overlay|lens>.gd`.
- Network client: `python tools/test_g2.py --godot $GODOT`.
- Sidecar: `cd sidecar && pytest -q`.

Baseline on 11 Dec: the three headless UI tests pass; the rendered ones and `test_probe_client.gd` fail when run headless or without their runner, which is expected (run them as listed above).

## Review Focus

1. **Lens toggled on while a probe is in flight, or toggled on/off repeatedly fast.** Expected: at most one fill request queued, never two in flight, B never shown for a different capture than A. Pinned in Task 3 and Task 4 (`lens on during flight` tests).
2. **Backend comes up after the mode opened (sidecar started late).** Expected: the error disappears as soon as a later check or a probe succeeds; the queued trigger press is sent once. Pinned in Task 2 (`late success clears the error`).
3. **Help panel open while the user pulls the trigger or presses grip.** Expected: trigger does not probe; grip and lens buttons still work (they don't conflict with reading help). Pinned in Task 6.
4. **Right controller pointing at a card tab while the card is moving (head turn).** Expected: the tab test uses the card's current transform; a trigger press either presses a tab or probes, never both. Pinned in Task 7 (`tab hit follows the card`).
5. **Settings carried into a mode whose limits differ** (e.g. a lens radius saved from the virtual room, which allows a different range than the real-world window lens). Expected: each mode clamps the stored value to its own range. Pinned in Task 1 and Task 4.

---

### Task 0: Branch

- [ ] **Step 1:** `git switch -c emre/quest-review-fixes origin/main` from the repo root (the untracked spec, plan and report come along). Expected: `git status -sb` shows the new branch, no tracked changes.

---

### Task 1: Session store (spec H, D cache)

**Files:**
- Create: `godot/scripts/ui/session_settings.gd`
- Test: `godot/scripts/ui/test_session.gd` (new, headless)

**Interfaces:**
- Produces `class_name SeeSawSession extends RefCounted`, all static:
  - `static var groups: Variant = "auto"` (same values as `GROUP_CHOICES`: `"auto"` or int 2..8)
  - `static var lens_radius := -1.0`, `static var lens_distance := -1.0` (−1 = use the component default)
  - `static var disagreement := false`
  - `static var paint_strength := 0.6`
  - `static func hint_due(mode: String) -> bool` — true the first time per mode (`"virtual"`, `"real"`), then false
  - `static func remember_health(parsed: Dictionary, endpoint: String) -> void`
  - `static func fresh_health(max_age_s := 60.0) -> Dictionary` — `{"parsed":…, "endpoint":…}` if remembered within `max_age_s`, else `{}`
  - `static func clamped(value: float, low: float, high: float, fallback: float) -> float` — `fallback` when `value < 0`, else `clampf`
  - `static func reset() -> void` — back to defaults (tests only)

- [ ] **Step 1: Write the failing test** `test_session.gd` (same skeleton as `test_launcher.gd`: `check()`, timer, exit code):

```gdscript
SeeSawSession.reset()
check(SeeSawSession.hint_due("virtual"), "First virtual entry shows the hint")
check(not SeeSawSession.hint_due("virtual"), "Second virtual entry does not")
check(SeeSawSession.hint_due("real"), "The real world has its own first time")
check(SeeSawSession.fresh_health().is_empty(), "No health remembered yet")
SeeSawSession.remember_health({"status": "ok", "models": ["dino_vits16", "dinov2_vits14"]}, "http://127.0.0.1:8765/probe")
check(SeeSawSession.fresh_health().endpoint == "http://127.0.0.1:8765/probe", "Health remembered with its address")
check(SeeSawSession.fresh_health(0.0).is_empty(), "Too old health is ignored")
check(SeeSawSession.clamped(-1.0, 0.05, 0.4, 0.15) == 0.15, "Unset value uses the default")
check(SeeSawSession.clamped(0.9, 0.05, 0.4, 0.15) == 0.4, "Stored value is clamped to the mode's range")
check(SeeSawSession.groups == "auto" and SeeSawSession.paint_strength == 0.6, "Defaults")
```

- [ ] **Step 2:** Run `$GODOT --headless --path godot --script res://scripts/ui/test_session.gd`. Expected: parse error / FAIL (class missing).
- [ ] **Step 3:** Implement `session_settings.gd` per the interface (use `Time.get_ticks_msec()` for age).
- [ ] **Step 4:** Run the test. Expected: exit 0.
- [ ] **Step 5: Commit** `feat(ui): session-wide settings and health cache`.

---

### Task 2: Shared backend check (spec D)

**Files:**
- Create: `godot/scripts/ui/backend_check.gd`
- Modify: `godot/scripts/ui/launcher.gd` (`_check_backend` → use `SeeSawBackendCheck`, call `SeeSawSession.remember_health` on success)
- Modify: `godot/scripts/ui/ui_preview.gd` (`_fetch_models`, `_on_capture`), `godot/scripts/ui/camera_probe.gd` (`_check_backend`, `probe`)
- Test: `godot/scripts/ui/test_backend_check.gd` (new, headless; closed ports `127.0.0.1:9` and `:10` stand in for an unreachable backend), update `test_launcher.gd`

**Interfaces:**
- Consumes: `SeeSawSession.remember_health`, `SeeSawSession.fresh_health`, `SeeSawInfoCard.host(endpoint)`.
- Produces `class_name SeeSawBackendCheck extends Node`:
  - `signal finished(ok: bool, parsed: Dictionary, endpoint: String)`
  - `func start(primary: String, fallback: String, timeout_s := 5.0) -> void` — primary first, fallback only if primary fails; `/health` URL from the probe URL as `launcher._health_url` does today (move that helper here as `static func health_url(base: String) -> String`, keep a forwarding `_health_url` in the launcher for its test)
  - `static func failure_message(primary: String, fallback: String) -> String` → `"Backend not reachable (cable 127.0.0.1:8765, Wi-Fi 10.5.5.102:8765)"`; label `cable` for a loopback host, `Wi-Fi` otherwise; omit an empty fallback.
- Behaviour in both modes (replaces today's per-mode copies):
  - On `_ready`: if `fresh_health()` is non-empty, apply it at once (card backend ready, `lens.set_model_ids`), state `"ready"`; else card shows `"Backend: checking"`.
  - One second after `_ready`, start a check with `timeout_s = 5.0`. Error shown only when `finished(false, …)`, with `failure_message`.
  - Trigger while the state is not `"ready"`: card hint `"Checking the backend…"`, set `_queued_probe = true`, start a check if none runs; on success send exactly one probe and clear the flag.
  - A successful probe response also sets the state to `"ready"` (clears a stale error).

- [ ] **Step 1: Write the failing tests** in `test_backend_check.gd`:

```gdscript
check(SeeSawBackendCheck.failure_message("http://127.0.0.1:8765/probe", "http://10.5.5.102:8765/probe")
	== "Backend not reachable (cable 127.0.0.1:8765, Wi-Fi 10.5.5.102:8765)", "Names both addresses")
check(SeeSawBackendCheck.failure_message("http://127.0.0.1:8765/probe", "")
	== "Backend not reachable (cable 127.0.0.1:8765)", "No fallback, one address")
check(SeeSawBackendCheck.health_url("http://127.0.0.1:8765/probe") == "http://127.0.0.1:8765/health", "Health URL")
var check_node := SeeSawBackendCheck.new(); root.add_child(check_node)
var outcome := []
check_node.finished.connect(func(ok, _p, endpoint): outcome.append([ok, endpoint]))
check_node.start("http://127.0.0.1:9/probe", "http://127.0.0.1:10/probe", 1.0)
# await until outcome non-empty or 5 s
check(outcome.size() == 1 and outcome[0][0] == false, "Both refused: one failure, after trying both")
```

  And in `test_ui_preview.gd` / `test_camera_probe.gd` (rendered, mock sidecar): `"late success clears the error"` — force the state to error, call the trigger handler, check exactly one request is sent once the check succeeds and the card no longer shows "not reachable"; `"cached health skips the check"` — `remember_health` before instancing the scene, check the card shows the backend as ready in the first frame.
- [ ] **Step 2:** Run the headless test. Expected: FAIL (class missing).
- [ ] **Step 3:** Implement `backend_check.gd`, then switch the launcher, `ui_preview.gd` and `camera_probe.gd` to it (delete their own health-request code; keep the card/HUD status calls).
- [ ] **Step 4:** Run `test_backend_check.gd`, `test_launcher.gd`, and both `test_ui_loop.py` runs. Expected: all pass.
- [ ] **Step 5: Commit** `fix(ui): one backend check for both modes, no false error on room entry`.

---

### Task 3: Lens B on demand, virtual room (spec A)

**Files:**
- Modify: `godot/scripts/ui/comparison_lens.gd` (`set_enabled`, `_refresh` label text), `godot/scripts/ui/ui_preview.gd`
- Test: `godot/scripts/ui/test_comparison_lens.gd`, `godot/scripts/ui/test_ui_preview.gd`

**Interfaces:**
- Consumes: `SeeSawSession` (groups, lens radius/distance/disagreement read on `_ready`, written on change; lens on/off and pinned are never stored).
- Produces in `ui_preview.gd`:
  - `var _last_capture: Dictionary = {}` — `{"png": PackedByteArray, "context": Dictionary, "groups": Variant}` of the last A probe sent
  - `func fill_lens() -> bool` — sends `_last_capture` with models `[lens.model_b]` and `client.groups` set to the stored groups for that one submit (restored after); returns false if nothing captured, B already matches A's `capture_id`, or a request is in flight (then sets `_fill_after_flight = true`, run in `_on_result`).
  - On `lens.toggled(true)`: call `fill_lens()`; card hint `"Filling the lens with DINOv2…"` while it runs; title unchanged.
  - On an applied A-only result: `overlay.clear(SeeSawOverlay.SLOT_B)` (B belonged to an older capture).
- `comparison_lens.gd`: `set_enabled(false)` no longer calls `overlay.clear(SLOT_B)`. Label with no capture yet: `"Probe first, then the lens shows DINOv2"`. Remove `"(no B result yet: probe to fill)"`.

- [ ] **Step 1: Write the failing tests.**
  - `test_comparison_lens.gd`: `check(not lens.enabled, "Lens starts off")`; `lens.set_enabled(true); lens.set_enabled(false)` → `check(overlay_stub.cleared_b == false, "Turning the lens off keeps B")`; `check(lens.requested_models() == [MODEL_A], "Lens off asks for A only")`.
  - `test_ui_preview.gd` (mock): probe with lens off → check request `models == ["dino_vits16"]`; turn lens on → check one request with `models == ["dinov2_vits14"]`, same `capture_id` as the A result, and `overlay.alignment().ready` after it lands; lens off then on → check no new request; new probe with lens off → B slot cleared; settings carried: set groups 5, radius 0.2, disagreement on, re-instance the scene → same values, lens off; `"lens on during flight"`: toggle lens on while an A probe is in flight → exactly one B-only request after the A result, none before.
- [ ] **Step 2:** Run `test_comparison_lens.gd` headless and `test_ui_loop.py`. Expected: the new checks FAIL.
- [ ] **Step 3:** Implement per the interface.
- [ ] **Step 4:** Run both. Expected: pass.
- [ ] **Step 5: Commit** `feat(lens): fill the lens with B for the picture on screen; keep B per capture`.

---

### Task 4: Lens B on demand, real world (spec A, F lens labels)

**Files:**
- Modify: `godot/scripts/ui/camera_probe.gd` (`lens_enabled`, `probe`, `_on_result`, lens label)
- Test: `godot/scripts/ui/test_camera_probe.gd`

**Interfaces:**
- Consumes: `SeeSawSession` (lens radius, disagreement, groups).
- Produces in `camera_probe.gd`:
  - `var lens_enabled := false`
  - `func requested_models() -> Array[String]` — `[MODEL_A]`, plus `MODEL_B` while `lens_enabled`
  - `func fill_lens() -> bool` — same rules as Task 3, using `last_input` and the groups that probe used
  - `_on_result` accepts a response with only `MODEL_B` when it answers a fill request (same `capture_id` as the shown A result); otherwise a missing A stays an error
  - Turning the lens off hides B without discarding it; a new A-only result discards B
  - Lens label (spec F): Label3D on a dark rounded pill (reuse `SeeSawInfoCard` shader), placed above the lens circle on the window, text identical to the virtual lens (`"Inside: DINOv2 / Outside: DINO v1"`, the agreement line when both are present, `"pinned"` when pinned), hidden while the lens is off.

- [ ] **Step 1: Write the failing tests** in `test_camera_probe.gd` (mock, test image): `check(not probe.lens_enabled, "Real-world lens starts off")`; first probe request `models == ["dino_vits16"]`; `toggle_lens` → one request `models == ["dinov2_vits14"]` reusing the same image bytes, and the window shows B inside the lens; `"lens on during flight"` as in Task 3; lens label visible only with the lens on and its text starts with `"Inside: DINOv2"`; with `SeeSawSession.lens_radius = 0.9` before instancing, the lens radius is clamped to the real world's maximum; groups chosen in the virtual room (`SeeSawSession.groups = 5`) are the real world's starting groups.
- [ ] **Step 2:** Run `python tools/test_ui_loop.py --godot $GODOT --test camera`. Expected: new checks FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run it. Expected: pass.
- [ ] **Step 5: Commit** `fix(real world): lens and model B off by default, fill on demand, lens labels`.

---

### Task 5: Card logic and timings (spec B timings/labels, E)

**Files:**
- Modify: `godot/scripts/ui/info_card.gd` (remove `add_hints`, HUD position, chips), `godot/scripts/ui/latency_hud.gd` (`model_line`), `ui_preview.gd`, `camera_probe.gd` (`_refresh_card` / `_chips`, left stick click)
- Test: `test_latency_hud.gd`, `test_ui_preview.gd`, `test_camera_probe.gd`

**Interfaces:**
- `SeeSawInfoCard.set_details(on: bool) -> void` — shows the HUD, now placed above the card's top edge, left-aligned with it (`Vector3(PAD, SIZE.y + gap, 0)` in card space, growing upward). `set_help` no longer touches the HUD. `add_hints` and its labels are deleted (callers updated).
- Chips line, both modes, ends with `"☰ help"`; no time chip. Groups chip: `"groups %s" % shown` when the selected value equals the one the shown result used, else `"groups %s (next probe)" % selected`. Write the chip builder once as `static func groups_chip(selected: Variant, used: Variant) -> String` in `info_card.gd`.
- `LatencyHud.model_line("dinov2_vits14", "featup_jbu")` → `"B · DINOv2 (dinov2_vits14) · FeatUp"`; A → `"A · DINO v1 (dino_vits16) · FeatUp"`; unknown IDs keep today's form. Readable names come from the same table the card uses (`SeeSawInfoCard.MODEL_NAMES`).
- Left stick click (`primary_click` on the left controller) → toggle details, both modes. Desktop key `T`. `H` stays help.
- Spelling pass over UI strings in these files: "colours"→"colors", "recentres"→"recenters".

- [ ] **Step 1: Write the failing tests.** `test_latency_hud.gd`: the two `model_line` strings above. New checks in `test_ui_preview.gd`/`test_camera_probe.gd`: `SeeSawInfoCard.groups_chip(5, 8) == "groups 5 (next probe)"`, `groups_chip("auto", "auto") == "groups auto"`; the chips text contains `"☰ help"` and no `" s"` time chip; left stick click toggles `card.hud.visible`; HUD's top-left is above the card (`hud.position.y > SeeSawInfoCard.SIZE.y`).
- [ ] **Step 2:** Run `test_latency_hud.gd` headless, both `test_ui_loop.py` runs. Expected: new checks FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run them. Expected: pass.
- [ ] **Step 5: Commit** `fix(card): pending group count, one time, readable HUD above the card, timings on left stick click`.

---

### Task 6: Help panel and first-entry hint (spec B)

**Files:**
- Create: `godot/scripts/ui/help_panel.gd`, `godot/scripts/ui/entry_hint.gd`
- Modify: `ui_preview.gd`, `camera_probe.gd` (left `menu_button` → help; trigger blocked while open; hint on entry)
- Test: `godot/scripts/ui/test_help_panel.gd` (new, headless), checks in both rendered tests

**Interfaces:**
- `class_name SeeSawHelpPanel extends Node3D`:
  - `func _init(mode: String)` — `"virtual"` or `"real"`; builds a 0.95 × 0.6 m dark rounded panel (info-card shader), all nodes `layers = 2`
  - `func open(head: Node3D) -> void` — places it 1.0 m ahead at eye height, level, facing the head; stays put while open
  - `func close() -> void`, `func toggle(head: Node3D) -> void`, `var is_open: bool`
  - `func rows(side: String) -> Array[Array]` — `[[group, control, action], …]` for `"left"`/`"right"`, used by the test
- Content (exact copy; mode-only rows filtered):
  - Left, group "Comparison lens": Trigger / lens on / off; X / pin / pick up; Y / only where models differ; Stick ←→ / lens size; Stick ↑↓ / lens distance (virtual only). Group "Panels": Stick click / timings on / off; ☰ / this help.
  - Right, group "Probe": Trigger / probe what you look at; Grip / number of groups (auto, 2–8). Virtual group "Move": Stick / walk. Real group "Result window": A / show / hide result; B / pinned / follows you; Stick ↑↓ / paint strength; Stick click / camera image. Group "Card buttons": Trigger on a tab / Rooms or Menu (virtual: "Rooms or Menu", real: "Menu").
  - Footer: "Each color is one group, brighter = more attention. Inside the lens DINOv2 (B), outside DINO v1 (A). DINOv2 runs only while the lens is on." and "☰ close".
  - Headers "Left controller" / "Right controller" in a heavier weight (bigger font + outline), not uppercase.
- `class_name SeeSawEntryHint extends Node3D`: `func show_for(head: Node3D, seconds := 5.0) -> void`, `func dismiss() -> void`; text `"Press ☰ on the left controller for help"`; fades out over 0.4 s.
- Modes: on `_ready`, `if SeeSawSession.hint_due(mode): hint.show_for(head)`; dismiss on first probe or ☰. While `help.is_open`, the right trigger does nothing (grip and lens buttons still work). Desktop: `H` toggles the panel.

- [ ] **Step 1: Write the failing tests** in `test_help_panel.gd`:

```gdscript
var v := SeeSawHelpPanel.new("virtual"); root.add_child(v)
var r := SeeSawHelpPanel.new("real"); root.add_child(r)
check(v.rows("right").any(func(row): return row[1] == "Stick" and row[2] == "walk"), "Virtual right stick walks")
check(not r.rows("right").any(func(row): return row[2] == "walk"), "Real world has no walk row")
check(r.rows("right").any(func(row): return row[1] == "A" and row[2] == "show / hide result"), "Real world A row")
check(not r.rows("left").any(func(row): return row[2] == "lens distance"), "No lens distance in the real world")
check(v.rows("left").any(func(row): return row[1] == "☰" and row[2] == "this help"), "☰ is help")
var head := Node3D.new(); root.add_child(head); head.position = Vector3(0, 1.6, 0)
v.open(head)
check(v.is_open and absf(v.global_position.y - 1.6) < 0.01 and absf(v.global_position.distance_to(head.global_position) - 1.0) < 0.01, "Opens 1 m ahead at eye height")
head.rotate_y(1.0); await process_frame
check(absf(v.global_position.z - (-1.0)) < 0.01, "Does not follow the head while open")
check(_all_layers_are(v, 2), "Help panel only on layer 2")
```

  Rendered tests (both modes): ☰ opens the panel; trigger while open sends no request; grip while open still changes groups; ☰ again closes; the entry hint is visible in the first frame of the first scene instance and not after re-instancing the scene.
- [ ] **Step 2:** Run `test_help_panel.gd` headless. Expected: FAIL.
- [ ] **Step 3:** Implement both nodes, wire them in both modes.
- [ ] **Step 4:** Run `test_help_panel.gd` and both `test_ui_loop.py` runs. Expected: pass.
- [ ] **Step 5: Commit** `feat(help): two-column help panel on ☰ and a first-entry hint`.

---

### Task 7: Card tabs with a pointer (spec C)

**Files:**
- Modify: `godot/scripts/ui/info_card.gd` (tabs), `ui_preview.gd`, `camera_probe.gd` (trigger routing, remove `SeeSawMenuButton.attach`); `godot/scripts/ui/menu_button.gd` keeps only `add_desktop_buttons` (delete `attach` and its touch code if no caller remains)
- Test: `godot/scripts/ui/test_card_tabs.gd` (new, headless), rendered checks

**Interfaces:**
- `SeeSawInfoCard`:
  - `func set_tabs(names: Array[String]) -> void` — `["Rooms", "Menu"]` virtual, `["Menu"]` real; small rounded tabs on the top edge, right end, children of the card, `layers = 2`
  - `func tab_at(origin: Vector3, direction: Vector3) -> String` — tab name hit by the ray in the card's current transform, `""` if none
  - `func set_hovered_tab(name: String) -> void` — accent outline on that tab
  - `signal tab_pressed(name: String)`
- Modes, each frame (headset only): ray from the right controller's aim pose; if `tab_at` hits, show a pointer line (thin `MeshInstance3D` cylinder, layer 2) from the controller to the hit point and hover the tab; else hide it. Right trigger: if a tab is hovered → `tab_pressed` and haptic pulse, no probe; else probe. `"Rooms"` → `SeeSawLauncher.open(get_tree(), "rooms")`; `"Menu"` → `SeeSawLauncher.open(get_tree())`. Left ☰ never navigates. Desktop window buttons and keys unchanged.

- [ ] **Step 1: Write the failing tests** in `test_card_tabs.gd`: card at a known transform with `set_tabs(["Rooms", "Menu"])`; a ray from 1 m in front aimed at each tab's global position returns its name; a ray at the card centre returns `""`; after rotating the card's parent 30° and re-aiming at the new tab position, `tab_at` still hits (`"tab hit follows the card"`); tabs' global AABBs do not overlap the card body's AABB. Rendered: with a stub "pointed at Menu" state, the trigger emits `tab_pressed("Menu")` and sends no probe request.
- [ ] **Step 2:** Run headless. Expected: FAIL.
- [ ] **Step 3:** Implement; update `docs/camera-probe.md`'s navigation paragraph to the new controls.
- [ ] **Step 4:** Run `test_card_tabs.gd`, `test_launcher.gd`, both `test_ui_loop.py` runs. Expected: pass.
- [ ] **Step 5: Commit** `feat(card): Rooms and Menu tabs on the card, picked with the right controller`.

---

### Task 8: Paint range, lens label pill, nearly clear lens (spec F, G)

**Files:**
- Modify: `camera_probe.gd` (`set_strength`, `WINDOW_SHADER` agree tint), `comparison_lens.gd` (label pill + billboard), `godot/shaders/seesaw_overlay.gdshader` (agree tint)
- Test: `test_comparison_lens.gd`, `test_camera_probe.gd`, `godot/scripts/overlay/test_lens.gd`

**Interfaces:**
- `camera_probe.set_strength(value)` clamps to `[0.1, 1.0]`; value stored in `SeeSawSession.paint_strength`.
- Virtual lens label: child pill mesh behind the Label3D (info-card shader, dark), `billboard = BaseMaterial3D.BILLBOARD_FIXED_Y` on both, so it stays upright and faces the user.
- Shaders: new uniform `uniform float agree_tint : hint_range(0.0, 0.5) = 0.10;` — in disagreement mode, where A and B agree inside the lens, output `vec4(vec3(1.0), agree_tint)` instead of nothing. Same in `WINDOW_SHADER`.

- [ ] **Step 1: Write the failing tests:** `set_strength(0.0)` → `paint_strength == 0.1`; `set_strength(1.5)` → `1.0`; label pill exists, is on layer 2 and its material billboard mode is fixed-Y; `test_lens.gd` (rendered): in disagreement mode with identical A and B layers, a pixel inside the lens differs from the same pixel with the lens off by a small positive amount (tint present, not fully clear, not B's color).
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `test_comparison_lens.gd`, `test_lens.gd`, `test_ui_loop.py --test camera`. Expected: pass.
- [ ] **Step 5: Commit** `feat(lens): upright label on a pill, faint tint for agreement, paint 10–100 %`.

---

### Task 9: Smooth group edges and last-probe outline (spec I)

**Files:**
- Modify: `godot/shaders/seesaw_overlay.gdshader`, `camera_probe.gd` (real-world group textures: linear filtering)
- Test: `godot/scripts/overlay/test_overlay.gd`

**Interfaces:**
- Shader: `vec4 group_color_smooth(sampler2D labels, vec2 uv, float attention[8], …)` — reads the 4 texels around `uv` with `texelFetch` (labels stay `filter_nearest`), colors each, blends bilinearly; `read_group` (nearest) still decides aim highlight and disagreement.
- Outline: `uniform float outline_alpha : hint_range(0.0, 1.0) = 0.35; uniform float outline_width = 0.006;` — on layer A only, where the existing `edge` distance (`min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y))`) is below `outline_width`, mix toward white by `outline_alpha`.

- [ ] **Step 1: Write the failing checks** in `test_overlay.gd`: on the rendered test scene with a two-group label map, sample the pixel on the boundary: its color is strictly between the two palette colors (not equal to either); sample just inside the capture edge: brighter than a pixel 5 % further in (outline present).
- [ ] **Step 2:** Run `$GODOT --path godot --script res://scripts/overlay/test_overlay.gd`. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `test_overlay.gd`, `test_lens.gd`, `test_ui_loop.py`. Expected: pass.
- [ ] **Step 5: Commit** `feat(overlay): smooth group edges and an outline of the last probe's view`.

---

### Task 10: Sidecar JPEG and full warm-up (spec J)

**Files:**
- Modify: `sidecar/contract.py` (`_decode_image`), `sidecar/models/dinov2.py` (`warm_up`), `docs/api.md`
- Test: `sidecar/tests/test_contract.py`, `sidecar/tests/test_dinov2.py` (or `test_backend_matching.py` where the backend is built with fake encoders)

**Interfaces:**
- `_decode_image` accepts `image.format in ("PNG", "JPEG")`; error text `"image must be a PNG or JPEG, got …"`; "readable PNG" messages become "readable image". Size and mode checks unchanged.
- `RealBackend.warm_up()` runs `self.handle(ProbeRequest(... models=[model_id], groups="auto", image=<seeded noise 224×224×3>, session_id="warm-up", match_against={}, reset_history=True ...), "valid")` once per model, then `self.history.reset("warm-up")`. Keep the log line.

- [ ] **Step 1: Write the failing tests:**

```python
def test_jpeg_accepted():
    buf = io.BytesIO(); Image.new("RGB", (224, 224), (10, 20, 30)).save(buf, "JPEG", quality=95)
    req = parse_request(buf.getvalue(), json.dumps(valid_meta()))
    assert req.image.shape == (224, 224, 3)

def test_gif_rejected():
    buf = io.BytesIO(); Image.new("RGB", (224, 224)).save(buf, "GIF")
    with pytest.raises(ContractError, match="PNG or JPEG"):
        parse_request(buf.getvalue(), json.dumps(valid_meta()))

def test_warm_up_runs_auto_path(fake_backend):
    calls = []
    fake_backend.handle = lambda req, scenario: calls.append(req.groups) or {}
    fake_backend.warm_up()
    assert calls == ["auto", "auto"]
```

  (`valid_meta` / `fake_backend`: use the helpers already in `sidecar/tests/helpers.py`; add a fixture if missing.)
- [ ] **Step 2:** `cd sidecar && pytest -q tests/test_contract.py tests/test_dinov2.py`. Expected: new tests FAIL.
- [ ] **Step 3:** Implement; add the JPEG option to `docs/api.md` (request section: `image` may be `image/png` or `image/jpeg`, 224×224).
- [ ] **Step 4:** `cd sidecar && pytest -q`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(sidecar): accept JPEG uploads, warm up the full auto-groups path`.

---

### Task 11: Client timings and upload format (spec J)

**Files:**
- Modify: `godot/scripts/network/probe_client.gd`, `godot/scripts/xr/capture_rig.gd` + `capture_snapshot.gd` (keep the 224×224 `Image`), `ui_preview.gd`, `camera_probe.gd`
- Test: `godot/scripts/network/test_probe_client.gd` (via `tools/test_g2.py`)

**Interfaces:**
- `CaptureSnapshot.rgb: Image` added (224×224 RGB8); `rgb_png` stays for existing callers.
- `ProbeClient`:
  - `@export_enum("png", "jpeg") var upload_format := "png"`; `var jpeg_quality := 0.95`
  - `func submit_image(rgb: Image, capture_context: Dictionary, models: Array[String], mock_scenario := "") -> String` — checks size/format on the `Image` (no PNG decode), encodes per `upload_format`, then follows `submit`'s path; `submit(rgb_png, …)` stays and shares the code (it decodes only to check, as today).
  - Each validated response prints one line: `seesaw probe=<id> format=<png|jpeg> request_bytes=<n> response_bytes=<n> encode_ms=<x> client_ms=<x> server_ms=<x>`.
- Modes call `submit_image`; the format comes from `user://seesaw_backend.txt` line 3 if present (`png`/`jpeg`), else `"png"` until Task 13 decides. `tools/quest.sh backend` gains an optional third argument for it.

- [ ] **Step 1: Write the failing checks** in `test_probe_client.gd`: `upload_format = "jpeg"` → the mock receives a body whose image part has `Content-Type: image/jpeg` and starts with `FF D8`; `submit_image` with a 100×100 image returns `""`; the log line is printed with all six fields (capture `print` via a custom `Logger` or by checking the returned timing dictionary `client.last_timing` — add `var last_timing: Dictionary` holding the same fields, and test that).
- [ ] **Step 2:** `python tools/test_g2.py --godot $GODOT`. Expected: new checks FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `test_g2.py`, both `test_ui_loop.py` runs. Expected: pass.
- [ ] **Step 5: Commit** `feat(client): per-probe timing log, optional JPEG upload`.

---

### Task 12: Godot log on the headset (spec K)

**Files:** Modify `godot/project.godot`, `tools/quest.sh`, `docs/testing.md` (one line).

- [ ] **Step 1:** In `project.godot` `[debug]`: `file_logging/enable_file_logging=true` (the mobile default is off).
- [ ] **Step 2:** `tools/quest.sh pull-logs [dir]`: `"$ADB" exec-out run-as $PACKAGE sh -c 'cat files/logs/godot.log'` into `${dir:-reports/logs}/godot-<date>.log`, and the older rotated files the same way; add it to the usage line.
- [ ] **Step 3:** Verify on the headset in Task 14 (log file exists and contains `seesaw probe=` lines).
- [ ] **Step 4: Commit** `chore(quest): keep the Godot log on the headset, pull-logs command`.

---

### Task 13: Start menu and room picker (spec L, E wording)

**Files:**
- Modify: `godot/scripts/ui/launcher.gd` (visuals, copy), optionally extract `godot/scripts/ui/round_card.gd` if both the launcher and the card need the same rounded-quad builder
- Test: `godot/scripts/ui/test_launcher.gd`

**Interfaces:**
- Cards: rounded quads with the info-card shader, dark fill; hover = accent outline (dark purple, one constant `COLOR_ACCENT`) plus a 1 cm move toward the user, eased with a tween (0.15 s); `card_at`, `select`, `choose_room`, pages and keys unchanged.
- Copy: title `"SeeSaw"` (56), subtitle `"See how vision transformers group a scene"` (26), card titles 40, body 26. Real-world card body: `"Probe what the Quest camera sees: groups painted on a window over the camera view, comparison lens"`. US spelling ("colors", "recenters").
- Backend pill under the subtitle: dot + `"Backend ready · cuda · DINO v1, DINOv2"`; on failure red dot + `SeeSawBackendCheck.failure_message(...)`.
- Room picker: 2 × 2 cards with rounded previews, name and one line each; `"Back"` as a small pill top-left; hint line at the bottom.
- Spacing on a 2 cm grid. The launcher has no capture camera, so its nodes keep their current layers.

- [ ] **Step 1: Write the failing checks** in `test_launcher.gd`: subtitle text equals the copy above; the real-world card body contains `"window over the camera view"`; no UI string in the launcher contains `"colour"` or `"recentre"`; hovering card 0 sets its outline visible and leaves its fill color unchanged; after `remember_health`, the pill text starts with `"Backend ready"`.
- [ ] **Step 2:** Run `test_launcher.gd` headless. Expected: FAIL.
- [ ] **Step 3:** Implement. Then run the unslop checklist by eye on a desktop screenshot of both pages (spacing grid, one accent, no glow).
- [ ] **Step 4:** Run `test_launcher.gd`; take desktop screenshots of home and room picker into `docs/evidence/y5/` (`SEESAW_SHOTS`). Expected: pass, screenshots saved.
- [ ] **Step 5: Commit** `feat(launcher): refined dark cards with a purple accent, honest real-world copy`.

---

### Task 14: Report correction, docs, full verification (spec M, Verification)

**Files:** Modify `reports/2026-12-11-quest-session-review.md`, `docs/camera-probe.md` (controls table = spec's "Controls after the change"), `docs/testing.md` (new tests listed).

- [ ] **Step 1:** In the report, remove finding 10 ("card rolls with the head") and improvement 9; add one line under the Gemini note that the card follows yaw only.
- [ ] **Step 2:** Run every test: three headless UI tests plus `test_session`, `test_backend_check`, `test_help_panel`, `test_card_tabs`; `test_ui_loop.py` both modes; `test_overlay.gd`, `test_lens.gd`; `test_g2.py`; `cd sidecar && pytest -q`. Expected: all exit 0.
- [ ] **Step 3:** Desktop run of both modes; screenshots of help panel and card with tabs.
- [ ] **Step 4:** Headset run with jessica (sidecar rsynced first, restarted so the new warm-up runs): visit the 4 rooms and the real world; check no backend error on entry, lens off on entry in both modes, help/hint/tabs work; probe one still view 5× with `png` and 5× with `jpeg` (switch with `tools/quest.sh backend usb <fallback> jpeg`), pull logs, compare `client_ms` medians and the agreement on the still view.
- [ ] **Step 5:** Set the default `upload_format` per spec J's rule (faster one, unless JPEG changes the groups noticeably); record the numbers in the PR description. Keep-alive only if `client_ms − server_ms − encode_ms` shows > 10 ms of connection setup (then it is a follow-up, not this branch).
- [ ] **Step 6: Commit** `docs: controls, tests and report correction`; ask the user before pushing or opening the PR (reviewers: Yernur, Biswarup).
