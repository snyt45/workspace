# herdr-mods.sh のテスト。一時フォルダに偽の mod のリポジトリと偽の herdr-app・open を作り、本物の herdr-mods.sh を動かす。
# 実行は python3 -B -m unittest discover -s ~/.dotfiles/scripts/herdr-mods -v です。
from __future__ import annotations

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "herdr_mods.rb"
GIT_ENV = {
    "GIT_AUTHOR_NAME": "t",
    "GIT_AUTHOR_EMAIL": "t@example.com",
    "GIT_COMMITTER_NAME": "t",
    "GIT_COMMITTER_EMAIL": "t@example.com",
}

# 入れ方: 自分の mod は Herdr が無くても入る。herdr-nvim のように、Herdr が答えないと失敗する物も入れる
INSTALL = """#!/bin/sh
mkdir -p "$HERDR_APP_HOME"
echo run >> "$HERDR_APP_HOME/../runs"
mkdir -p "$HERDR_APP_HOME/mods/own" && echo own > "$HERDR_APP_HOME/mods/own/main.js"
herdr-app status > /dev/null 2>&1 || { echo "open the Herdr app first" >&2; exit 1; }
mkdir -p "$HERDR_APP_HOME/mods/nvim" && echo nvim > "$HERDR_APP_HOME/mods/nvim/main.js"
"""


class HerdrMods(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.app = self.root / "app"
        self.up = self.root / "herdr-is-up"
        self.opened = self.root / "open-was-called"
        fakebin = self.root / "bin"
        fakebin.mkdir()
        self.fake(fakebin / "herdr-app", f'[ -e "{self.up}" ]')
        self.fake(fakebin / "open", f'touch "{self.opened}"; [ -z "${{OPEN_STARTS_HERDR:-}}" ] || touch "{self.up}"')
        self.repo = self.root / "mods-repo"
        self.repo.mkdir()
        self.env = {
            **os.environ,
            **GIT_ENV,
            "PATH": f"{fakebin}:{os.environ['PATH']}",
            "HERDR_APP_HOME": str(self.app),
            "XDG_CACHE_HOME": str(self.root / "cache"),
            "HERDR_MODS_LIST": str(self.root / "mods.txt"),
            "HERDR_WAIT_SECONDS": "1",
        }
        self.commit = self.make_repo(INSTALL)

    def fake(self, path: Path, body: str) -> None:
        path.write_text(f"#!/bin/sh\n{body}\n", encoding="utf-8")
        path.chmod(0o755)

    def make_repo(self, install: str) -> str:
        (self.repo / "install.sh").write_text(install, encoding="utf-8")
        (self.repo / "install.sh").chmod(0o755)
        for args in (["init", "-q", "-b", "main"], ["add", "."], ["commit", "-q", "-m", "x"]):
            subprocess.run(["git", *args], cwd=self.repo, env=self.env, check=True, capture_output=True)
        out = subprocess.run(
            ["git", "rev-parse", "HEAD"], cwd=self.repo, env=self.env, check=True, capture_output=True, text=True
        )
        self.list(out.stdout.strip())
        return out.stdout.strip()

    def list(self, commit: str) -> None:
        (self.root / "mods.txt").write_text(
            f"# コメント\n\nfake  {self.repo}  {commit}  ./install.sh\n", encoding="utf-8"
        )

    def run_script(self, **extra: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [str(SCRIPT)], env={**self.env, **extra}, capture_output=True, text=True, check=False
        )

    def installed(self, name: str) -> bool:
        return (self.app / "mods" / name / "main.js").exists()

    def stamp(self) -> str:
        path = self.app / ".herdr-mods" / "fake"
        return path.read_text(encoding="utf-8").strip() if path.exists() else ""

    def runs(self) -> int:
        path = self.root / "runs"
        return len(path.read_text(encoding="utf-8").splitlines()) if path.exists() else 0

    # --- 通る ---
    def test_installs_everything_and_records_the_commit_when_herdr_is_up(self) -> None:
        self.up.touch()
        r = self.run_script()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertTrue(self.installed("own") and self.installed("nvim"))
        self.assertEqual(self.stamp(), self.commit)
        self.assertFalse(self.opened.exists())

    def test_opens_herdr_in_the_background_when_it_is_not_running(self) -> None:
        r = self.run_script(OPEN_STARTS_HERDR="1")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertTrue(self.opened.exists())
        self.assertTrue(self.installed("nvim"))
        self.assertEqual(self.stamp(), self.commit)

    def test_same_commit_is_not_installed_again(self) -> None:
        self.up.touch()
        self.run_script()
        r = self.run_script()
        self.assertIn("入れ済み", r.stdout)
        self.assertEqual(self.runs(), 1)

    # --- 止まらずに飛ばす ---
    def test_herdr_that_never_starts_skips_what_needs_it_and_still_succeeds(self) -> None:
        r = self.run_script()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertTrue(self.installed("own"))
        self.assertFalse(self.installed("nvim"))
        self.assertEqual(self.stamp(), "")
        self.assertIn("Herdr を開いてから mise run herdr-mods", r.stdout + r.stderr)

    def test_running_it_again_after_herdr_is_up_installs_the_rest(self) -> None:
        self.run_script()
        self.up.touch()
        r = self.run_script()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertTrue(self.installed("nvim"))
        self.assertEqual(self.stamp(), self.commit)

    # --- 止まる ---
    def test_a_failure_while_herdr_is_up_is_a_real_failure(self) -> None:
        self.up.touch()
        commit = self.make_repo("#!/bin/sh\necho broken >&2\nexit 1\n")
        self.list(commit)
        r = self.run_script()
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("入れ方が失敗しました", r.stderr)
        self.assertEqual(self.stamp(), "")

    def test_an_unknown_commit_stops(self) -> None:
        self.up.touch()
        self.list("0" * 40)
        self.assertNotEqual(self.run_script().returncode, 0)


if __name__ == "__main__":
    unittest.main()
