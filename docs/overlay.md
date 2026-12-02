# B1: demo scene, overlay and capture depth

Owner: Biswarup. Binding plan: [v2, 25 November 2026](plan/SeeSaw_Implementation_Plan_v2.pdf), pages 4–6, 8–10. Acceptance IDs: A5, A6 (B1); the dual-model part is B2 (A8 rendering). Nothing from the earlier demo branches is reused.

This is a first, desktop-tested increment. It is **not** lab-PC or Quest 3S acceptance: see [Evidence](#evidence).

## What is here

| File | Purpose |
| --- | --- |
| `godot/scenes/DemoWorld.tscn`, `scripts/overlay/demo_world.gd` | Furnished test room built from primitives and procedural textures (no third-party assets). Child nodes `Overlay` and `CaptureDepth`. |
| `godot/scripts/overlay/capture_depth_provider.gd` (`SeeSawCaptureDepth`) | Same-frame capture depth, the interface Gloria documented in [g1-capture.md](g1-capture.md). |
| `godot/scripts/overlay/overlay_controller.gd` (`SeeSawOverlay`) | Applies a response to the surfaces, aimed-group highlight, reset. |
| `godot/shaders/seesaw_overlay.gdshader` | The overlay (`material_overlay`). |
| `godot/shaders/capture_depth.gdshader` | Packs linear depth into an 8-bit image. |
| `godot/scripts/overlay/test_*.gd` | Rendered tests, see [Tests](#tests). |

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

For each fragment: world position → **saved** capture view/projection → reject outside the frustum (feathered edge) → reject if the capture camera could not see it (capture depth map, constant bias 2 cm plus a bias scaled by texel size and surface incidence) → nearest-sampled label 0–7 → palette color × attention brightness, aimed group highlighted.

- **Conventions.** Image and label map have a top-left origin, x right, y down. `uv = (ndc.x · 0.5 + 0.5, 0.5 − ndc.y · 0.5)`, the same as `CaptureSnapshot.world_to_uv`. No texture flip is needed in Godot; this is verified against the asymmetric `one_model_valid.json` fixture (group 0 lands top-left) in `test_demo_world.gd`.
- **Label texture.** 8-bit, nearest filtering, value × 255 rounded is the group.
- **The model never sees the overlay.** The overlay is drawn only for cameras that include render layer 20; capture cameras use `cull_mask = 1`. A capture taken with the overlay active is byte-identical to one taken without (tested).
- **Attention.** Brightness = `min_brightness + (1 − min_brightness) × attention_norm` (default minimum 0.30), using the response's `attention_norm`. The per-model normalization rule is the sidecar's (`attention / max`). A gamma of 2.2 is applied on Forward+/Mobile so the brightness looks the same as on Compatibility.
- **Colors.** Eight fixed colors from the Okabe–Ito family (`SeeSawOverlay.PALETTE`), declared with `source_color` so Godot converts them per renderer. They identify unsupervised groups, not object classes.
- **Aimed group.** `set_aim_hit` projects the hit point through the saved capture matrices on the CPU (same frustum and depth test as the shader), reads its label and passes it to the shader. It runs every frame with no new probe; an empty hit clears it. A point outside the capture or hidden from it highlights nothing.
- **Look controls.** `overlay_alpha` (0.62), `min_brightness`, `highlight_mix`, `depth_bias`, `depth_slope_bias` on the `Overlay` node.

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
```

Add `--rendering-method forward_plus` to test the other renderer, and set `SEESAW_EVIDENCE_DIR=<folder>` to save the rendered images.

| Test | What it proves |
| --- | --- |
| `test_depth.gd` | Depth equals physics ray casts to < 5 mm on ≥ 800 pixels (measured 0.13 mm); background is the far plane; mirrors follow moved objects; wrong probe IDs are refused; layer masks are respected. |
| `test_overlay.gd` | Same-view pixels show the labelled palette color (top-left origin, 4 distinct corners); attention order and level; aimed group changes only its own group; the capture camera does not see the overlay; four moved viewpoints (sideways step, step left, turn, far side) agree with an independent ray-cast oracle for "must paint" and "must stay clean" (A6); bad responses are refused without changing the overlay; reset clears. |
| `test_demo_world.gd` | Gloria's real `MainXR` + `CaptureRig` with DemoWorld in `WorldSlot`: a real capture gets real depth (centre 6.000 m), RGB is unchanged by the overlay, the asymmetric fixture lands top-left on the room's surfaces. |

## Evidence

| Item | Value |
| --- | --- |
| Machine | Windows 11 laptop, NVIDIA GeForce GTX 1650, driver 581.83 |
| Godot | 4.7.2.stable.official.ed1daf0bf |
| Renderers | Compatibility (OpenGL 3.3) and Forward+ (Vulkan 1.4): both pass all three tests |
| Not done | Lab PC (RTX 4000 Ada), Quest 3S, stereo and per-eye checks, frame-rate measurement with the overlay on, real sidecar loop through the overlay |

Images from the desktop run (Compatibility renderer), in [evidence/b1/](evidence/b1/): `demo_world_plain.png` (the room), `demo_world_default_look.png` (the asymmetric fixture applied at the capture viewpoint, with its real attention values), `demo_world_default_look_sideways.png` (after stepping sideways: the brick wall behind the pillar and the floor strip behind it stay unpainted, because the capture camera could not see them) and `demo_world_after_sideways_step.png` (the same view with uniform attention).

Those four items are the remaining gates for A5/A6 sign-off and belong to the integration sessions (plan p.8–9).
