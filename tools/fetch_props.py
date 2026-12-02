"""Download the CC0 props used by the demo scenes from Poly Haven into godot/assets/props.

    python tools/fetch_props.py              # download what is missing (1k textures)
    python tools/fetch_props.py --dry-run    # print the download size only
    python tools/fetch_props.py --resolution 2k

Poly Haven models are CC0 (public domain): no attribution is required, but the author names are kept in
godot/assets/props/CREDITS.md. Only the Python standard library is used. Set TEMP/TMP to a folder
on the project drive first if the system drive is short of space; nothing here writes outside the target folder.
"""

import argparse
import json
import sys
import urllib.request
from pathlib import Path

API = "https://api.polyhaven.com"
TARGET = Path(__file__).resolve().parent.parent / "godot" / "assets" / "props"

# Scene -> props. The layout (where each one goes) lives in godot/scripts/overlay/scene_layouts.gd.
SCENES = {
    "living_room": [
        "Sofa_01", "sofa_02", "modern_arm_chair_01", "mid_century_lounge_chair", "modern_coffee_table_01",
        "modern_wooden_cabinet", "Shelf_01", "Television_01", "potted_plant_04", "planter_box_03",
        "ceramic_vase_01", "ceramic_vase_03", "modern_ceiling_lamp_01", "side_table_01",
        "fancy_picture_frame_01", "hanging_picture_frame_01", "desk_lamp_arm_01", "mantel_clock_01",
    ],
    "saloon": [
        "bar_chair_round_01", "round_wooden_table_02", "round_wooden_table_01", "painted_wooden_chair_01",
        "painted_wooden_chair_02", "painted_wooden_table", "painted_wooden_cabinet_02", "Barrel_01",
        "Barrel_02", "barrel_03", "CashRegister_01", "Lantern_01", "lantern_chandelier_01",
        "hanging_picture_frame_02", "bull_head", "Ukulele_01", "brass_goblets",
        "brass_pot_01", "WoodenTable_01", "folding_wooden_stool",
    ],
    "street": [
        "concrete_road_barrier_02", "barrel_stove", "metal_trash_can", "fire_hydrant", "modular_street_seating",
        "rollershutter_door", "rollershutter_window_02", "large_castle_door", "korean_public_payphone_01",
        "boombox", "rusted_wheel_rim_01", "WetFloorSign_01", "cardboard_box_01",
        "hanging_industrial_lamp", "industrial_wall_lamp", "modular_industrial_pipes_01", "portable_generator",
    ],
}


def get_json(url: str):
    request = urllib.request.Request(url, headers={"User-Agent": "seesaw-fetch-props"})
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.load(response)


def download(url: str, destination: Path) -> None:
    """Write to a .part file and rename it when complete, so an interrupted run never leaves a half file."""
    destination.parent.mkdir(parents=True, exist_ok=True)
    partial = destination.with_name(destination.name + ".part")
    request = urllib.request.Request(url, headers={"User-Agent": "seesaw-fetch-props"})
    with urllib.request.urlopen(request, timeout=120) as response, open(partial, "wb") as handle:
        while chunk := response.read(1 << 16):
            handle.write(chunk)
    partial.replace(destination)


def plan(asset: str, resolution: str) -> tuple[dict, int]:
    files = get_json(f"{API}/files/{asset}")["gltf"][resolution]["gltf"]
    total = files["size"] + sum(item["size"] for item in files["include"].values())
    return files, total


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--resolution", default="1k")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    info = get_json(f"{API}/assets?t=models")
    credits = []
    grand_total = 0
    seen = set()
    for scene, assets in SCENES.items():
        for asset in assets:
            if asset in seen:
                continue
            seen.add(asset)
            files, size = plan(asset, args.resolution)
            grand_total += size
            authors = ", ".join(info[asset]["authors"].keys())
            credits.append((asset, info[asset]["name"], authors, scene))
            folder = TARGET / asset
            main_file = folder / Path(files["url"]).name
            print(f"{asset:32s} {size / 1e6:6.2f} MB  {scene}")
            if args.dry_run:
                continue
            # Fetch whatever is missing: the .gltf and every file it includes (textures, .bin).
            wanted = [(files["url"], main_file)] + [(item["url"], folder / relative) for relative, item in files["include"].items()]
            for url, destination in wanted:
                if not destination.exists():
                    download(url, destination)
    print(f"total {grand_total / 1e6:.1f} MB for {len(seen)} props at {args.resolution}")
    if not args.dry_run:
        lines = [
            "# Prop credits",
            "",
            "All props are CC0 1.0 (public domain) models from [Poly Haven](https://polyhaven.com/models). No attribution is",
            "required; the authors are listed because they deserve the credit. Downloaded by `tools/fetch_props.py`.",
            "",
            "| Asset | Name | Author | First used in |",
            "| --- | --- | --- | --- |",
        ]
        lines += [f"| [{a}](https://polyhaven.com/a/{a}) | {n} | {u} | {s} |" for a, n, u, s in sorted(credits)]
        (TARGET / "CREDITS.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
