# Quest review fixes: design

Date: 11 Dec 2026. Source: [reports/2026-12-11-quest-session-review.md](../../../reports/2026-12-11-quest-session-review.md) (the 6:24 headset session plus the sidecar log). Status: approved 11 Dec 2026.

## Why

The headset session showed the app working end to end, but with logic slips that make it confusing to use: a false "backend not reachable" on every room entry, a card title that disagrees with the settings, two unlabelled times, help that resets in every mode, navigation buttons covering the card, and model B running in the real world even when its lens is off. The goal is an app a first-time user can operate without someone explaining the buttons, with the same behaviour in both modes wherever that makes sense, and less server time per probe.

## Goals

- Fix every logic problem and logic inconsistency in the review.
- Model B runs only while the lens is on, in both modes. The lens starts off, in both modes, every time a mode opens.
- One help panel, opened with the left ☰ button, readable at a glance: left and right controller side by side, related controls grouped.
- A first-entry hint that points to help, and a permanent "☰ Help" mention on the card.
- Navigation that never covers the card.
- The extras chosen on 11 Dec: smooth group edges, faster round trip, full sidecar warm-up, outline of the last probe's view, paint never fully off, lens labels in the real world, a faint tint for a nearly clear lens, settings kept between rooms, the Godot log saved on the headset.
- A more polished start menu and room picker ("refined dark cards", "purple colored cards").

## Non-goals

- Painting real surfaces in the real world (room mesh, "stage 2"). The flat window stays.
- Making the real world and the virtual room identical where the current difference is better: the real world keeps A (show/hide result), B (pinned/follows head), right stick paint and camera image; the virtual room keeps walking on the right stick.
- Hold-to-probe, fading the live frame behind a pinned result, the Saloon dark-oval investigation (not chosen this round).
- Changing what model A or B is, or the sidecar's grouping.

## Anti-goals (would count as failure even if it works)

- Model B running while the lens is off, anywhere.
- The help panel or any new UI drawn into the capture image (everything new stays on render layer 2).
- A trigger press that both probes and presses a button.
- An error shown while the backend is in fact reachable.

## Decisions taken (11 Dec)

| Question | Choice |
| --- | --- |
| Help button | Left ☰ menu button, both modes |
| Where "Rooms" / "Menu" live | On the card's top edge |
| Lens turned on with no B result | Fetch B for the picture already on screen |
| Extras | All four offered first; then paint never fully off, real-world lens labels, nearly clear lens tint, keep settings between rooms, save the Godot log |
| Menu look | Refined dark cards |

## Approaches considered

**Help button.** (1) Left ☰: the button people expect to open a menu; today it navigates back, which moves to the card. (2) Left grip: the only button free in both modes, but squeezing for help is hard to guess. (3) Left stick click: today's help, easy to hit by accident while resizing the lens with the same stick. Chosen: ☰.

**Navigation.** (1) Inside the help panel: nothing floats, but going back takes two presses. (2) On the card's top edge: always visible, fixed to the card so it cannot drift over it, selected by pointing. (3) Smaller wrist buttons shown palm-up. Chosen: card top edge.

**Lens turned on with no B.** (1) Fetch B for the current picture: one B-only request (about 45 ms on the server) for the image already painted, so A and B come from the same capture and disagreement mode works at once. (2) Wait for the next probe with a prompt. Chosen: (1).

**Faster round trip.** (1) Switch to JPEG and keep-alive straight away. (2) Measure first, then apply what the numbers support. Chosen (my call): (2), because the review only knows the 107–383 ms total outside the server, not how it splits between Quest readback/encode, upload size and connection setup. JPEG is very likely worth it (a 224×224 PNG is roughly 4× the size of a quality-95 JPEG on a slow tunnel); keep-alive only if connection setup shows up in the numbers.

## Design

### A. Model B and the lens (both modes)

- Real world: `lens_enabled` starts false (today true, `camera_probe.gd:162`), and `probe()` requests `[A]` with the lens off and `[A, B]` with it on, like `SeeSawComparisonLens.requested_models()`.
- Keep B while it belongs to the capture on screen. Turning the lens off hides B but keeps it; turning it back on shows it at once if it is from the same capture as A. A new A-only result clears B (it would be from an older capture). This replaces today's "clear B on lens off" in `comparison_lens.gd:set_enabled`, which exists only to stop a stale B reappearing; the capture check does that job.
- Lens turned on with A on screen and no matching B: the client sends the last capture again with models `[B]`, the same capture context (virtual room: same `capture_id`, view, projection and depth, so the overlay installs B at the same pose and alignment is ready; real world: `last_input`), and the `groups` value that capture used. While it runs, the card hint reads "Filling the lens with DINOv2…"; the title does not switch to "Looking". If a probe is already in flight, the fill runs after it lands. The real world's `_on_result` must accept a B-only response for this case instead of reporting "no dino_vits16 result".
- The lens label line "(no B result yet: probe to fill)" goes; with no capture at all yet, the lens label says "Probe first, then the lens shows DINOv2".

### B. Help, hints and details

**Help panel (left ☰, both modes).** A dark rounded panel (the card's shader) about 0.95 × 0.6 m, 1.0 m in front of the eyes at eye height, level, placed when opened (it does not follow the head while open). ☰ opens and closes it; a "☰ Close" line sits at its bottom. While it is open, the right trigger does not probe. Layout, two columns with the controller drawn as a header on each:

```text
                     Help                                   ☰ close
  LEFT CONTROLLER                       RIGHT CONTROLLER
  Comparison lens                       Probe
    Trigger      lens on / off            Trigger     probe what you look at
    X            pin / pick up            Grip        number of groups (auto, 2–8)
    Y            only where models differ
    Stick ←→     lens size              Virtual room          | Real world
    Stick ↑↓     lens distance (virtual)  Stick      walk     |  A          show / hide result
  Panels                                                        |  B          pinned / follows you
    Stick click  timings on / off                               |  Stick ↑↓   paint strength
    ☰            this help                                       |  Stick click camera image
                                        Card buttons
                                          Point at Rooms / Menu on the card, trigger
  What you see: each color is one group, brighter = more attention. Inside the lens DINOv2 (B),
  outside DINO v1 (A). DINOv2 runs only while the lens is on.
```

Each mode shows only its own rows (no "Virtual room | Real world" split on screen); the sketch shows both for review. Text: no uppercase tracked labels; the two controller headers use a heavier weight instead.

**First-entry hint.** The first time each mode (virtual room, real world) opens in an app session, a small plate at eye level, about 1 m ahead, says "Press ☰ on the left controller for help". It fades after 5 s, on the first probe, or when ☰ is pressed. Per app session, not saved across launches (my call: demos change user between launches).

**Card.** The settings line always ends with "☰ help" (replaces "stick click: help", which also fixes the lone "help" word wrapping onto its own line).

**Timings ("details").** Today the latency HUD appears only with help on. Help now blocks the view, so the HUD gets its own toggle: left stick click (freed from help), both modes. It moves from the right of the card (often cut off) to directly above the card, left-aligned with it, so it stays inside the view. Off by default.

**Controller labels.** The floating text next to the controllers (`SeeSawInfoCard.add_hints`) is removed: the panel replaces it, and it was what showed through the HUD.

### C. Navigation on the card

- Two small rounded tabs on the card's top edge, right end: "Rooms" and "Menu" in the virtual room, "Menu" alone in the real world. They are children of the card: same depth, same tilt, cannot overlap it.
- Pointing: when the right controller's aim ray hits a tab, a short pointer line appears from the controller and the tab highlights; the right trigger then presses the tab and does not probe. Away from the tabs the trigger probes as before and no line is drawn. Haptic pulse on press, as today.
- The floating `SeeSawMenuButton` above the left controller goes. The card tabs are headset-only; the desktop keeps its window buttons (top right) and keys.
- Left ☰ no longer navigates (it opens help), so it behaves the same in both modes.

### D. Backend check on entry

- The launcher keeps its last `/health` answer and the address that answered (a static, like `SeeSawLauncher.room`). A mode opening within 60 s of that answer uses it at once: the card shows the backend as ready and model B's ID is known. No check runs during scene load.
- A background re-check starts one second after the mode is up, timeout 5 s, primary address first, then the fallback. Its failure is shown only if both fail, and the message names what was tried: "Backend not reachable (cable 127.0.0.1:8765, Wi-Fi 10.5.5.102:8765)". Until then the card says "Backend: checking".
- A trigger press while the backend is unknown no longer disappears (`ui_preview.gd:_on_capture` returns after starting a check): the card says "Checking the backend…", and the probe is sent as soon as the check succeeds (one queued probe, not more).
- The same logic in both modes (today they have separate copies: `ui_preview.gd:_fetch_models`, `camera_probe.gd:_check_backend`); one shared helper.

### E. Card logic

- Pending group count: when the selected count differs from the one the shown result used, the settings line says "groups 5 (next probe)". The title stays the result's ("8 groups found").
- One time: the settings line drops its time; the footer keeps "Last probe 0.27 s · 0.08 s on the server". Both use the client total (submit to validated reply).
- The HUD names models the way the card does: "A · DINO v1 (dino_vits16) · FeatUp".
- Spelling: US English in all UI strings ("colors", "recenters").
- Launcher's real-world line: "Probe what the Quest camera sees: groups painted on a window over the camera view, comparison lens".

### F. Real world

- Paint strength range 10–100 % (A already hides the result; 0 % only looked like a failure). Default stays 60 %.
- Lens labels: "Inside: DINOv2 / Outside: DINO v1", the disagreement line and "pinned", above the lens circle on the result window, on a dark pill, same text as the virtual lens.

### G. Lens labels and a nearly clear lens (both modes)

- Virtual lens label: dark pill behind the text; billboarded so it stays upright and faces the user instead of rolling with the wrist.
- Disagreement mode: where A and B agree, inside the lens, a faint neutral tint (about 10 % white) instead of fully clear, so a 94 % lens does not look empty. Virtual: `seesaw_overlay.gdshader`; real world: `WINDOW_SHADER`.

### H. Settings kept between rooms and modes

A session-wide store (static) keeps: groups, lens radius, lens distance, disagreement mode, real-world paint strength, and which first-entry hints were shown. It does not keep lens on/off (always starts off, see A) or pinned state.

### I. Overlay (virtual room)

- Smooth group edges: the shader reads the four label texels around the sample point, colors each (palette × attention), and blends the colors bilinearly. Group identity for the aim highlight and disagreement stays from the nearest texel. Real world: sample the colored group textures with linear filtering.
- Outline of the last probe's view: a thin, faint line where layer A's capture frustum edge meets surfaces (the shader already computes the distance to the frustum edge for its feather). Layer A only.

### J. Sidecar and round trip

- Warm-up runs the real probe path once per model on a noise image with `groups: "auto"`, FeatUp and matching (today: zeros, fixed K, so the first "auto" probe still pays about 79 ms in clustering).
- Measure first: each probe logs request bytes, response bytes, capture-to-submit (Quest readback, resize, encode), client total and server total, in the Godot log.
- Then: the sidecar accepts JPEG as well as PNG (PNG stays valid, so old clients and tests keep working), and the client gets an upload-format setting (PNG or JPEG quality 95). The headset run measures both; the faster one becomes the default, unless JPEG changes the groups noticeably on the same view (checked by probing one still view in both formats and comparing agreement). The redundant PNG decode in `ProbeClient.submit` (used only to check the size) is replaced by a check on the image before encoding. Keep-alive (one reused connection) only if the measurement shows connection setup costing more than about 10 ms per probe.
- `docs/api.md` documents the JPEG option.

### K. Godot log on the headset

File logging on for Android (`debug/file_logging/enable_file_logging`), and `tools/quest.sh pull-logs` copies `user://logs/` to the Mac. Probe log lines (J) make it useful for the next review.

### L. Start menu and room picker ("refined dark cards")

- Rounded cards with the info card's shader; one accent (dark purple) for hover and focus, shown as a thin outline plus a 1 cm lift, eased, instead of the whole card changing color.
- Type scale: title "SeeSaw" 56, subtitle 26 ("See how vision transformers group a scene"), card titles 40, body 26; spacing on a 2 cm grid.
- Backend status as a small pill under the subtitle: colored dot plus "Backend ready · cuda · DINO v1, DINOv2"; red with the addresses tried when unreachable.
- Room picker: 2 × 2 rounded cards, previews with rounded corners, name and one-line description, "Back" as a small pill at the top left, hint line at the bottom.
- No gradients, glows, emoji or uppercase tracked labels (unslop rules).

### M. Report correction

The review's "card rolls with the head" (finding 10, improvement 9) was wrong: the card follows head yaw only (`info_card.gd:follow`); in the video the head itself was rolled. Remove both from the report.

## Controls after the change

| | Virtual room | Real world |
| --- | --- | --- |
| Left trigger | lens on/off | lens on/off |
| Left X | pin / pick up lens | pin / pick up lens |
| Left Y | only where models differ | only where models differ |
| Left stick ←→ | lens size | lens size |
| Left stick ↑↓ | lens distance | (none) |
| Left stick click | timings on/off | timings on/off |
| Left ☰ | help | help |
| Right trigger | probe; presses a card tab when pointed at it | same |
| Right grip | number of groups | number of groups |
| Right stick | walk | ↑↓ paint strength |
| Right stick click | (none) | camera image |
| Right A | (none) | show / hide result |
| Right B | (none) | pinned / follows you |

## Constraints

- Godot 4.7.2, Compatibility renderer, Quest 3/3S, OpenXR; desktop keeps working (keyboard equivalents: H help, a key for timings, existing keys otherwise).
- Every new visual on render layer 2 (the capture camera's cull mask is 1).
- Files owned by teammates are touched: `info_card.gd`, `ui_preview.gd`, `comparison_lens.gd`, `launcher.gd`, `menu_button.gd`, `latency_hud.gd` (Yernur), `seesaw_overlay.gdshader`, `overlay_controller.gd` (Biswarup). The PR should name them as reviewers.
- Existing headless tests (`godot/scripts/**/test_*.gd`) and `sidecar/tests` must pass, updated where behaviour changes on purpose.

## Verification

- Headless Godot tests, updated and new: lens off by default and requested models in both modes; lens-on fill (B-only request with the same capture context, alignment ready); B kept on lens off and cleared by a new A-only result; pending groups line; one time on the card; health cache and "both failed" message; queued probe while checking; help panel open/close blocks probing; card-tab pointer suppresses probing; paint clamp; settings carried across a scene change; launcher pages and hover.
- `sidecar` pytest: JPEG and PNG accepted; warm-up runs the auto path.
- Desktop run of both modes, screenshots of the menu, room picker, help panel, card with tabs.
- Headset run with jessica: the 4 rooms and the real world, the false error gone, round-trip numbers before and after JPEG from the new log lines.

## Left to the builder

- Exact sizes, colors and font sizes within the rules above; the pill and tab shapes.
- How the shared backend-check helper and the session store are structured.
- Whether keep-alive goes in (by the measurement rule in J).
- Desktop key for timings (suggest T).
