"""Stage a native debug export without changing another owner's files or local presets.

Godot's editor must already have the Android SDK and Java SDK configured.
Example: python build_native.py --godot GODOT_EXE --templates TEMPLATES_DIR
         --stage NEW_DIRECTORY --output SeeSaw-integration.apk
"""
import argparse
from pathlib import Path
import shutil
import subprocess
import zipfile
import re


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", type=Path, required=True)
    parser.add_argument("--templates", type=Path, required=True)
    parser.add_argument("--stage", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    source = Path(__file__).resolve().parents[2]
    stage = args.stage.resolve()
    templates = args.templates.resolve()
    if stage.exists() or stage.is_relative_to(source):
        parser.error("--stage must be a new directory outside the source project")
    for name in ("android_source.zip", "android_debug.apk", "android_release.apk"):
        if not (templates / name).is_file():
            parser.error(f"Missing template: {templates / name}")
    def stage_ignore(folder, names):
        excluded = set(shutil.ignore_patterns(".godot", "*.apk", "*.idsig", "__pycache__")(folder, names))
        if Path(folder).resolve() == source.resolve():
            excluded.update({"android", "export_presets.cfg"} & set(names))
        return excluded

    # Only skip the project's generated Android build, not the vendor's .bin/android libraries.
    shutil.copytree(source, stage, ignore=stage_ignore)
    android = stage / "android"
    android.mkdir()
    (android / ".gdignore").write_text("")
    (android / ".build_version").write_text(templates.name)
    with zipfile.ZipFile(templates / "android_source.zip") as archive:
        archive.extractall(android / "build")
    # Preserve the reviewed Quest custom feature, Meta plugin, permissions and package ID.
    # seesaw_quest controls OpenXR startup; a generic Android preset silently starts flat.
    preset = (source / "export_presets.cfg").read_text(encoding="utf-8")
    for mode in ("debug", "release"):
        preset = re.sub(rf'^custom_template/{mode}=".*"$',
                        lambda _match: f'custom_template/{mode}="{(templates / f"android_{mode}.apk").as_posix()}"',
                        preset, flags=re.MULTILINE)
    (stage / "export_presets.cfg").write_text(preset, encoding="utf-8")
    godot = str(args.godot.resolve())
    subprocess.run([godot, "--headless", "--path", str(stage), "--editor", "--import", "--quit"], check=True)
    output = args.output.resolve()
    if output.exists():
        parser.error("--output already exists; choose a fresh APK path")
    output.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run([godot, "--headless", "--path", str(stage), "--export-debug", "SeeSaw Quest", str(output), "--quit"], check=True)
    if not output.is_file():
        raise RuntimeError("Godot did not produce the APK; inspect the export log")
    print(output)


if __name__ == "__main__":
    main()
