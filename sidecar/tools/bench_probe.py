"""Repeatability run against a running sidecar (plan p.11): cold first probe, then warm median and range.

    python server.py --host 127.0.0.1 &                 # real models, FeatUp, on the lab machine
    python tools/bench_probe.py --runs 10               # fixtures/images/*.png, both models

Each image is probed --runs times in its own session, and each probe is matched
against the previous one, as the Godot client does with the last applied probe
(E3). The first probe of the whole run is reported as cold; the rest give the
warm median and min-max per model and stage. "stable" counts warm probes whose
label map equals the previous probe's (same image, so it should be all of them).
Prints a Markdown table; --json also writes the raw records.
"""

import argparse
import json
import statistics
import time
import urllib.request
import uuid
from pathlib import Path

import numpy as np

from processing.grouping import decode_label_png

STAGES = ("encode", "cluster", "featup", "assign", "match", "server_total", "client_total")
IMAGES = Path(__file__).resolve().parent.parent / "fixtures" / "images"


def post_probe(url: str, png: bytes, metadata: dict) -> dict:
    boundary = uuid.uuid4().hex
    body = (
        f'--{boundary}\r\nContent-Disposition: form-data; name="metadata"\r\n\r\n{json.dumps(metadata)}\r\n'
        f'--{boundary}\r\nContent-Disposition: form-data; name="image"; filename="capture.png"\r\n'
        f"Content-Type: image/png\r\n\r\n"
    ).encode() + png + f"\r\n--{boundary}--\r\n".encode()
    request = urllib.request.Request(
        f"{url}/probe", data=body, headers={"Content-Type": f"multipart/form-data; boundary={boundary}"}
    )
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.loads(response.read())


def run(url: str, images: list[Path], models: list[str], runs: int) -> list[dict]:
    records = []
    for image in images:
        png = image.read_bytes()
        session = f"bench-{image.stem}-{uuid.uuid4().hex[:6]}"
        previous_id, previous_maps = None, {}
        for i in range(runs):
            probe_id = f"{session}-{i}"
            metadata = {
                "schema_version": 1,
                "probe_id": probe_id,
                "session_id": session,
                "models": models,
                "match_against": {m: previous_id for m in models},
            }
            started = time.perf_counter()
            body = post_probe(url, png, metadata)
            client_ms = (time.perf_counter() - started) * 1000
            if body.get("status") != "ok":
                raise SystemExit(f"probe {probe_id} failed: {body.get('error')}")
            for result in body["results"]:
                labels = decode_label_png(result["cluster_map_png_base64"])
                before = previous_maps.get(result["model_id"])
                records.append({
                    "image": image.name,
                    "run": i,
                    "model": result["model_id"],
                    "upsampler": result["upsampler"],
                    "matched_to": result["matched_to"],
                    "stable": None if before is None else bool(np.array_equal(labels, before)),
                    **{stage: result["timings_ms"].get(stage) for stage in STAGES[:5]},
                    "server_total": body["server_total_ms"],
                    "client_total": round(client_ms, 2),
                })
                previous_maps[result["model_id"]] = labels
            previous_id = probe_id
    return records


def summarize(records: list[dict]) -> str:
    """Markdown: per model and stage, the cold (first) value and the warm median and range."""
    lines = ["| Model | Stage | Cold (ms) | Warm median (ms) | Warm min–max (ms) | n |", "| --- | --- | --- | --- | --- | --- |"]
    for model in dict.fromkeys(r["model"] for r in records):
        rows = [r for r in records if r["model"] == model]
        cold, warm = rows[0], rows[1:]
        for stage in STAGES:
            values = [r[stage] for r in warm if r[stage] is not None]
            if cold[stage] is None and not values:
                continue
            cold_text = "–" if cold[stage] is None else f"{cold[stage]:.1f}"
            if values:
                warm_text = f"{statistics.median(values):.1f}", f"{min(values):.1f}–{max(values):.1f}"
            else:
                warm_text = "–", "–"
            lines.append(f"| {model} | {stage} | {cold_text} | {warm_text[0]} | {warm_text[1]} | {len(values)} |")
        stable = [r["stable"] for r in warm if r["stable"] is not None]
        lines.append(f"| {model} | stable maps | | {sum(stable)}/{len(stable)} | | |")
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--url", default="http://127.0.0.1:8765")
    parser.add_argument("--images", nargs="+", type=Path, default=sorted(IMAGES.glob("*.png")))
    parser.add_argument("--models", nargs="+", help="default: every model /health lists")
    parser.add_argument("--runs", type=int, default=10, help="probes per image")
    parser.add_argument("--json", type=Path, help="also write the raw records here")
    args = parser.parse_args(argv)

    with urllib.request.urlopen(f"{args.url}/health", timeout=5) as response:
        health = json.loads(response.read())
    models = args.models or health["models"]
    records = run(args.url, args.images, models, args.runs)
    upsamplers = sorted({f"{r['model']}={r['upsampler']}" for r in records})
    print(f"mode={health['mode']} device={health['device']} upsampler {' '.join(upsamplers)} "
          f"images={len(args.images)} runs={args.runs}")
    if health["mode"] != "real":
        print("WARNING: mock backend, not evidence for A3-A9")
    print(summarize(records))
    if args.json:
        args.json.write_text(json.dumps({"health": health, "records": records}, indent=1))


if __name__ == "__main__":
    main()
