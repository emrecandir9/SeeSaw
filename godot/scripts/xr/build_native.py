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
    shutil.copytree(source, stage, ignore=shutil.ignore_patterns(
        ".godot", "android", "export_presets.cfg", "*.apk", "*.idsig", "__pycache__"))
    android = stage / "android"
    android.mkdir()
    (android / ".gdignore").write_text("")
    (android / ".build_version").write_text(templates.name)
    with zipfile.ZipFile(templates / "android_source.zip") as archive:
        archive.extractall(android / "build")
    preset = f'''[preset.0]
name="Meta Quest"
platform="Android"
runnable=true
export_filter="all_resources"
script_export_mode=2

[preset.0.options]
custom_template/debug="{(templates / 'android_debug.apk').as_posix()}"
custom_template/release="{(templates / 'android_release.apk').as_posix()}"
gradle_build/use_gradle_build=true
architectures/armeabi-v7a=false
architectures/arm64-v8a=true
architectures/x86=false
architectures/x86_64=false
package/unique_name="com.seesaw.integration"
package/name="SeeSaw Integration"
package/signed=true
xr_features/xr_mode=1
screen/immersive_mode=true
permissions/internet=true
'''
    (stage / "export_presets.cfg").write_text(preset, encoding="utf-8")
    godot = str(args.godot.resolve())
    subprocess.run([godot, "--headless", "--path", str(stage), "--editor", "--import", "--quit"], check=True)
    output = args.output.resolve()
    if output.exists():
        parser.error("--output already exists; choose a fresh APK path")
    output.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run([godot, "--headless", "--path", str(stage), "--export-debug", "Meta Quest", str(output), "--quit"], check=True)
    if not output.is_file():
        raise RuntimeError("Godot did not produce the APK; inspect the export log")
    print(output)


if __name__ == "__main__":
    main()
