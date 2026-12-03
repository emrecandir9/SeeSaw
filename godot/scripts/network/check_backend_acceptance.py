"""Backend protocol evidence only; does not sign off rendered XR or lab hardware.

Run on the lab PC with --require-featup --require-matching and the agreed --model-b.
Uses one fixture image for every model in a multipart request. One validated reply
is deliberately discarded to exercise matching against the last accepted reply.
"""
import argparse
import base64
import hashlib
import io
import json
from pathlib import Path
import platform
import statistics
import time
from urllib.request import Request, urlopen
import uuid

from PIL import Image


def main():
    root = Path(__file__).resolve().parents[3]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--endpoint", default="http://127.0.0.1:8765/probe")
    parser.add_argument("--image", type=Path, default=root / "sidecar/fixtures/images/image1.png")
    parser.add_argument("--model-b", default="dinov2_vits14", choices=["dinov2_vits14"])
    parser.add_argument("--require-featup", action="store_true")
    parser.add_argument("--require-matching", action="store_true")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if args.output.exists():
        parser.error("Choose a new evidence output file")
    image = args.image.read_bytes()
    models = ["dino_vits16"]
    if args.model_b:
        models.append(args.model_b)
    with urlopen(args.endpoint.removesuffix("/probe") + "/health", timeout=5) as response:
        health = json.load(response)
    failures = []
    if health.get("mode") != "real":
        failures.append("Backend is not real inference")
    missing = [model for model in models if model not in health.get("models", [])]
    if missing:
        failures.append("Models unavailable: " + ", ".join(missing))
    records = []
    session = "acceptance-" + uuid.uuid4().hex
    last_accepted = dict.fromkeys(models)
    # Never silently replace an unavailable selected model with a mock or another candidate.
    if not missing:
        for index in range(11):
            probe = f"{session}-{index + 1}"
            metadata = dict(schema_version=1, session_id=session, probe_id=probe,
                            models=models, match_against=last_accepted.copy(), reset_history=False)
            boundary = uuid.uuid4().hex
            body = (f'--{boundary}\r\nContent-Disposition: form-data; name="metadata"\r\n\r\n'
                    + json.dumps(metadata) + f'\r\n--{boundary}\r\nContent-Disposition: form-data; name="image"; filename="capture.png"\r\nContent-Type: image/png\r\n\r\n').encode()
            body += image + f"\r\n--{boundary}--\r\n".encode()
            start = time.perf_counter()
            request = Request(args.endpoint, data=body, headers={"Content-Type": f"multipart/form-data; boundary={boundary}"})
            with urlopen(request, timeout=60) as response:
                result = json.load(response)
            elapsed = (time.perf_counter() - start) * 1000
            assert result["probe_id"] == probe and result["schema_version"] == 1 and result["status"] == "ok"
            assert result["mode"] == "real"
            assert [item["model_id"] for item in result["results"]] == models
            entries = []
            for item in result["results"]:
                model = item["model_id"]
                labels = Image.open(io.BytesIO(base64.b64decode(item["cluster_map_png_base64"], validate=True)))
                labels.load()
                assert labels.mode == "L" and labels.size == (224, 224) and labels.getextrema()[1] <= 7
                assert len(item["attention"]) == len(item["attention_norm"]) == 8
                if args.require_featup and item["upsampler"] != "featup_jbu":
                    failures.append(f"{probe}/{model}: FeatUp not used")
                if args.require_matching and last_accepted[model] is not None and item["matched_to"] != last_accepted[model]:
                    failures.append(f"{probe}/{model}: did not match last accepted reply")
                entries.append({key: item[key] for key in ("model_id", "upsampler", "matched_to", "timings_ms")})
            accepted = index != 4
            records.append(dict(probe_id=probe, accepted_by_test_consumer=accepted,
                                match_against=metadata["match_against"], client_ms=elapsed,
                                server_ms=result["server_total_ms"], results=entries))
            if accepted:
                last_accepted = dict.fromkeys(models, probe)
    warm = [record["client_ms"] for record in records[1:]]
    report = dict(scope="Backend fixture protocol only; no spatial apply, XR, FPS or lab sign-off",
                  client_host=platform.node(), platform=platform.platform(), endpoint=args.endpoint,
                  image_sha256=hashlib.sha256(image).hexdigest(), health=health,
                  requirements=dict(featup=args.require_featup, matching=args.require_matching, models=models),
                  passed=not failures, failures=failures, probes=records,
                  warm_client_ms=dict(median=statistics.median(warm), minimum=min(warm), maximum=max(warm)) if warm else None)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with args.output.open("x", encoding="utf-8") as handle:
        json.dump(report, handle, indent=2)
    print(f"{'PASS' if not failures else 'GATES NOT MET'}: {len(records)} probes; {len(failures)} unmet checks; {args.output}")
    return 0 if not failures else 1


if __name__ == "__main__":
    raise SystemExit(main())
