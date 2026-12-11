"""See/Saw sidecar: POST /probe and GET /health.

    python server.py --mock                 # fixtures, no model needed
    python server.py                        # real models: A = DINO v1 ViT-S/16, B = DINOv2 ViT-S/14 (needs requirements-ml.txt)
    python server.py --help

See docs/api.md for the contract.
"""

import argparse
import json
import logging
import sys
import threading
import time
from pathlib import Path

from fastapi import FastAPI, File, Form, Header, Request, UploadFile
from fastapi.concurrency import run_in_threadpool
from fastapi.exception_handlers import http_exception_handler
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException

from contract import ContractError, error_body, invalid, parse_request
from mock import SCENARIOS, check_scenario

FIXTURES_DIR = Path(__file__).resolve().parent / "fixtures" / "contract"
log = logging.getLogger("seesaw.sidecar")


def _error(err: ContractError) -> JSONResponse:
    return JSONResponse(status_code=err.status, content=error_body(err.probe_id, err.code, err.message))


def _probe_id_from(metadata: str | None) -> str | None:
    try:
        value = json.loads(metadata or "").get("probe_id")
    except (ValueError, AttributeError):
        return None
    return value if isinstance(value, str) and value else None


def _models_from(metadata: str | None) -> str:
    try:
        models = json.loads(metadata or "").get("models")
    except (ValueError, AttributeError):
        return "-"
    if not isinstance(models, list):
        return "-"
    return ",".join(m for m in models if isinstance(m, str)) or "-"


def _log_request(probe_id: str | None, status: int, models: str, data: bytes, started: float, error: str = "") -> None:
    """One line per POST /probe for the lab summary (tools/summarize_session.py): outcome, models, upload."""
    kind = "jpeg" if data[:2] == b"\xff\xd8" else "png" if data[:4] == b"\x89PNG" else "-"
    log.info("request probe=%s status=%d models=%s image=%s bytes=%d server_total_ms=%.2f%s",
             probe_id or "-", status, models, kind, len(data), (time.perf_counter() - started) * 1000,
             f" error={error}" if error else "")


def create_app(backend, mode: str, default_scenario: str = "valid", delay_ms: int = 0) -> FastAPI:
    app = FastAPI(title="See/Saw sidecar", version="1")
    model_lock = threading.Lock()  # one model call at a time (one GPU)

    @app.exception_handler(RequestValidationError)
    async def _missing_parts(request: Request, exc: RequestValidationError) -> JSONResponse:
        missing = sorted({str(e["loc"][-1]) for e in exc.errors()})
        return _error(ContractError(400, "invalid_input", f"missing or invalid form fields: {', '.join(missing)}"))

    @app.exception_handler(StarletteHTTPException)
    async def _http_error(request: Request, exc: StarletteHTTPException) -> JSONResponse:
        if exc.status_code in (400, 422):  # e.g. a malformed multipart body
            return _error(ContractError(400, "invalid_input", f"malformed request: {exc.detail}"))
        return await http_exception_handler(request, exc)

    @app.get("/health")
    def health() -> dict:
        return {"status": "ok", "mode": mode, "models": list(backend.models), "device": backend.device}

    @app.post("/probe")
    async def probe(
        image: UploadFile | None = File(default=None),
        metadata: str | None = Form(default=None),
        x_mock_scenario: str | None = Header(default=None),
    ) -> JSONResponse:
        started = time.perf_counter()
        probe_id = _probe_id_from(metadata)
        data = b""
        models = _models_from(metadata)
        try:
            missing = [name for name, part in (("image", image), ("metadata", metadata)) if part is None]
            if missing:
                raise invalid(f"missing form fields: {', '.join(missing)}", probe_id)
            if mode == "mock":
                scenario = check_scenario(x_mock_scenario or default_scenario)
            elif x_mock_scenario is not None:
                raise invalid("X-Mock-Scenario is only available in mock mode", probe_id)
            else:
                scenario = "valid"
            data = await image.read()
            req = parse_request(data, metadata)
            body = await run_in_threadpool(_run, req, scenario)
        except ContractError as err:
            err.probe_id = err.probe_id or probe_id
            _log_request(err.probe_id, err.status, models, data, started, err.code)
            return _error(err)
        except Exception:  # anything unexpected is a processing error, never a crash
            log.exception("probe %s failed", probe_id)
            _log_request(probe_id, 500, models, data, started, "processing_error")
            return _error(ContractError(500, "processing_error", "unexpected server error", probe_id))
        body["server_total_ms"] = round((time.perf_counter() - started) * 1000, 2)
        _log_request(probe_id, 200, models, data, started)
        return JSONResponse(content=body)

    def _run(req, scenario):
        with model_lock:  # the mock delay queues like a real model call
            if delay_ms:
                time.sleep(delay_ms / 1000)
            return backend.handle(req, scenario)

    return app


def _log_versions(device: str) -> None:
    """The software and GPU behind this run, for the lab session record."""
    import torch

    gpu = torch.cuda.get_device_name(0) if device == "cuda" else "-"
    log.info("versions python=%s torch=%s cuda=%s gpu=%s", sys.version.split()[0], torch.__version__,
             torch.version.cuda or "-", gpu.replace(" ", "_"))


def main(argv: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(description="See/Saw sidecar")
    parser.add_argument("--mock", action="store_true", help="answer from fixtures instead of a real model")
    parser.add_argument("--scenario", default="valid", choices=SCENARIOS, help="default mock scenario")
    parser.add_argument("--delay-ms", type=int, default=0, help="extra delay before each answer (mock testing)")
    parser.add_argument("--device", default="auto", help="auto, cuda, mps or cpu (real mode)")
    parser.add_argument("--host", default="127.0.0.1", help="use 0.0.0.0 to accept other machines")
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument(
        "--upsampler",
        default="featup",
        choices=["featup", "nearest"],
        help="real mode: featup = FeatUp JBU pixel labels (needs requirements-featup.txt and CUDA); "
        "nearest = coarse patch labels (does not meet A4)",
    )
    args = parser.parse_args(argv)
    if not args.mock and (args.scenario != "valid" or args.delay_ms):
        parser.error("--scenario and --delay-ms only work with --mock")
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")

    from processing.history import ProbeHistory

    if args.mock:
        from mock import MockBackend

        backend, mode = MockBackend(FIXTURES_DIR, ProbeHistory()), "mock"
    else:
        from models.featup_jbu import CHECKPOINTS, FeatUpUnavailable, check_available

        try:
            if args.upsampler == "featup":
                check_available()  # before the backbones load, so a missing FeatUp fails fast
            from models.candidates import MODEL_A, MODEL_B, load_encoder
            from models.dinov2 import RealBackend, pick_device

            device = pick_device(args.device)
            encoders = [load_encoder(model_id, device, args.upsampler) for model_id in (MODEL_A, MODEL_B)]
        except FeatUpUnavailable as exc:
            parser.error(str(exc))
        backend, mode = RealBackend(encoders, ProbeHistory()), "real"
        backend.warm_up()
        if args.upsampler == "featup":  # A4: checkpoint and execution path recorded per model
            for encoder in encoders:
                checkpoint = CHECKPOINTS[encoder.model_id]
                log.info(
                    "model=%s upsampler=featup_jbu execution=%s checkpoint=%s sha256=%s",
                    encoder.model_id, encoder.execution_path, checkpoint.url, checkpoint.sha256,
                )
        else:
            log.warning("upsampler=nearest: coarse patch labels, A4 not met")

    log.info("mode=%s device=%s models=%s", mode, backend.device, backend.models)
    if mode == "real":
        _log_versions(backend.device)
    import uvicorn

    uvicorn.run(create_app(backend, mode, args.scenario, args.delay_ms), host=args.host, port=args.port)


if __name__ == "__main__":
    main()
