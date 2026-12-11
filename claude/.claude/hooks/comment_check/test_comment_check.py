from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HOOK = Path(__file__).resolve().parent / "comment_check.py"


def run(tool_name: str, tool_input: dict, tool_response: dict | None = None) -> dict | None:
    hook = {"tool_name": tool_name, "tool_input": tool_input, "tool_response": tool_response or {}}
    r = subprocess.run(
        [sys.executable, str(HOOK)], input=json.dumps(hook), capture_output=True, text=True, check=True
    )
    assert not r.stderr, r.stderr
    return json.loads(r.stdout) if r.stdout else None


def edit(path: str, old: str, new: str) -> dict | None:
    return run("Edit", {"file_path": path, "old_string": old, "new_string": new})


def write(path: str, content: str, original: str | None = None) -> dict | None:
    return run("Write", {"file_path": path, "content": content}, {"originalFile": original})


class CommentCheckTest(unittest.TestCase):
    def test_edit_that_adds_a_comment_is_blocked_and_names_the_line(self) -> None:
        out = edit("/x/a.py", "x = 1", "# 一時的な回避策\nx = 1")
        self.assertEqual(out["decision"], "block")
        self.assertIn("- # 一時的な回避策", out["reason"])
        self.assertTrue(out["reason"].startswith("【hook comment_check】"))
        self.assertIn("（hook comment_check の指摘で直す）", out["reason"])
        self.assertEqual(out["systemMessage"], "【hook comment_check】足されたコメント 1 行を差し戻した")

    def test_each_language_has_its_own_marker(self) -> None:
        cases = {
            "a.sh": "# 説明",
            "a.rb": "  # 説明",
            "a.ts": "// 説明",
            "a.tsx": "{/* 説明 */}",
            "a.js": "/**\n * 説明\n */",
            "a.lua": "-- 説明",
        }
        for name, comment in cases.items():
            with self.subTest(name):
                self.assertIsNotNone(edit(f"/x/{name}", "", comment))

    def test_rewording_an_existing_comment_is_blocked(self) -> None:
        self.assertIsNotNone(edit("/x/a.py", "# 古い説明", "# 新しい説明"))

    def test_write_of_a_new_file_with_a_comment_is_blocked(self) -> None:
        self.assertIsNotNone(write("/x/a.py", "#!/usr/bin/env python3\n# 説明\n"))

    def test_write_blocks_only_the_comment_that_was_not_there(self) -> None:
        out = write("/x/a.py", "# 前からある\n# 足した\n", original="# 前からある\n")
        self.assertIn("足した", out["reason"])
        self.assertNotIn("前からある", out["reason"])

    def test_file_without_extension_is_judged_by_its_shebang(self) -> None:
        self.assertIsNotNone(write("/x/wt", "#!/bin/sh\n# 説明\n"))
        with tempfile.TemporaryDirectory() as tmp:
            script = Path(tmp) / "wt"
            script.write_text("#!/usr/bin/env zsh\n", encoding="utf-8")
            self.assertIsNotNone(edit(str(script), "", "# 説明"))

    def test_code_without_comments_passes(self) -> None:
        self.assertIsNone(edit("/x/a.py", "x = 1", "x = 2  \nurl = 'http://example.com'"))

    def test_keeping_moving_or_deleting_a_comment_passes(self) -> None:
        self.assertIsNone(edit("/x/a.py", "# 説明\nx = 1", "if y:\n    # 説明\n    x = 2"))
        self.assertIsNone(edit("/x/a.py", "# 説明\nx = 1", "x = 1"))
        self.assertIsNone(write("/x/a.py", "# 説明\n", original="# 説明\n"))

    def test_shebang_tool_directives_examples_and_reasons_pass(self) -> None:
        cases = {
            "a.sh": ["#!/bin/sh", "# shellcheck disable=SC2086", "# 例: ~/work/toypo-api"],
            "a.py": ["x = 1", "# type: ignore", "# noqa: E501", "# -*- coding: utf-8 -*-"],
            "a.rb": ["# frozen_string_literal: true", "# rubocop:disable Style/Foo"],
            "a.ts": [
                "// eslint-disable-next-line",
                "/* eslint-disable */",
                "{/* @ts-expect-error */}",
                '/// <reference types="vite/client" />',
                "// 理由: Safari は 100vh にツールバーを含める",
            ],
        }
        for name, lines in cases.items():
            with self.subTest(name):
                self.assertIsNone(edit(f"/x/{name}", "", "\n".join(lines)))

    def test_documents_and_config_are_ignored(self) -> None:
        for name in ["a.md", "a.json", "a.yml", "a.toml", ".gitconfig", "Brewfile"]:
            with self.subTest(name):
                self.assertIsNone(write(f"/x/{name}", "# 見出し\n// 説明\n"))


if __name__ == "__main__":
    unittest.main()
