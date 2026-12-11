# bin/wt のテスト。本物の git で一時リポジトリを作り、本物の wt を動かす。
# 実行は python3 -B -m unittest discover -s ~/.dotfiles/scripts -v です。
from __future__ import annotations

import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

WT = Path(__file__).resolve().parent.parent / "bin" / "bin" / "wt"
GIT_ENV = {
    "GIT_AUTHOR_NAME": "t",
    "GIT_AUTHOR_EMAIL": "t@example.com",
    "GIT_COMMITTER_NAME": "t",
    "GIT_COMMITTER_EMAIL": "t@example.com",
}


class WtTest(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.main = self.root / "repo"
        self.main.mkdir()
        self.worktrees = self.root / "wts"
        self.env = {**os.environ, **GIT_ENV, "WT_ROOT": str(self.worktrees)}
        self.git("init", "-q", "-b", "main")
        self.git("commit", "-q", "--allow-empty", "-m", "first")

    def git(self, *args: str, cwd: Path | None = None) -> str:
        r = subprocess.run(
            ["git", *args], cwd=cwd or self.main, env=self.env, capture_output=True, text=True, check=True
        )
        return r.stdout

    def wt(self, *args: str, cwd: Path | None = None) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            ["sh", str(WT), *args], cwd=cwd or self.main, env=self.env, capture_output=True, text=True, check=False
        )

    def recipe(self, text: str) -> None:
        (self.main / ".wt.sh").write_text(text, encoding="utf-8")

    def folder(self, name: str) -> Path:
        return self.worktrees / "repo" / name

    # --- 通る ---
    def test_new_creates_a_worktree_and_returns_branch_and_path_as_json(self) -> None:
        r = self.wt("new", "feat/x")
        self.assertEqual(r.returncode, 0, r.stderr)
        info = json.loads(r.stdout)
        self.assertEqual(info, {"branch": "feat/x", "path": str(self.folder("feat-x"))})
        self.assertTrue(self.folder("feat-x").is_dir())

    def test_setup_can_add_keys_to_the_json(self) -> None:
        self.recipe('wt_setup() { echo installing; echo "wt-info: url=http://localhost:3000"; }\n')
        info = json.loads(self.wt("new", "feat/x").stdout)
        self.assertEqual(info["url"], "http://localhost:3000")
        self.assertEqual(json.loads(self.wt("ls").stdout), [info])

    def test_ls_lists_worktrees_and_path_finds_them(self) -> None:
        self.wt("new", "feat/x")
        listed = json.loads(self.wt("ls").stdout)
        self.assertEqual([w["branch"] for w in listed], ["feat/x"])
        self.assertEqual(self.wt("path", "feat/x").stdout.strip(), str(self.folder("feat-x")))

    def test_path_of_the_branch_open_in_main_is_the_main_checkout(self) -> None:
        self.assertEqual(self.wt("path", "main").stdout.strip(), str(self.main))

    def test_works_from_inside_a_worktree(self) -> None:
        self.wt("new", "feat/x")
        r = self.wt("ls", cwd=self.folder("feat-x"))
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual([w["branch"] for w in json.loads(r.stdout)], ["feat/x"])

    def test_rm_removes_the_worktree_and_a_branch_with_nothing_to_lose(self) -> None:
        self.wt("new", "feat/x")
        r = self.wt("rm", "feat/x")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertFalse(self.folder("feat-x").exists())
        self.assertEqual(self.git("branch", "--list", "feat/x"), "")

    def test_rm_keeps_a_branch_that_has_commits_nowhere_else(self) -> None:
        self.wt("new", "feat/x")
        self.git("commit", "-q", "--allow-empty", "-m", "only here", cwd=self.folder("feat-x"))
        r = self.wt("rm", "feat/x")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("残しました", r.stderr)
        self.assertIn("feat/x", self.git("branch", "--list", "feat/x"))

    def test_teardown_runs_before_removal(self) -> None:
        marker = self.root / "torn-down"
        self.recipe(f'wt_teardown() {{ git branch --show-current > "{marker}"; }}\n')
        self.wt("new", "feat/x")
        self.assertEqual(self.wt("rm", "feat/x").returncode, 0)
        self.assertEqual(marker.read_text(encoding="utf-8").strip(), "feat/x")

    # --- 止まる ---
    def test_stops_outside_a_git_repository(self) -> None:
        outside = self.root / "plain"
        outside.mkdir()
        r = self.wt("ls", cwd=outside)
        self.assertEqual(r.returncode, 1)
        self.assertIn("git リポジトリの中で実行してください", r.stderr)

    def test_stops_with_usage_when_arguments_are_wrong(self) -> None:
        for args in (("new",), ("new", "-b"), ("new", "a", "b"), ("rm",), ("path",), ("nonsense",)):
            r = self.wt(*args)
            self.assertEqual(r.returncode, 1, args)
            self.assertNotEqual(r.stderr.strip(), "", args)

    def test_stops_when_the_branch_already_has_a_worktree(self) -> None:
        self.wt("new", "feat/x")
        r = self.wt("new", "feat/x")
        self.assertEqual(r.returncode, 1)
        self.assertIn("もうあります", r.stderr)

    def test_stops_when_two_branches_would_share_a_folder_name(self) -> None:
        self.wt("new", "feat/x")
        r = self.wt("new", "feat-x")
        self.assertEqual(r.returncode, 1)
        self.assertIn("もう使われています", r.stderr)
        self.assertEqual(self.git("branch", "--list", "feat-x"), "")

    def test_rm_stops_on_uncommitted_changes_unless_forced(self) -> None:
        self.wt("new", "feat/x")
        (self.folder("feat-x") / "dirty.txt").write_text("x", encoding="utf-8")
        r = self.wt("rm", "feat/x")
        self.assertEqual(r.returncode, 1)
        self.assertIn("未コミットの変更があります", r.stderr)
        self.assertTrue(self.folder("feat-x").is_dir())
        self.assertEqual(self.wt("rm", "-f", "feat/x").returncode, 0)
        self.assertFalse(self.folder("feat-x").exists())

    def test_rm_and_path_stop_for_an_unknown_branch(self) -> None:
        for args in (("rm", "nope"), ("path", "nope")):
            r = self.wt(*args)
            self.assertEqual(r.returncode, 1, args)
            self.assertIn("worktree がありません", r.stderr)

    def test_failing_setup_stops_and_keeps_the_worktree(self) -> None:
        self.recipe("wt_setup() { echo boom >&2; return 1; }\n")
        r = self.wt("new", "feat/x")
        self.assertEqual(r.returncode, 1)
        self.assertIn("セットアップに失敗しました", r.stderr)
        self.assertTrue(self.folder("feat-x").is_dir())

    def test_failing_teardown_stops_unless_forced(self) -> None:
        self.recipe("wt_teardown() { return 1; }\n")
        self.wt("new", "feat/x")
        r = self.wt("rm", "feat/x")
        self.assertEqual(r.returncode, 1)
        self.assertIn("後始末に失敗しました", r.stderr)
        self.assertTrue(self.folder("feat-x").is_dir())
        self.assertEqual(self.wt("rm", "-f", "feat/x").returncode, 0)


if __name__ == "__main__":
    unittest.main()
