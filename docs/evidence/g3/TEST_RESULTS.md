# G3 implementation and verification — 2 December 2026

**Completion status: BLOCKED.** The integrated HTTP acceptance test has not passed in this
environment. Source publishing and the requested pull request are also blocked, not completed.

Baseline: main 6005ba20ea44f6d02f994deac7ea12ca599ae9da, checked again after implementation.
Machine: Windows 11 laptop, Intel Arc graphics, OpenGL Compatibility;
Godot 4.7.2.stable.official.ed1daf0bf; Python 3.12.10, existing lightweight review venv.
No colleague-owned scenes or scripts were authored by G3. Upstream text was verified against
GitHub blob hashes; final authored changes are in Gloria's areas, shared test tools and CI.

## Executed evidence

| Check | Result | Scope |
| --- | --- | --- |
| Backend independent tests | 71 passed, 4 skipped | Contract, fixtures, grouping, history, mock. Optional ML dependencies unavailable; HTTP server tests excluded |
| GDScript parsing | 38 files passed | All merged and G3 scripts |
| Dedicated capture | PASS | Rendered RGB, frozen pose/projection, identity, busy/readback and depth-provider checks |
| Depth, overlay, world, lens rendering, viewer | Five suites PASS | Desktop pixels, projection, occlusion and existing owner interfaces |
| HUD and comparison controls | Two suites PASS | Owner component regressions |
| Original launcher | PASS | Independent preview routing, preserved through --owner-preview |
| G3 release launcher | PASS | Both cards, camera/virtual return paths, one MainXR world, shared endpoint/mode, scene spawns/session resets, reset during GPU readback, re-entry |
| Native staging regression | PASS | Existing Quest custom feature, Meta plugin, package and permissions preserved; vendor .bin/android payload retained; original project left untouched |
| Furnished environment geometry suite | SKIPPED | Downloaded CC0 props absent. Environment shell/routing checks passed; this is not furniture geometry validation |
| git diff --check | PASS | Local authored/merged text whitespace check |

The raw records are in [offline/results.json](offline/results.json), with per-check logs and
SHA256 values for the tested source files. Ten rendered/component suites passed; the furnished
scene suite is explicitly skipped. Native staging uses fixture templates and a simulated export
command; it does not produce or validate a real APK.

Godot's script import/parse checks passed. Its editor also reported a safe-save warning for
editor settings in the restricted environment and a vendor hand-tracking-setting warning.
Neither establishes a clean Android SDK/export setup.

## Acceptance that remains unexecuted

| Gate | Status and reason |
| --- | --- |
| Full delayed two-model mock integration and G2 HTTP regression | BLOCKED: localhost HTTP access fails with WinError 10013 in the execution sandbox |
| Full HTTP server regression suite | Not completed here; TestClient run stalled and was stopped; omitted from the independent-test result |
| Real DINO v1 + DINOv2, FeatUp and temporal matching | NOT RUN on this revision; needs the lab backend/CUDA environment |
| Full furnished scene geometry | NOT RUN; missing downloaded props |
| GitHub CI | NOT RUN for these changes; no successful source push |
| Fresh native APK export | NOT RUN; needs complete platform payloads, SDK, templates and Gradle environment |
| Physical Quest validation | Separately recorded as NOT RUN in QUEST_VALIDATION.md |

The full runner fails its acceptance gate if any check fails or any suite is skipped.
--offline reports component results but always sets acceptance_passed=false.
CI is prepared to download props and run the complete suite under Xvfb/Mesa. Its existing
required CI passed check depends on that step. No automated pass is claimed until it runs.

## Publishing record

git fetch failed because sandbox DNS/network access is unavailable.
The GitHub connector can read the repository but rejected tree creation and branch creation
with HTTP 403, Resource not accessible by integration. Removing the workflow change did not
resolve that rejection. No source branch update, integration commit, pull request or release
was created remotely. The existing remote G3 head remains b5e6914.

The browser fallback found Chrome minimized; the UI tool could not restore its window.
A request to restore that window was sent to the user. Source writes need a working authorized
connection or usable signed-in browser before publishing can continue.

For implementation/deployment details see
[INTEGRATION.md](../../../godot/scripts/xr/INTEGRATION.md). Apply the prepared G3-on-main.patch
to a fresh task branch from the pinned main revision, then run full acceptance and open a PR
targeting main. Do not merge before green CI, a current teammate approval and resolved reviews.
