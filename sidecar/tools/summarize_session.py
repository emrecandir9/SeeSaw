"""Summarize a lab session folder into the tables for docs/testing.md (docs/lab-session.md).

Reads, from one folder made by `tools/quest.sh session-start` / `session-end`:
  session.txt      the headset, app, machine and GPU (written by session-start)
  *.log            the app's Godot logs (`seesaw …` lines from SeeSawLabLog and ProbeClient)
  sidecar*.log     the sidecar's logs (`request …`, `stages …`, startup lines); a log whose startup says
                   mode=mock is the slow-backend run for A10 and is kept out of the latency tables
old-logs/ is ignored (logs from before the session).

    python sidecar/tools/summarize_session.py reports/lab/<session> [--output summary.md]

Standard library only, so it runs anywhere Python 3.10+ does.
"""

from __future__ import annotations

import argparse
import re
import statistics
from collections import Counter, defaultdict
from pathlib import Path

STAGES = ("encode", "cluster", "featup", "assign", "match")


def fields(text: str) -> dict[str, str]:
    """key=value pairs of one log line (values have no spaces)."""
    return dict(re.findall(r"(\w+)=(\S*)", text))


def number(value: str | None) -> float | None:
    try:
        return float(value) if value not in (None, "", "-") else None
    except ValueError:
        return None


def spread(values: list[float], digits: int = 1) -> str:
    """'median (min–max, n)' or '–'."""
    values = [v for v in values if v is not None]
    if not values:
        return "–"
    if len(values) == 1:
        return f"{values[0]:.{digits}f} (n=1)"
    return f"{statistics.median(values):.{digits}f} ({min(values):.{digits}f}–{max(values):.{digits}f}, n={len(values)})"


class Session:
    def __init__(self) -> None:
        self.header: list[str] = []
        self.app: dict[str, str] = {}
        self.refresh: list[str] = []
        self.startup: str | None = None
        self.scenes: list[dict[str, str]] = []
        self.slow_frames: list[dict[str, str]] = []
        self.events: list[dict[str, str]] = []
        self.probes: dict[str, dict[str, str]] = {}  # `seesaw probe=` lines by probe ID
        self.done: list[dict[str, str]] = []
        self.sidecar_startup: list[str] = []
        self.requests: list[dict[str, str]] = []
        self.stages: list[dict[str, str]] = []
        self.mock_probes: set[str] = set()

    # --- reading -----------------------------------------------------------------------------------------
    def read_folder(self, folder: Path) -> None:
        if (folder / "session.txt").exists():
            self.header = [line for line in (folder / "session.txt").read_text(encoding="utf-8").splitlines() if line.strip()]
        for path in sorted(folder.glob("*.log")):
            if path.name.startswith("sidecar"):
                self.read_sidecar(path.read_text(encoding="utf-8", errors="replace"))
            else:
                self.read_app(path.read_text(encoding="utf-8", errors="replace"))

    def read_app(self, text: str) -> None:
        for line in text.splitlines():
            if not line.startswith("seesaw "):
                continue
            body = line[len("seesaw "):]
            kind = body.split(" ", 1)[0]
            values = fields(body)
            if kind == "session":
                self.app = values
            elif kind == "xr":
                self.refresh.append(values.get("refresh_hz", "?"))
            elif kind == "startup":
                self.startup = values.get("ms")
            elif kind == "scene":
                self.scenes.append(values)
            elif kind == "slow_frame":
                self.slow_frames.append(values)
            elif kind.startswith("event="):
                self.events.append(values)
            elif kind.startswith("probe="):
                self.probes[values["probe"]] = values
            elif kind == "done":
                self.done.append(values)

    def read_sidecar(self, text: str) -> None:
        mock = "mode=mock" in text
        for line in text.splitlines():
            for marker in ("request ", "stages "):
                at = line.find(marker + "probe=")
                if at >= 0:
                    values = fields(line[at:])
                    if mock:
                        self.mock_probes.add(values.get("probe", ""))
                    elif marker == "request ":
                        self.requests.append(values)
                    else:
                        self.stages.append(values)
            if not mock and re.search(r"(versions |upsampler=|mode=real|warm-up of )", line):
                self.sidecar_startup.append(line.split(": ", 1)[-1].strip())

    # --- tables --------------------------------------------------------------------------------------------
    def is_mock(self, done: dict[str, str]) -> bool:
        return done.get("backend") == "mock" or done.get("probe") in self.mock_probes

    def real_done(self) -> list[dict[str, str]]:
        return [d for d in self.done if not self.is_mock(d)]

    def markdown(self) -> str:
        out = ["# Lab session summary", ""]
        out += self._session()
        out += self._overview()
        out += self._latency()
        out += self._server_stages()
        out += self._frames()
        out += self._loads()
        out += self._movement()
        out += self._colors()
        out += self._reliability()
        return "\n".join(out) + "\n"

    def _session(self) -> list[str]:
        out = ["## Session (test record header)", ""]
        out += [f"- {line}" for line in self.header] or ["- session.txt missing"]
        if self.app:
            out.append(f"- app build: {self.app.get('build', '–')}; Godot {self.app.get('godot', '–')}, "
                       f"renderer {self.app.get('renderer', '–')}, device {self.app.get('device', '–')}, {self.app.get('os', '–')}")
        rates = ", ".join(f"{r} Hz" for r in dict.fromkeys(self.refresh))
        out.append(f"- refresh rate: {rates or 'not reported (desktop, or the log ended first)'}")
        out += [f"- sidecar: `{line}`" for line in dict.fromkeys(self.sidecar_startup)]
        return out + [""]

    def _overview(self) -> list[str]:
        out = ["## Requests", "", "| Mode | Kind | Models | Applied | Discarded |", "| --- | --- | --- | --- | --- |"]
        counts: Counter = Counter()
        for d in self.real_done():
            counts[(d.get("mode", "-"), d.get("kind", "-"), d.get("models", "-"), d.get("outcome", "-"))] += 1
        for mode, kind, models in sorted({key[:3] for key in counts}):
            out.append(f"| {mode} | {kind} | {models} | {counts[(mode, kind, models, 'applied')]} | {counts[(mode, kind, models, 'discarded')]} |")
        failed = [e for e in self.events if e.get("event") == "probe_failed"]
        out += ["", f"Real backend: {len(self.real_done())} finished, {len(failed)} failed (all failures in Reliability below). "
                f"Mock backend (slow-backend run): {sum(1 for d in self.done if self.is_mock(d))} requests, kept out of the latency tables.", ""]
        return out

    def _latency(self) -> list[str]:
        """Client-side times, warm: the first request of each mode is listed apart (cold)."""
        out = ["## Latency on the headset (ms)", "",
               "Median (min–max, n). Network = client total − server total (upload, cable, reply). "
               "The first request after entering a mode is cold and listed apart.", "",
               "| Mode | Kind | Models | Capture→submit | Encode | Network | Server | Client total | Apply | Capture→painted |",
               "| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |"]
        groups: dict[tuple, list] = defaultdict(list)
        cold: list[tuple] = []
        seen_mode: set[str] = set()
        for d in self.real_done():
            probe = self.probes.get(d.get("probe", ""), {})
            client, server = number(probe.get("client_ms")), number(probe.get("server_ms"))
            row = (number(probe.get("capture_to_submit_ms")) if d.get("kind") == "probe" else None,
                   number(probe.get("encode_ms")), client - server if client is not None and server is not None else None,
                   server, client, number(d.get("apply_ms")), number(d.get("capture_to_painted_ms")))
            key = (d.get("mode", "-"), d.get("kind", "-"), d.get("models", "-"))
            if d.get("mode") not in seen_mode:
                seen_mode.add(d.get("mode"))
                cold.append((key, row))
                continue
            groups[key].append(row)
        for key in sorted(groups):
            columns = list(zip(*groups[key]))
            out.append("| " + " | ".join(key) + " | " + " | ".join(spread(list(c)) for c in columns) + " |")
        if cold:
            out += ["", "Cold (first request in each mode):", ""]
            for key, row in cold:
                out.append(f"- {' / '.join(key)}: client total {row[4] if row[4] is not None else '–'}, "
                           f"server {row[3] if row[3] is not None else '–'}, capture→painted {row[6] if row[6] is not None else '–'}")
        return out + [""]

    def _server_stages(self) -> list[str]:
        out = ["## Server stages per model (ms, sidecar log)", "",
               "| Model | Probes | Cold (n=1) encode / cluster / featup / assign | Warm encode | Warm cluster | Warm featup | Warm assign | Warm match |",
               "| --- | --- | --- | --- | --- | --- | --- | --- |"]
        by_model: dict[str, list] = defaultdict(list)
        for s in self.stages:
            by_model[s.get("model", "-")].append(s)
        for model, rows in sorted(by_model.items()):
            first = next((r for r in rows if r.get("n") == "1"), None)
            warm = [r for r in rows if r.get("n") != "1"]
            cold_text = " / ".join(first.get(s, "–") for s in STAGES[:4]) if first else "not in this log"
            out.append(f"| {model} | {len(rows)} | {cold_text} | " + " | ".join(spread([number(r.get(s)) for r in warm]) for s in STAGES) + " |")
        totals = [number(r.get("server_total_ms")) for r in self.requests if r.get("status") == "200"]
        out += ["", f"Server total per request (all models asked): {spread(totals)}.", ""]
        return out

    def _frames(self) -> list[str]:
        out = ["## Frame rate (A10)", "",
               "During = from the trigger until the result is painted; idle = between requests.", "",
               "| Backend | Requests | FPS during | Worst frame during (ms) | Slow frames during | FPS idle | Worst frame idle (ms) |",
               "| --- | --- | --- | --- | --- | --- | --- |"]
        for label, rows in (("real", self.real_done()), ("slow (mock)", [d for d in self.done if self.is_mock(d)])):
            if not rows:
                continue
            slow = sum(int(d["slow_frames"]) for d in rows if d.get("slow_frames", "-").isdigit())
            worst = [number(d.get("worst_frame_ms")) for d in rows]
            idle_worst = [number(d.get("idle_worst_frame_ms")) for d in rows]
            out.append(f"| {label} | {len(rows)} | {spread([number(d.get('fps')) for d in rows])} | "
                       f"{max([w for w in worst if w is not None], default=0):.1f} | {slow} | "
                       f"{spread([number(d.get('idle_fps')) for d in rows])} | {max([w for w in idle_worst if w is not None], default=0):.1f} |")
        if self.slow_frames:
            out += ["", "Slow frames (longer than 1.5 refresh intervals) by the control used just before:", "",
                    "| Scene | Last control | Count | Median (ms) | Longest (ms) |", "| --- | --- | --- | --- | --- |"]
            grouped: dict[tuple, list] = defaultdict(list)
            for f in self.slow_frames:
                grouped[(f.get("scene", "-") or "-", f.get("after", "-"))].append(number(f.get("ms")) or 0.0)
            for (scene, after), values in sorted(grouped.items(), key=lambda item: -len(item[1])):
                out.append(f"| {scene} | {after} | {len(values)} | {statistics.median(values):.1f} | {max(values):.1f} |")
        return out + [""]

    def _loads(self) -> list[str]:
        out = ["## Load times (ms)", "", f"- App start to first frame: {self.startup or '–'}"]
        for s in self.scenes:
            out.append(f"- {s.get('from', '-')} → {s.get('name', '-')}: {s.get('load_ms', '–')} (after {s.get('after', '-')})")
        enter = {s.get("name"): number(s.get("t_ms")) for s in self.scenes}
        for e in self.events:
            if e.get("event") == "room_ready":
                out.append(f"- room ready: {e.get('room', '-')} at {e.get('t_ms', '–')} ms")
            elif e.get("event") == "camera_ready":
                started = enter.get(e.get("scene"))
                delta = number(e.get("t_ms")) - started if started is not None and number(e.get("t_ms")) is not None else None
                out.append(f"- Real world: first camera frame {f'{delta:.0f} ms after entering' if delta is not None else 'at ' + e.get('t_ms', '–') + ' ms'}")
        checks = [number(e.get("ms")) for e in self.events if e.get("event") == "backend_check" and e.get("ok") == "true"]
        failed = sum(1 for e in self.events if e.get("event") == "backend_check" and e.get("ok") != "true")
        out.append(f"- Backend check: {spread(checks)} ms when it answered; {failed} checks failed")
        return out + [""]

    def _movement(self) -> list[str]:
        moved = [(number(d.get("head_move_cm")), number(d.get("head_turn_deg"))) for d in self.real_done() if d.get("kind") == "probe"]
        moved = [m for m in moved if m[0] is not None]
        out = ["## Head movement during a probe (A2)", ""]
        if not moved:
            return out + ["No head data (desktop run, or no probes).", ""]
        big = [m for m in moved if m[0] > 5 or m[1] > 10]
        return out + [f"- Moved: {spread([m[0] for m in moved])} cm; turned: {spread([m[1] for m in moved])} degrees.",
                      f"- {len(big)} of {len(moved)} probes moved more than 5 cm or turned more than 10 degrees between "
                      "capture and paint; each was painted on its saved capture (check the recording for those).", ""]

    def _colors(self) -> list[str]:
        out = ["## Colour matching (A7, sidecar)", "",
               "Similarity of the groups that kept a colour to the groups they took it from (1 = same content).", "",
               "| Model | Matched | Reset | Mean similarity | Lowest similarity | Groups |", "| --- | --- | --- | --- | --- | --- |"]
        by_model: dict[str, list] = defaultdict(list)
        for s in self.stages:
            by_model[s.get("model", "-")].append(s)
        for model, rows in sorted(by_model.items()):
            matched = [r for r in rows if r.get("matched_to", "-") != "-"]
            groups = Counter(r.get("groups", "-") for r in rows)
            out.append(f"| {model} | {len(matched)} | {len(rows) - len(matched)} | "
                       f"{spread([number(r.get('match_sim_mean')) for r in matched], 3)} | "
                       f"{min([number(r.get('match_sim_min')) or 0 for r in matched], default=0):.3f} | "
                       f"{', '.join(f'{g}×{n}' for g, n in sorted(groups.items()))} |")
        return out + [""]

    def _reliability(self) -> list[str]:
        out = ["## Reliability (A11)", ""]
        counts = Counter(e.get("event") for e in self.events)
        for name in ("probe_failed", "fallback", "late_discarded", "trigger_ignored", "recovered"):
            out.append(f"- {name}: {counts.get(name, 0)}")
        reasons = Counter(e.get("reason", "-") for e in self.events if e.get("event") == "probe_failed")
        out += [f"  - failed because {reason.replace('_', ' ')}: {n}" for reason, n in reasons.most_common()]
        recovered = [number(e.get("after_ms")) for e in self.events if e.get("event") == "recovered"]
        if recovered:
            out.append(f"- Time from the first failure to the next result: {spread(recovered)} ms")
        errors = Counter((r.get("status"), r.get("error", "-")) for r in self.requests if r.get("status") != "200")
        out += [f"- sidecar answered {status} {error}: {n}" for (status, error), n in errors.items()]
        return out + [""]


def summarize(folder: Path) -> str:
    session = Session()
    session.read_folder(folder)
    return session.markdown()


def main(argv: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("folder", type=Path, help="session folder (reports/lab/<session>)")
    parser.add_argument("--output", type=Path, help="write the summary here instead of printing it")
    args = parser.parse_args(argv)
    text = summarize(args.folder)
    if args.output:
        args.output.write_text(text, encoding="utf-8")
    else:
        print(text, end="")


if __name__ == "__main__":
    main()
