# B1/B2: demo scene, overlay, capture depth and comparison lens

Owner: Biswarup. Binding plan: [v2, 25 November 2026](plan/SeeSaw_Implementation_Plan_v2.pdf), pages 4–6, 8–10. Acceptance IDs: A5, A6 (B1) and the rendering part of A8 (B2). Nothing from the earlier demo branches is reused.

This is a first, desktop-tested increment. It is **not** lab-PC or Quest 3S acceptance: see [Evidence](#evidence).

## Try it in Godot (no headset, no sidecar)

Open `godot/project.godot` in Godot 4.7.2, open `scenes/DemoWorldViewer.tscn` and press **F6** (Run Current Scene). WASD moves, hold the right mouse button to look, click or Space captures, **L** toggles the comparison lens, **R** resets the overlay, **N** switches to the next scene ([below](#scenes)). A capture paints the room using the contract fixtures; the colored groups are a fixed picture, not an analysis of the room. In a headset (lab PC, Quest 3S over Link) start it with `godot --path godot res://scenes/DemoWorldViewer.tscn --xr-mode on`: right trigger captures, the left controller holds the lens disc and the left trigger toggles it. This VR path is unverified on hardware. `DemoWorld.tscn` alone has no camera by design: it is a child scene for `MainXR`.

## What is here

| File | Purpose |
| --- | --- |
| `godot/scenes/DemoWorld.tscn`, `scripts/overlay/demo_world.gd` | The environment. `scenario` selects the primitive test room (default) or one of the three prop scenes below. Child nodes `Overlay` and `CaptureDepth`. |
| `scripts/overlay/scene_builder.gd`, `scene_props.gd` | The three evaluation scenes and the loader that places real CC0 props with collision on the real mesh. |
| `tools/fetch_props.py` | Downloads the props (Poly Haven, CC0) into `godot/assets/props/` (they are also committed). |
| `godot/scripts/overlay/capture_depth_provider.gd` (`SeeSawCaptureDepth`) | Same-frame capture depth, the interface Gloria documented in [g1-capture.md](g1-capture.md). |
| `godot/scripts/overlay/overlay_controller.gd` (`SeeSawOverlay`) | Applies a response to the surfaces, aimed-group highlight, reset. |
| `godot/shaders/seesaw_overlay.gdshader` | The overlay (`material_overlay`). |
| `godot/shaders/capture_depth.gdshader` | Packs linear depth into an 8-bit image. |
| `godot/scenes/DemoWorldViewer.tscn`, `scripts/overlay/demo_viewer.gd` | Desktop viewer described above (not part of the release assembly). |
| `godot/scripts/overlay/test_*.gd` | Rendered tests, see [Tests](#tests). |

## Scenes

The plan asks for scenes like the paper's Fig. 1 (a modern living room, a saloon, a street). The paper's scenes are CC-BY Sketchfab models that need a login to download, so the project has three scenes of its own in the same three settings, furnished with real, textured CC0 3D models from [Poly Haven](https://polyhaven.com/models) (CC0: no attribution required; authors are listed in `godot/assets/props/CREDITS.md`). Their results are comparable in kind to Fig. 1, not identical to it.

| Scenario | Setting | Surfaces | Triangles | Free-standing occluders (for A6) |
| --- | --- | --- | --- | --- |
| `test_room` | Primitive room: pillar, partition, table, shelf; exact geometry for the tests | 46 | 10 k | pillar, partition |
| `living_room` | Sofas, armchairs, coffee table, media wall, shelf, plants, lamps, pictures | 36 | 162 k | shelf divider, sofa, chairs |
| `saloon` | Bar with stools and stock, barrels, card and round tables with chairs, chandeliers | 49 | 201 k | roof posts, bar, tables |
| `street` | Brick alley: road barriers, shutters, pipes, hydrant, payphone, trash cans, lamp post, neon signs, open sky | 73 | 360 k | road barriers, lamp post, hydrant |

- **The props are committed** (about 115 MB at 1k textures), so the rooms are furnished right after cloning and in every APK. `python tools/fetch_props.py` downloads them again (`--resolution 2k` for sharper textures, `--dry-run` prints the size); then open the project once in the editor (or run `godot --headless --path godot --import`) so Godot imports them. Without the props a scene still builds, with the missing ones listed in a warning and in `DemoWorld.missing_props`.
- **Choose a scene**: `scenario` on `DemoWorld`, `demo.set_scenario("saloon")` at run time (clears the overlay), the environment variable `SEESAW_SCENE=saloon` (only while `scenario` is left at its default, so tests that ask for a scene by name are never overridden), or **N** in the viewer. Each scene has a `start_position` and `start_yaw_deg` for the viewer or the assembly to use.
- **Add another scene** (for example a CC-BY Sketchfab model of the paper): put its meshes under `demo.geometry`, add collision, and call `demo.overlay.register_surfaces(node)`. Alpha-tested leaves are painted and depth-tested as opaque surfaces (the depth pass is opaque); glass is a surface too.
- Glass-like props (picture glass, lantern glass) are blended in the base render but opaque in the depth pass. They hold the overlay like any surface.

## Wiring (for G3 assembly)

DemoWorld goes into `MainXR/WorldSlot`; set `MainXR.calibration_enabled = false` before it enters the tree.

```gdscript
var demo: SeeSawDemoWorld = preload("res://scenes/DemoWorld.tscn").instantiate()
$WorldSlot.add_child(demo)
demo.attach_capture_rig($CaptureRig)   # rig.depth_provider = demo.depth_provider
demo.attach_aim_source(self)           # MainXR.aim_updated(hit) -> overlay.set_aim_hit(hit)
```

When the probe client delivers a result, apply it and acknowledge with the outcome:

```gdscript
func _on_result(probe_id: String, response: Dictionary, context: Dictionary) -> void:
    var reason := demo.overlay.apply_response(response, context)   # "" = applied
    client.acknowledge(probe_id, reason.is_empty())                # history advances only if applied
```

`context` is the capture context the client saved with the request (`view`, `projection`, `depth`, `depth_available`, `capture_id`). The overlay never reads the live camera, so a late result still lands on the surfaces that were seen at capture time. A refused response changes nothing: the previous overlay stays and `reason` says why (no depth map, label outside 0..7, wrong attention shape, no matching model, …).

Two models and the lens (B2). Model A is shown everywhere except inside the lens, model B inside it:

```gdscript
demo.overlay.set_model_ids("dino_vits16", "dinov2_vits14")   # A = DINO v1, B = DINOv2 (team decision, 2 Dec)
# every frame while the lens disc is held (Yernur: centre in world space, plane normal; the sign does not matter):
demo.overlay.set_lens(disc.global_position, disc.global_basis.z, radius, lens_on)
# lens switched off: demo.overlay.clear(SeeSawOverlay.SLOT_B) so an old B result cannot reappear
```

A paired response (A and B in one `results`) is applied atomically: if either map is invalid nothing changes. A response containing a model that has no slot is refused as a whole, so the client never acknowledges a result that is not on screen. Each slot keeps its own saved capture, so a B result from an earlier probe than A's still lands on the surfaces it was taken from. Without a B result the inside of the lens is left unpainted, never filled with A.

Other API: `reset()` on a scene or session reset, `layer_info(slot)` for the HUD (probe, model), signals `layer_applied`, `layer_cleared`, `aim_group_changed`, and `register_surfaces(root)` to paint and depth-mirror any imported meshes (for example the paper's CC-BY Sketchfab scene; attribution goes in the README).

Only `MeshInstance3D` surfaces take part (not CSG, GridMap, MultiMesh or particles), and they must be drawn on render layer 1.

## Depth provider

`begin_capture(camera, probe_id)` runs before the RGB render, `finish_capture(probe_id)` after that frame's draw. The result is `{probe_id, image}`, with `image` 224 × 224 `FORMAT_RF`, top-left origin, positive linear camera-space −Z in metres, far plane for pixels that hit nothing. On failure `image` is `null` with an `error` text; the rig reports it as a failed capture and keeps the previous valid one.

Godot has no global override material, so each registered mesh is mirrored into a private `World3D` and drawn with `capture_depth.gdshader` from a camera that copies the capture camera. Mirrors are re-synced at `begin_capture`, so moving objects are captured where they were at that moment.

Encoding: the shader quantizes `distance / far` to 21 bits and spreads it over the three bytes of an 8-bit image, **using only byte values 128–255**. Reasons, both measured:

- A float render target is not available everywhere; an 8-bit viewport is.
- The Compatibility renderer's output stage is exact for the upper half of each byte but distorts dark values (levels 1–7 read back as 0, 12 as 6, …). Forward+ applies a linear → sRGB conversion instead.

21 bits over a 100 m far plane is 0.05 mm. At startup the provider renders a flat wall at four distances and picks the correct encoding itself; on this laptop Compatibility picked "plain" and Forward+ picked "sRGB pre-converted". If neither is exact, `calibrated` stays false and captures with depth are refused with a clear message (no silent wrong depth). Frame-time cost is one extra 224 × 224 render and a 50 k-pixel decode in GDScript.

## Overlay shader

For each fragment: world position → **saved** capture view/projection → reject outside the frustum (feathered edge) → reject if the capture camera could not see it (capture depth map, constant bias 2 cm plus a bias scaled by texel size and surface incidence) → group 0–7 from the 6 × 6 label texels around the point, each weighted with a Gaussian (σ 0.9 texel) and the largest share painted: a crisp fill whose borders are straight or smoothly curved instead of texel stairs (slivers one texel wide disappear) → palette color × attention brightness, aimed group highlighted → a thin dark line on group borders (`line_px`, 2 screen pixels at any distance). The sampling and lines live in `shaders/seesaw_groups.gdshaderinc`, shared with the real world's result window.

- **Conventions.** Image and label map have a top-left origin, x right, y down. `uv = (ndc.x · 0.5 + 0.5, 0.5 − ndc.y · 0.5)`, the same as `CaptureSnapshot.world_to_uv`. No texture flip is needed in Godot; this is verified against the asymmetric `one_model_valid.json` fixture (group 0 lands top-left) in `test_demo_world.gd`.
- **Label texture.** 8-bit, nearest filtering, value × 255 rounded is the group.
- **The model never sees the overlay.** The overlay is drawn only for cameras that include render layer 20; capture cameras use `cull_mask = 1`. A capture taken with the overlay active is byte-identical to one taken without (tested).
- **Attention.** Brightness = `min_brightness + (1 − min_brightness) × attention_norm` (default minimum 0.30), using the response's `attention_norm`. The per-model normalization rule is the sidecar's (`attention / max`). A gamma of 2.2 is applied on Forward+/Mobile so the brightness looks the same as on Compatibility.
- **Colors.** Eight fixed colors from the Okabe–Ito family (`SeeSawOverlay.PALETTE`), declared with `source_color` so Godot converts them per renderer. They identify unsupervised groups, not object classes.
- **Aimed group.** `set_aim_hit` projects the hit point through the saved capture matrices on the CPU (same frustum and depth test as the shader), reads its label and passes it to the shader. It runs every frame with no new probe; an empty hit clears it. A point outside the capture or hidden from it highlights nothing.
- **Look controls.** `overlay_alpha` (0.62), `min_brightness`, `highlight_mix`, `depth_bias`, `depth_slope_bias` on the `Overlay` node.

## Comparison lens (B2)

The lens is a **world-space disc**, not a screen-space circle. For each fragment the ray from the rendering eye to the fragment is intersected with the lens plane; the fragment is inside the lens when that plane lies between eye and fragment and the crossing point is within `lens_radius` of `lens_center`. The shader runs once per eye with that eye's `CAMERA_POSITION_WORLD`, so the disc is consistent in both eyes, and the depth test still applies, so surfaces in front of the disc are not painted through it. Interface (plan p.4): `set_lens(center, normal, radius, enabled)` plus `set_model_ids(a, b)`; the lens disc visual and controls are Yernur's.

**Disagreement mode** (optional, `set_disagreement(true)`, off by default). When slots A and B hold results of the same capture (`capture_id`), the controller matches each B group to the A group it overlaps most in the two label maps (`align_groups`: greedy one-to-one, largest overlap first) and passes the matching to the shader as `b_to_a`. Inside the lens the shader then paints B only where `b_to_a[B group] != A group`, in the color of the matched A group, and tints the agreeing fragments faintly white (`agree_tint`), so the lens shows where the models disagree. A bright outline (`disagree_px`, 3 screen pixels) runs around each disagreeing part: where crossing an A or a B border switches between agreeing and disagreeing (where both borders coincide, crossing one crosses both). Without a same-capture pair the mode stays off in the shader and the lens shows B as usual. `alignment()` returns `{ready, b_to_a, agreement}` (agreement = share of label-map pixels in matching groups) for the lens label. Outside the lens nothing changes.

## Known limits

- Capture-depth rejection works at the 224 × 224 resolution of the capture: silhouettes of occluders are blocky at one texel.
- Meshes with back-face-only visibility are neither painted nor in the depth map (both use back-face culling, like the default material).
- The sRGB self-test and brightness gamma assume `gl_compatibility`, `forward_plus` or `mobile`; Quest and lab-PC behaviour is unverified.

## Tests

All rendered tests need a real display and GPU (not `--headless`), from the repository root. They exit non-zero on failure.

```text
godot --path godot --script res://scripts/overlay/test_depth.gd
godot --path godot --script res://scripts/overlay/test_overlay.gd
godot --path godot --script res://scripts/overlay/test_demo_world.gd
godot --path godot --script res://scripts/overlay/test_lens.gd
godot --path godot --script res://scripts/overlay/test_scenes.gd     # needs the props, see Scenes
godot --path godot --script res://scripts/overlay/bench_scenes.gd    # frame times, not a pass/fail test
```

The client-loop test starts the mock sidecar itself (Python environment with `sidecar/requirements.txt`):

```text
python tools/test_overlay_loop.py --godot <godot executable> [--rendering-method forward_plus]
```

Add `--rendering-method forward_plus` to test the other renderer, and set `SEESAW_EVIDENCE_DIR=<folder>` to save the rendered images.

| Test | What it proves |
| --- | --- |
| `test_depth.gd` | Depth equals physics ray casts to < 5 mm on ≥ 800 pixels (measured 0.13 mm); background is the far plane; mirrors follow moved objects; wrong probe IDs are refused; layer masks are respected. |
| `test_overlay.gd` | Same-view pixels show the labelled palette color (top-left origin, 4 distinct corners); group borders carry a thin dark line 1–4 pixels wide with no blended band, both at 1:1 and 6× magnified; a border that steps every 3 texels renders as a straight line (under 1 px off, 6× magnified); attention order and level; aimed group changes only its own group; the capture camera does not see the overlay; four moved viewpoints (sideways step, step left, turn, far side) agree with an independent ray-cast oracle for "must paint" and "must stay clean" (A6); bad responses are refused without changing the overlay; reset clears. |
| `test_lens.gd` | B2: per eye (left, right, an oblique view, a view from the side) every decided pixel agrees with an independent ray-cast oracle for lens membership and for each model's own capture visibility (0 wrong of ~9,000 per view, both renderers); the two eyes see the disc shifted (207 pixels differ); disabled lens and missing B behave as specified; paired responses are atomic; aim reports each model's own group; disagreement mode: the matching of a known pair of maps (one-to-one, agreement share), no alignment across different captures, and inside the lens only the differing region painted in the matched A color while agreeing regions show the faint tint and A outside is unchanged; a bright outline 2–5 pixels wide on both edges of the differing region, none inside the agreeing part or where A and B change group at the same place. |
| `test_client_loop.gd` via `tools/test_overlay_loop.py` | Whole client path against the mock sidecar: real-depth capture → Gloria's `ProbeClient` over HTTP → `apply_response` → acknowledge; the capture binds to its own probe even after the head moved; a paired A+B probe fills both slots and advances history for both; an HTTP 500 keeps the previous overlay and allows a retry; a response the overlay refuses does not advance the matching history. Mock output proves the plumbing only, never A3. |
| `test_scenes.gd` | B3: for each prop scene (living room, saloon, street) all props load, depth is captured, 99.9 % of the capture's own view shows the label colors, and after five moves and turns every decided pixel agrees with the ray-cast oracle within 3 % (measured: 0.0–0.6 % wrong, on real furniture); a paired response and the lens work; switching scene clears the overlay. |
| `test_demo_world.gd` | Gloria's real `MainXR` + `CaptureRig` with DemoWorld in `WorldSlot`: a real capture gets real depth (centre 6.000 m), RGB is unchanged by the overlay, the asymmetric fixture lands top-left on the room's surfaces. |

## Evidence

| Item | Value |
| --- | --- |
| Machine | Windows 11 laptop, NVIDIA GeForce GTX 1650, driver 581.83 |
| Godot | 4.7.2.stable.official.ed1daf0bf |
| Renderers | Compatibility (OpenGL 3.3) and Forward+ (Vulkan 1.4): both pass all the tests, including `test_scenes.gd` (on this 7.5 GB laptop Forward+ occasionally runs out of RAM compiling shaders for the street scene; a second run passes) |
| Frame time with the overlay painted (`bench_scenes.gd`, Compatibility, one mono 1152 × 648 view, no vsync) | test room 1.5 ms avg (10 k triangles), living room 1.8 ms (162 k), saloon 2.2 ms (201 k), street 2.0 ms (360 k); 99th percentile ≤ 6 ms. A headset renders two eyes at higher resolution, so only the lab PC's numbers count for A10. |
| Not done | Lab PC (RTX 4000 Ada), Quest 3S, headset stereo (the per-eye test renders two eye poses on a desktop viewport), real sidecar loop through the overlay with model B |

Images from the desktop run (Compatibility renderer), in [evidence/b1-b2/](evidence/b1-b2/): `demo_world_plain.png` (the room), `demo_world_default_look.png` (the asymmetric fixture applied at the capture viewpoint, with its real attention values), `demo_world_default_look_sideways.png` (after stepping sideways: the brick wall behind the pillar and the floor strip behind it stay unpainted, because the capture camera could not see them), `demo_world_after_sideways_step.png` (the same view with uniform attention), and `demo_world_lens.png` (B2: the paired fixture, model A outside and a mirrored stand-in for model B inside the lens).

The three prop scenes, painted after a capture and after a sideways step, and with the lens (the paired fixture: model A outside, a stand-in for model B inside), are in [evidence/b3/](evidence/b3/): `<scene>_plain.png`, `<scene>_painted.png`, `<scene>_painted_after_step.png`, `<scene>_lens.png`. The label maps are the fixed fixture pictures, not an analysis of these rooms.

## Model B

Model B is a candidate, not yet final: DINO v1 ViT-S/16, `dino_vits16` (see [sidecar/README.md](../sidecar/README.md), model B comparison). The overlay does not depend on the model: it takes any 224 × 224 label map with eight groups and eight attention values for each of two model IDs, so nothing changes in the rendering if the choice changes. The IDs are set with `overlay.set_model_ids("dinov2_vits14", "dino_vits16")` (Yernur's `ComparisonLens.attach` does this). The viewer in this repository answers from fixtures that name the stand-in `mock_model_b`.

Those items are the remaining gates for A5/A6 sign-off and belong to the integration sessions (plan p.8–9).
