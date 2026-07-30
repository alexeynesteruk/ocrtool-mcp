#!/usr/bin/env python3

import importlib.util
import pathlib
import sys
import unittest
from unittest import mock


SCRIPT_PATH = (
    pathlib.Path(__file__).resolve().parents[2]
    / "skill"
    / "ocr-workflow"
    / "scripts"
    / "run_ocr.py"
)
SPEC = importlib.util.spec_from_file_location("ocr_workflow_run_ocr", SCRIPT_PATH)
RUN_OCR = importlib.util.module_from_spec(SPEC)
assert SPEC.loader is not None
SPEC.loader.exec_module(RUN_OCR)


class SkillRunnerTests(unittest.TestCase):
    def test_default_language_is_english(self):
        with mock.patch.object(sys, "argv", ["run_ocr.py", "--image-path", "test.png"]):
            args = RUN_OCR.parse_args()

        self.assertEqual(args.lang, "en")

    def test_path_binary_precedes_repo_builds(self):
        with mock.patch.dict("os.environ", {}, clear=True), mock.patch.object(
            RUN_OCR.shutil, "which", return_value="/usr/local/bin/ocrtool-mcp"
        ), mock.patch.object(
            RUN_OCR.Path, "is_file", return_value=True
        ):
            resolved = RUN_OCR.resolve_binary(None)

        self.assertEqual(resolved, "/usr/local/bin/ocrtool-mcp")


if __name__ == "__main__":
    unittest.main()
