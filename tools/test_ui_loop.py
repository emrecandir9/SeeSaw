"""Run the Y1/Y2 UI preview test: scenes/UIPreview.tscn (capture, ProbeClient, overlay, HUD, lens) against the mock sidecar.

Needs a display and GPU (a rendered Godot run) and a Python environment with sidecar/requirements.txt.
Usage: python tools/test_ui_loop.py --godot <godot executable> [--rendering-method forward_plus] [--shots DIR]
"""
import argparse
import os
from pathlib import Path
import socket
import subprocess
import sys
import time
import urllib.request

ROOT = Path(__file__).resolve().parents[1]


def free_port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True, help="Godot 4.7.2 executable")
    parser.add_argument("--rendering-method", default="gl_compatibility")
    parser.add_argument("--shots", help="folder for screenshots")
    args = parser.parse_args()
    port = free_port()
    server = subprocess.Popen(
        [sys.executable, "server.py", "--mock", "--host", "127.0.0.1", "--port", str(port)],
        cwd=ROOT / "sidecar", stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        creationflags=subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0)
    try:
        deadline = time.monotonic() + 20
        while True:
            try:
                with urllib.request.urlopen(f"http://127.0.0.1:{port}/health", timeout=1):
                    break
            except OSError:
                if time.monotonic() > deadline:
                    raise RuntimeError("Mock sidecar did not start")
                time.sleep(0.1)
        env = os.environ.copy()
        env["SEESAW_ENDPOINT"] = f"http://127.0.0.1:{port}/probe"
        if args.shots:
            env["SEESAW_SHOTS"] = str(Path(args.shots).resolve())
        run = subprocess.run(
            [args.godot, "--path", str(ROOT / "godot"), "--rendering-method", args.rendering_method,
             "--resolution", "1100x720", "--script", "res://scripts/ui/test_ui_preview.gd"],
            env=env, timeout=180)
        return run.returncode
    finally:
        if server.poll() is None:
            if os.name == "nt":
                subprocess.run(["taskkill", "/PID", str(server.pid), "/T", "/F"], capture_output=True, check=False)
            else:
                server.terminate()
        try:
            server.wait(timeout=10)
        except subprocess.TimeoutExpired:
            server.kill()


if __name__ == "__main__":
    sys.exit(main())
