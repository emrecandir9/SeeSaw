"""The acceptance runner must fail closed and retain the evidence needed to debug CI."""
from contextlib import redirect_stdout
import io
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from test_g3 import run_check


class RunnerTest(unittest.TestCase):
    def run_result(self, result, expected=None):
        with tempfile.TemporaryDirectory() as folder, redirect_stdout(io.StringIO()) as console:
            output = Path(folder)
            with patch("test_g3.subprocess.run", return_value=result):
                record = run_check("probe", ["godot"], output, os.environ, expected=expected)
            return record, (output / "probe.log").read_text(), console.getvalue()

    def test_script_error_fails_even_with_zero_exit(self):
        record, log, console = self.run_result(subprocess.CompletedProcess([], 0, "hello\n", "SCRIPT ERROR: bad call\n"))
        self.assertFalse(record["passed"])
        self.assertIn("SCRIPT ERROR: bad call", log)
        self.assertIn("SCRIPT ERROR: bad call", console)

    def test_success_marker_is_required(self):
        record, _, _ = self.run_result(subprocess.CompletedProcess([], 0, "startup only", ""), expected="PASS")
        self.assertFalse(record["passed"])

    def test_process_failure_cannot_pass_with_success_text(self):
        record, _, _ = self.run_result(subprocess.CompletedProcess([], 1, "PASS", ""), expected="PASS")
        self.assertFalse(record["passed"])

    def test_skip_is_distinct_from_pass(self):
        record, _, console = self.run_result(subprocess.CompletedProcess([], 0, "SKIPPED: props missing", ""))
        self.assertTrue(record["skipped"])
        self.assertIn("SKIP", console)

    def test_timeout_keeps_partial_output(self):
        with tempfile.TemporaryDirectory() as folder, redirect_stdout(io.StringIO()) as console:
            with patch("test_g3.subprocess.run", side_effect=subprocess.TimeoutExpired([], 2, output=b"last probe\n", stderr=b"detail\n")):
                record = run_check("slow", [], Path(folder), os.environ, timeout=2)
            self.assertFalse(record["passed"])
            self.assertIn("last probe\ndetail", (Path(folder) / "slow.log").read_text())
            self.assertIn("last probe", console.getvalue())

    def test_missing_executable_has_a_report(self):
        with tempfile.TemporaryDirectory() as folder, redirect_stdout(io.StringIO()):
            with patch("test_g3.subprocess.run", side_effect=FileNotFoundError("godot missing")):
                record = run_check("missing", [], Path(folder), os.environ)
            self.assertFalse(record["passed"])
            self.assertIn("godot missing", (Path(folder) / "missing.log").read_text())


if __name__ == "__main__":
    unittest.main()
