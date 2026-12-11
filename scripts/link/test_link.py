# link.sh のテスト。一時フォルダを dotfiles と HOME に見立てて、本物の link.sh を動かす。
# 実行は python3 -B -m unittest discover -s ~/.dotfiles/scripts/link -v です。
from __future__ import annotations

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent / "link.sh"


class LinkSh(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.dotfiles = self.root / "dotfiles"
        self.home = self.root / "home"
        (self.dotfiles / "pkg" / ".config" / "app").mkdir(parents=True)
        (self.dotfiles / "pkg" / ".config" / "app" / "conf").write_text("正本\n", encoding="utf-8")
        self.home.mkdir()
        self.dest = self.home / ".config" / "app" / "conf"
        self.src = self.dotfiles / "pkg" / ".config" / "app" / "conf"

    def link(self) -> subprocess.CompletedProcess[str]:
        env = {**os.environ, "HOME": str(self.home), "DOTFILES_DIR": str(self.dotfiles)}
        env.pop("XDG_STATE_HOME", None)
        return subprocess.run(
            ["zsh", str(SCRIPT)], env=env, capture_output=True, text=True, check=False
        )

    def put(self, text: str) -> None:
        self.dest.parent.mkdir(parents=True, exist_ok=True)
        self.dest.write_text(text, encoding="utf-8")

    def test_fresh_home_gets_a_link_and_succeeds(self) -> None:
        r = self.link()
        self.assertEqual(r.returncode, 0, r.stdout)
        self.assertIn("OK=1 NG=0", r.stdout)
        self.assertEqual(self.dest.resolve(), self.src)

    def test_real_file_with_same_content_becomes_a_link(self) -> None:
        self.put("正本\n")
        r = self.link()
        self.assertEqual(r.returncode, 0, r.stdout)
        self.assertTrue(self.dest.is_symlink())

    def test_real_file_with_different_content_is_kept_and_fails(self) -> None:
        self.put("取り込む前の変更\n")
        r = self.link()
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("NG=1", r.stdout)
        self.assertFalse(self.dest.is_symlink())
        self.assertEqual(self.dest.read_text(encoding="utf-8"), "取り込む前の変更\n")

    def test_link_to_somewhere_else_is_replaced(self) -> None:
        other = self.root / "other"
        other.write_text("別の物\n", encoding="utf-8")
        self.dest.parent.mkdir(parents=True)
        self.dest.symlink_to(other)
        r = self.link()
        self.assertEqual(r.returncode, 0, r.stdout)
        self.assertEqual(self.dest.resolve(), self.src)
        self.assertEqual(other.read_text(encoding="utf-8"), "別の物\n")

    def test_link_to_a_removed_dotfiles_file_is_pruned(self) -> None:
        self.assertEqual(self.link().returncode, 0)
        self.src.unlink()
        r = self.link()
        self.assertEqual(r.returncode, 0, r.stdout)
        self.assertIn("PRUNED=1", r.stdout)
        self.assertFalse(self.dest.is_symlink())

    def test_pycache_is_not_linked_but_the_file_next_to_it_is(self) -> None:
        cache = self.dotfiles / "pkg" / ".config" / "app" / "__pycache__"
        cache.mkdir()
        (cache / "conf.cpython-39.pyc").write_bytes(b"\x00")
        nested = self.dotfiles / "pkg" / "bin" / "tool" / "__pycache__"
        nested.mkdir(parents=True)
        (nested / "x.pyc").write_bytes(b"\x00")
        (self.dotfiles / "pkg" / "bin" / "tool" / "tool.py").write_text("print()\n", encoding="utf-8")
        r = self.link()
        self.assertEqual(r.returncode, 0, r.stdout)
        self.assertIn("OK=2 NG=0", r.stdout)
        self.assertTrue((self.home / "bin" / "tool" / "tool.py").is_symlink())
        self.assertFalse((self.home / ".config" / "app" / "__pycache__").exists())
        self.assertFalse((self.home / "bin" / "tool" / "__pycache__").exists())

    def test_excluded_folders_are_not_linked(self) -> None:
        (self.dotfiles / "docs").mkdir()
        (self.dotfiles / "docs" / "note.md").write_text("x", encoding="utf-8")
        self.assertEqual(self.link().returncode, 0)
        self.assertFalse((self.home / "note.md").exists())


if __name__ == "__main__":
    unittest.main()
