"""Reproduce G3 desktop acceptance and owner regressions with a paired mock backend.

python tools/test_g3.py --godot GODOT_EXE --output docs/evidence/g3/run
Requires Godot 4.7.2, a display (xvfb-run on Linux), and sidecar/requirements.txt + pytest.
The output JSON distinguishes desktop/mock evidence, missing props, and untested hardware.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import socket
import subprocess
import sys
import time
import urllib.request

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--offline", action="store_true", help="Run checks that need no HTTP sockets; never establishes G3 acceptance")
    args = parser.parse_args()
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    env = os.environ.copy()
    env.pop("SEESAW_SCENE", None)
    env["SEESAW_BACKEND_MODE"] = "mock"
    env["OMP_NUM_THREADS"] = "1"
    env["OPENBLAS_NUM_THREADS"] = "1"
    records = []
    godot = [args.godot, "--path", str(ROOT / "godot"), "--xr-mode", "off"]

    def run(name, command, timeout=180, expected=None):
        started = time.monotonic()
        try:
            result = subprocess.run(command, cwd=ROOT, env=env, capture_output=True,
                                    text=True, encoding="utf-8", errors="replace", timeout=timeout)
            text = result.stdout + result.stderr
            passed = result.returncode == 0 and not re.search(r"SCRIPT ERROR|Parse Error|Failed to load|dynamic library not found|FAIL:|checks: FAIL|integration: FAIL", text)
            if expected and expected not in text:
                passed = False
            skipped = "SKIPPED" in text
            record = dict(name=name, passed=passed, skipped=skipped, returncode=result.returncode)
        except subprocess.TimeoutExpired as exc:
            text = str(exc)
            record = dict(name=name, passed=False, skipped=False, error="timeout")
        (output / (name + ".log")).write_text(text, encoding="utf-8")
        record["seconds"] = round(time.monotonic() - started, 2)
        records.append(record)
        print(f"{name}: {'SKIP' if record['skipped'] else 'PASS' if record['passed'] else 'FAIL'}", flush=True)
        return record["passed"]

    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    env["SEESAW_ENDPOINT"] = f"http://127.0.0.1:{port}/probe"
    backend_log = (output / "backend.log").open("w", encoding="utf-8")
    server = None if args.offline else subprocess.Popen(
        [sys.executable, "server.py", "--mock", "--host", "127.0.0.1", "--port", str(port), "--delay-ms", "250"],
        cwd=ROOT / "sidecar", env=env, stdout=backend_log, stderr=subprocess.STDOUT,
        creationflags=subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0)
    try:
        if not args.offline:
            deadline = time.monotonic() + 20
            while True:
                try:
                    with urllib.request.urlopen(env["SEESAW_ENDPOINT"].removesuffix("/probe") + "/health", timeout=1) as response:
                        health = json.load(response)
                    break
                except OSError:
                    if time.monotonic() > deadline or server.poll() is not None:
                        raise RuntimeError("Mock startup failed; see backend.log")
                    time.sleep(0.1)
            if health.get("models") != ["dino_vits16", "dinov2_vits14"]:
                raise RuntimeError("Mock is not the final two-model backend")
        run("sidecar", [sys.executable, "-m", "pytest", "-q", "sidecar/tests"] +
            (["--ignore=sidecar/tests/test_server.py"] if args.offline else []))
        run("native-staging", [sys.executable, "-m", "unittest", "discover", "-s", "godot/scripts/xr", "-p", "test_native_staging.py"])
        run("import", godot + ["--headless", "--editor", "--import", "--quit"])
        # Parse every script, including newly merged owner scripts.
        for path in sorted((ROOT / "godot/scripts").rglob("*.gd")):
            relative = path.relative_to(ROOT / "godot").as_posix()
            run("parse-" + path.stem, godot + ["--headless", "--check-only", "--script", "res://" + relative], timeout=30)
        if not args.offline:
            run("g2", [sys.executable, "tools/test_g2.py", "--godot", args.godot])
        suites = [
            ("g1", "xr/test_capture.gd", ["--g1-only"]),
            ("hud", "ui/test_latency_hud.gd", []),
            ("lens-controls", "ui/test_comparison_lens.gd", []),
            ("depth", "overlay/test_depth.gd", []),
            ("overlay", "overlay/test_overlay.gd", []),
            ("world", "overlay/test_demo_world.gd", ["--g1-only"]),
            ("lens-render", "overlay/test_lens.gd", []),
            ("viewer", "overlay/test_demo_viewer.gd", []),
            ("owner-launcher", "ui/test_launcher.gd", ["--owner-preview", "--g1-only"]),
            ("release-launcher", "xr/test_release_launcher.gd", []),
            ("ui-loop", "ui/test_ui_preview.gd", []),
            ("camera-loop", "ui/test_camera_probe.gd", []),
            ("prop-scenes", "overlay/test_scenes.gd", []),
            ("g3-acceptance", "xr/test_integration.gd", ["--g2-mock"]),
        ]
        for name, script, flags in suites:
            if args.offline and name in ["ui-loop", "camera-loop", "g3-acceptance"]:
                continue
            run(name, godot + ["--rendering-method", "gl_compatibility", "--resolution", "1100x720",
                              "--script", "res://scripts/" + script, "--", "--desktop"] + flags,
                expected="G3 MainXR integration: PASS" if name == "g3-acceptance" else None)
    finally:
        if server is not None:
            server.terminate()
            try:
                server.wait(timeout=10)
            except subprocess.TimeoutExpired:
                server.kill()
                server.wait(timeout=5)
        backend_log.close()
        sources = {}
        for folder in ["godot/scripts", "godot/scenes", "sidecar"]:
            for path in sorted((ROOT / folder).rglob("*")):
                if path.is_file() and path.suffix in [".gd", ".tscn", ".py", ".json"] and "__pycache__" not in path.parts:
                    sources[path.relative_to(ROOT).as_posix()] = hashlib.sha256(path.read_bytes().replace(b"\r\n", b"\n")).hexdigest()
        component_passed = bool(records) and all(row["passed"] for row in records)
        acceptance_passed = not args.offline and component_passed and not any(row["skipped"] for row in records)
        report = dict(scope="Offline component regressions only" if args.offline else "Desktop rendered integration with synthetic paired backend; no real inference or Quest sign-off",
                      platform=platform.platform(), python=sys.version, tests=records, source_sha256=sources,
                      passed=component_passed, acceptance_passed=acceptance_passed,
                      integration_acceptance="NOT RUN (offline)" if args.offline else "PASS" if acceptance_passed else "FAIL / INCOMPLETE (see logs)",
                      physical_quest="NOT RUN", real_two_model_backend="NOT RUN",
                      full_prop_scene_validation="NOT RUN" if any(row["skipped"] for row in records) else "See prop-scenes.log")
        (output / "results.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    return 0 if report["passed"] and (args.offline or report["acceptance_passed"]) else 1


if __name__ == "__main__":
    raise SystemExit(main())
