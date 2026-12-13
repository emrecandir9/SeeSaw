#!/usr/bin/env python3
"""Recompute the numbers in README.md from the raw probe lines (standard library only).

    python summarize_probes.py            # run from this folder; reads probes-session1.log and probes-video2.csv

Session 1 line ranges come from markers.txt: line 1 = second probe of the first app session (excluded, slower),
lines 2-34 lens off, line 35 outlier (capture 25 s), lines 36-37 lens on during a screen recording (excluded),
lines 38-69 lens on. The bootstrap resamples probes with a fixed seed (10000 draws) for a 95 % interval on the
difference of medians (lens on minus lens off)."""
import csv, pathlib, random, re, statistics as st

here = pathlib.Path(__file__).resolve().parent
PAT = re.compile(r"capture_to_submit_ms=([\d.]+) encode_ms=([\d.]+) client_ms=([\d.]+) server_ms=([\d.]+)")

def pct(xs, p):
    xs = sorted(xs); k = (len(xs) - 1) * p; f = int(k); c = min(f + 1, len(xs) - 1)
    return xs[f] + (xs[c] - xs[f]) * (k - f)

def metrics(rows):  # rows: (cap, enc, cli, srv)
    return {"Press to result (capture to submit + client)": [r[0] + r[2] for r in rows],
            "Capture to submit": [r[0] for r in rows], "Client total": [r[2] for r in rows],
            "Server total": [r[3] for r in rows], "Network (client - server)": [r[2] - r[3] for r in rows],
            "JPEG encode": [r[1] for r in rows]}

def table(title, rows):
    print(f"\n### {title} (n = {len(rows)})\n\n| ms | median | IQR | p90 | min - max |\n| --- | --- | --- | --- | --- |")
    for name, xs in metrics(rows).items():
        print(f"| {name} | {st.median(xs):.1f} | {pct(xs,.25):.1f} - {pct(xs,.75):.1f} | {pct(xs,.9):.1f} | {min(xs):.1f} - {max(xs):.1f} |")

lines = [PAT.search(l) for l in (here / "probes-session1.log").read_text().splitlines()]
rows = [tuple(float(g) for g in m.groups()) for m in lines]
assert len(rows) == 69
off, on = rows[1:34], rows[37:69]
print("# Recomputed from the raw logs\n\nSession 1 (adb logcat, lens state from reply size).")
table("Session 1, lens off, model A only", off)
table("Session 1, lens on, models A and B", on)

rng = random.Random(0)
print("\n### Lens on minus lens off, session 1: difference of medians, 95 % bootstrap interval\n\n| ms | difference | 95 % interval |\n| --- | --- | --- |")
for name in metrics(off):
    a, b = metrics(off)[name], metrics(on)[name]
    d = st.median(b) - st.median(a)
    bs = sorted(st.median(rng.choices(b, k=len(b))) - st.median(rng.choices(a, k=len(a))) for _ in range(10000))
    print(f"| {name} | {d:+.1f} | {bs[250]:+.1f} to {bs[9749]:+.1f} |")

v = list(csv.DictReader(open(here / "probes-video2.csv")))
print("\nSession 2 (script log, during a headset screen recording; not used above).")
warm = [r for r in v[1:] if float(r["capture_to_submit_ms"]) < 1000 and r["lens"] == "off"]
table("Session 2, lens off, excluding the first probe and the 11 s capture outlier", [(float(r["capture_to_submit_ms"]), float(r["encode_ms"]), float(r["client_ms"]), float(r["server_ms"])) for r in warm])
