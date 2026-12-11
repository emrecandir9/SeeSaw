"""Verify that staging preserves the merged Quest preset and vendor Android payload."""
import importlib.util
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile


class NativeStagingTest(unittest.TestCase):
    def test_vendor_payload_and_quest_feature_survive_staging(self):
        script = Path(__file__).with_name("build_native.py")
        spec = importlib.util.spec_from_file_location("seesaw_native_build", script)
        builder = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(builder)
        preset = (script.parents[2] / "export_presets.cfg").read_text(encoding="utf-8")
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            source = root / "godot"
            source.mkdir()
            vendor = Path("addons/godotopenxrvendors/.bin/android/template_debug/arm64/libgodotopenxrvendors.so")
            (source / vendor).parent.mkdir(parents=True)
            (source / vendor).write_bytes(b"vendor Android payload")
            (source / "project.godot").write_text("config_version=5")
            (source / "export_presets.cfg").write_text(preset)
            (source / "android").mkdir()
            (source / "android/stale-build").write_text("must not be copied")
            templates = root / "4.7.2.stable"
            templates.mkdir()
            with zipfile.ZipFile(templates / "android_source.zip", "w") as archive:
                archive.writestr("build.gradle", "// fixture")
            for name in ["android_debug.apk", "android_release.apk"]:
                (templates / name).write_bytes(b"template fixture")
            stage, output = root / "stage", root / "test.apk"

            def export(command, check):
                if "--export-debug" in command:
                    self.assertEqual(command[command.index("--export-debug") + 1], "SeeSaw Quest")
                    output.write_bytes(b"export fixture")

            with patch.object(builder, "__file__", str(source / "scripts/xr/build_native.py")), \
                    patch.object(builder.subprocess, "run", side_effect=export), \
                    patch.object(sys, "argv", ["build_native.py", "--godot", str(root / "godot.exe"),
                                             "--templates", str(templates), "--stage", str(stage), "--output", str(output)]):
                builder.main()
            self.assertEqual((stage / vendor).read_bytes(), b"vendor Android payload")
            self.assertFalse((stage / "android/stale-build").exists())
            self.assertTrue((stage / "android/build/build.gradle").exists())
            staged_preset = (stage / "export_presets.cfg").read_text()
            for setting in ['custom_features="seesaw_quest"', 'package/unique_name="org.seesaw.quest"',
                            "xr_features/enable_meta_plugin=true", "permissions/internet=true", "permissions/camera=true"]:
                self.assertIn(setting, staged_preset)
            self.assertIn(templates.resolve().as_posix(), staged_preset)
            self.assertEqual((source / "export_presets.cfg").read_text(), preset)
            self.assertTrue((source / "android/stale-build").exists())


if __name__ == "__main__":
    unittest.main()
