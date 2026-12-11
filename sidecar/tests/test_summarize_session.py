"""The lab session summary (tools/summarize_session.py) on a small made-up session folder."""

from tools.summarize_session import Session, fields, spread, summarize

APP_LOG = """\
Godot Engine v4.7.2.stable.official.ed1daf0bf - https://godotengine.org
seesaw session build=commit=abc1234,dirty=0,built=2026-12-12T09:00Z godot=4.7.2-stable_(official) renderer=mobile device=Quest_3S os=Android_14
seesaw startup ms=2100 scene=Launcher
seesaw xr refresh_hz=72.0 available=[72.0,90.0,120.0]
seesaw event=backend_check t_ms=2500 scene=Launcher ok=true ms=35 address=http://127.0.0.1:8765/probe tried=1
seesaw scene name=UIPreview from=Launcher load_ms=850.0 after=right:trigger_click t_ms=6000
seesaw event=room_ready t_ms=6001 scene=UIPreview room=living_room
seesaw probe=s-1 format=jpeg request_bytes=15000 response_bytes=2000 capture_to_submit_ms=33.0 encode_ms=1.0 client_ms=200.0 server_ms=130.0
seesaw done probe=s-1 kind=probe mode=living_room outcome=applied models=dino_vits16 groups_req=8 address=primary matched=dino_vits16:n stages=- apply_ms=10.0 capture_to_painted_ms=250.0 head_move_cm=1.0 head_turn_deg=2.0 refresh_hz=72 fps=71.0 worst_frame_ms=14.0 slow_frames=0 idle_fps=- idle_worst_frame_ms=- idle_slow_frames=-
seesaw probe=s-2 format=jpeg request_bytes=15000 response_bytes=2000 capture_to_submit_ms=30.0 encode_ms=1.0 client_ms=100.0 server_ms=40.0
seesaw done probe=s-2 kind=probe mode=living_room outcome=applied models=dino_vits16 groups_req=8 address=primary matched=dino_vits16:y stages=- apply_ms=8.0 capture_to_painted_ms=140.0 head_move_cm=12.0 head_turn_deg=3.0 refresh_hz=72 fps=72.0 worst_frame_ms=30.0 slow_frames=1 idle_fps=72.0 idle_worst_frame_ms=14.5 idle_slow_frames=0
seesaw probe=s-3 format=jpeg request_bytes=15000 response_bytes=2000 capture_to_submit_ms=32.0 encode_ms=1.0 client_ms=120.0 server_ms=40.0
seesaw done probe=s-3 kind=probe mode=living_room outcome=applied models=dino_vits16 groups_req=8 address=primary matched=dino_vits16:y stages=- apply_ms=12.0 capture_to_painted_ms=160.0 head_move_cm=0.5 head_turn_deg=1.0 refresh_hz=72 fps=72.0 worst_frame_ms=14.0 slow_frames=0 idle_fps=71.5 idle_worst_frame_ms=15.0 idle_slow_frames=0
seesaw slow_frame ms=30.0 scene=UIPreview after=left:ax_button ago_ms=12 t_ms=9000
seesaw event=trigger_ignored t_ms=9100 scene=UIPreview why=busy state=requesting
seesaw event=probe_failed t_ms=9500 scene=UIPreview probe=s-4 kind=probe address=primary reason=Request_failed_or_expired_(transport_4,_HTTP_0)
seesaw event=recovered t_ms=12000 scene=UIPreview probe=s-5 after_ms=2500 failures=1
seesaw done probe=m-1 kind=probe mode=living_room backend=mock outcome=applied models=dino_vits16 groups_req=8 address=primary matched=dino_vits16:n stages=- apply_ms=9.0 capture_to_painted_ms=3100.0 head_move_cm=40.0 head_turn_deg=50.0 refresh_hz=72 fps=71.8 worst_frame_ms=15.0 slow_frames=0 idle_fps=72.0 idle_worst_frame_ms=14.0 idle_slow_frames=0
seesaw scene name=CameraProbe from=UIPreview load_ms=400.0 after=right:trigger_click t_ms=20000
seesaw event=camera_ready t_ms=21500 scene=CameraProbe feed=0 size=1280x960
"""

SIDECAR_LOG = """\
2026-12-12 09:00:00,000 INFO seesaw.dinov2: warm-up of dino_vits16 on cuda took 550 ms
2026-12-12 09:00:01,000 INFO seesaw.sidecar: model=dino_vits16 upsampler=featup_jbu execution=cuda kernel checkpoint=x sha256=y
2026-12-12 09:00:01,000 INFO seesaw.sidecar: mode=real device=cuda models=['dino_vits16', 'dinov2_vits14']
2026-12-12 09:00:01,000 INFO seesaw.sidecar: versions python=3.13.1 torch=2.15.0 cuda=13.4 gpu=NVIDIA_RTX_4000_Ada_Generation
2026-12-12 09:01:00,000 INFO seesaw.dinov2: stages probe=s-1 model=dino_vits16 n=1 groups_req=8 groups=8 encode=14.20 cluster=79.10 featup=26.40 assign=4.80 match=- matched_to=- match_sim_mean=- match_sim_min=-
2026-12-12 09:01:00,000 INFO seesaw.sidecar: request probe=s-1 status=200 models=dino_vits16 image=jpeg bytes=15000 server_total_ms=130.00
2026-12-12 09:01:05,000 INFO seesaw.dinov2: stages probe=s-2 model=dino_vits16 n=2 groups_req=8 groups=8 encode=4.20 cluster=2.10 featup=25.20 assign=4.60 match=1.50 matched_to=s-1 match_sim_mean=0.950 match_sim_min=0.810
2026-12-12 09:01:05,000 INFO seesaw.sidecar: request probe=s-2 status=200 models=dino_vits16 image=jpeg bytes=15000 server_total_ms=40.00
2026-12-12 09:01:09,000 INFO seesaw.dinov2: stages probe=s-3 model=dino_vits16 n=3 groups_req=8 groups=7 encode=4.30 cluster=2.00 featup=25.40 assign=4.50 match=1.40 matched_to=s-2 match_sim_mean=0.970 match_sim_min=0.900
2026-12-12 09:01:09,000 INFO seesaw.sidecar: request probe=s-3 status=200 models=dino_vits16 image=jpeg bytes=15000 server_total_ms=40.00
"""

MOCK_LOG = """\
2026-12-12 09:10:00,000 INFO seesaw.sidecar: mode=mock device=none models=['dino_vits16', 'dinov2_vits14']
2026-12-12 09:10:05,000 INFO seesaw.sidecar: request probe=m-1 status=200 models=dino_vits16 image=jpeg bytes=15000 server_total_ms=3001.00
"""


def _folder(tmp_path):
    (tmp_path / "session.txt").write_text("date: 2026-12-12 09:00 CET\nmachine: jessica\nheadset: Quest 3S\n")
    (tmp_path / "godot.log").write_text(APP_LOG)
    (tmp_path / "sidecar.log").write_text(SIDECAR_LOG)
    (tmp_path / "sidecar-mock.log").write_text(MOCK_LOG)
    (tmp_path / "old-logs").mkdir()
    (tmp_path / "old-logs" / "godot.log").write_text("seesaw done probe=old-1 kind=probe mode=street outcome=applied\n")
    return tmp_path


def test_fields_and_spread():
    assert fields("probe=p-1 kind=fill fps=71.5") == {"probe": "p-1", "kind": "fill", "fps": "71.5"}
    assert spread([]) == "–" and spread([4.0]) == "4.0 (n=1)"
    assert spread([1.0, 3.0, 2.0]) == "2.0 (1.0–3.0, n=3)"


def test_reads_app_sidecar_and_mock_logs_apart(tmp_path):
    session = Session()
    session.read_folder(_folder(tmp_path))
    assert session.app["build"].startswith("commit=abc1234")
    assert session.mock_probes == {"m-1"}
    assert [d["probe"] for d in session.real_done()] == ["s-1", "s-2", "s-3"]  # old-logs/ and the mock run left out
    assert len(session.stages) == 3 and len(session.requests) == 3


def test_summary_has_every_section_with_its_numbers(tmp_path):
    text = summarize(_folder(tmp_path))
    for heading in ("## Session", "## Requests", "## Latency", "## Server stages", "## Frame rate (A10)", "## Load times",
                    "## Head movement during a probe (A2)", "## Colour matching (A7", "## Reliability (A11)"):
        assert heading in text, heading
    assert "- machine: jessica" in text and "refresh rate: 72.0 Hz" in text and "Mock backend (slow-backend run): 1 requests" in text
    assert "versions python=3.13.1" in text and "upsampler=featup_jbu" in text
    # Warm latency: s-2 and s-3 (s-1 is the cold first probe of the mode). Network = client − server.
    assert "| living_room | probe | dino_vits16 | 31.0 (30.0–32.0, n=2) | 1.0 (1.0–1.0, n=2) | 70.0 (60.0–80.0, n=2) |" in text
    assert "living_room / probe / dino_vits16: client total 200.0, server 130.0" in text
    # Server stages: n=1 is cold; warm medians of s-2 and s-3.
    assert "| dino_vits16 | 3 | 14.20 / 79.10 / 26.40 / 4.80 | 4.2 (4.2–4.3, n=2) |" in text
    assert "| real | 3 | 72.0 (71.0–72.0, n=3) | 30.0 | 1 |" in text
    assert "| slow (mock) | 1 | 71.8 (n=1) | 15.0 | 0 |" in text
    assert "| UIPreview | left:ax_button | 1 | 30.0 | 30.0 |" in text
    assert "- App start to first frame: 2100" in text and "- Launcher → UIPreview: 850.0" in text
    assert "first camera frame 1500 ms after entering" in text
    assert "1 of 3 probes moved more than 5 cm" in text
    assert "| dino_vits16 | 2 | 1 | 0.960 (0.950–0.970, n=2) | 0.810 | 7×1, 8×2 |" in text
    assert "- probe_failed: 1" in text and "- trigger_ignored: 1" in text and "2500.0 (n=1) ms" in text


def test_main_writes_the_output_file(tmp_path):
    from tools.summarize_session import main

    folder = _folder(tmp_path)
    main([str(folder), "--output", str(folder / "summary.md")])
    assert (folder / "summary.md").read_text().startswith("# Lab session summary")
