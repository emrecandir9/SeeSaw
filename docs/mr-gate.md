# Y3: MR decision gate

Owner: Yernur. Binding plan: [v2, 25 November 2026](plan/SeeSaw_Implementation_Plan_v2.pdf), page 8 (MR decision gate), page 12 (Quest camera feed), page 13 (risk "MR access").

**Verdict (recorded 2 Dec 2026, one day after the 1 Dec gate): FAIL under Link. MR is out of the mandatory release path, `MRMode.tscn` is not built, and Yernur moves to backup for Gloria.** The camera feed alone (CAM stage 1) is built as a native app: see [camera-probe.md](camera-probe.md).

## The gate

The plan's gate: demonstrate access to a **real camera image**, **its associated pose** and **room geometry**. If any element is missing, MR stays out of the release, the limitation is recorded, and Yernur becomes Gloria's backup. A passthrough background alone is not a working real-room probe.

## Deployment it was judged against

The team runs the app on a PC and streams it to the headset over **Meta Horizon Link** (PC VR, OpenXR). There is no native Android build: the project has no Android export preset and no OpenXR vendors plugin, and we chose not to add an Android export path. The available headset is a **Meta Quest 3**. The plan assumed a Quest 3S; the Quest 3 has a depth sensor, which matters only for room-mesh quality.

## Findings

| Element | Available to our app over Link? | Why |
| --- | --- | --- |
| Camera image | **No** | Meta's Passthrough Camera API is an on-device feature built on Android's Camera2 API in Horizon OS, for apps running on the headset. A Meta developer is reported (community forum, citing the Unity samples issue tracker) to have confirmed it is not supported over Link. *Passthrough over Link* (a developer toggle in the Link app) only composites the passthrough view behind the app. It does not hand the app the camera pixels. |
| Associated pose | Partly | Head and controller poses come through OpenXR over Link. The camera's own intrinsics and its offset from the head come with the Passthrough Camera API, so without it there is no calibrated camera pose to pair with an image. |
| Room geometry | Possibly, untested | The Link app has a *Spatial Data over Meta Horizon Link* developer toggle for scene data. Using it from Godot needs Meta's scene/anchor OpenXR extensions through the `godot_openxr_vendors` plugin, which the project does not include (plugins and `project.godot` are Gloria's). |

The camera image is the go/no-go item (plan p.12: "Check this first"). It is not available over Link, so the gate fails whatever the other two elements give. As the plan expected ("expected to fail under Link"), this was decided from the deployment mode and Meta's documentation, before any MR code was written.

## Consequences

- **Release:** MR is omitted from the demonstrated feature list and from the release (plan p.13). The defense presents MR as future work.
- **`MRMode.tscn`:** not created. The plan says to omit a nonworking MR mode, and an empty scene would suggest a feature that does not exist.
- **Y5 (camera feed):** made required on 2 Dec and built as a separate native Quest app, deployed with the editor's one-click Remote Deploy: [camera-probe.md](camera-probe.md). It is CAM stage 1 (2D panels); it does not change this verdict, because painting the real room still needs calibration, poses and the room mesh.
- **Yernur's backup work for Gloria** (plan p.4), through review and isolated scripts, never her scenes: async client lifecycle tests, the README reproduction run from a clean checkout (A12), and release packaging support. The Y1 HUD and Y2 lens wiring notes in [ui.md](ui.md) are ready for her `MainXR` assembly.

## Confirming on hardware

The plan asks for the gate to be shown on the headset. At the first Link session (Windows PC, Quest 3), record the following in [testing.md](testing.md#test-session-record). Each step takes a few minutes:

1. Link app → Settings → Beta/Developer: note whether *Developer Runtime Features*, *Passthrough over Meta Horizon Link* and *Spatial Data over Meta Horizon Link* are offered. Note the Link app and headset OS versions.
2. Run `UIPreview.tscn` with `--xr-mode on` (see [ui.md](ui.md#in-a-quest-3-over-link-no-android-export)) and confirm the app gets head and controller poses (the HUD and lens follow).
3. If *Passthrough over Meta Horizon Link* is offered, note that it changes only what is behind the app, and that nothing in the app receives a camera frame.

If a future Link or Horizon OS release exposes the camera image to PC apps, re-run the gate. Painting on the real room (CAM stage 2) would still need camera calibration, timestamp-matched poses and the room mesh: more than a week of work, so future work for this course (plan p.12).

## Sources

- Meta, Passthrough Camera API: [Android apps](https://developers.meta.com/horizon/documentation/android-apps/passthrough-camera), [Unity overview](https://developers.meta.com/horizon/documentation/unity/unity-pca-overview/), [launch blog](https://developers.meta.com/horizon/blog/new-era-mixed-reality-passthrough-camera-api-machine-learning-computer-vision)
- Meta, [Passthrough over Link](https://developers.meta.com/vr/documentation/native/android/mobile-passthrough-over-link/) and [Unity passthrough over Link](https://developers.meta.com/vr/documentation/unity/unity-passthrough-use-over-link/)
- Meta community forum, [Quest 3 passthrough mirroring to PC via Link](https://communityforums.atmeta.com/discussions/Questions_Discussions/unity-quest-3-passthrough-mirroring-to-pc-screen-via-oculus-link/1373818) (report that the Passthrough Camera API is not supported over Link)
- Meta, spatial data over Link: [Unreal spatial data permission](https://developers.meta.com/horizon/documentation/unreal/unreal-spatial-data-perm/), [native spatial data permission](https://developers.meta.com/horizon/documentation/native/native-spatial-data-perm/), [Unity room mesh](https://developers.meta.com/horizon/documentation/unity/unity-scene-roommesh/)
