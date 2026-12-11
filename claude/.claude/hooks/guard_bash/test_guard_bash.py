# guard_bash.sh のテスト。上から読めばそのまま仕様になる。
# 実行: python3 -B -m unittest discover -s ~/.dotfiles/claude/.claude/hooks/guard_bash -v
# 本物の本番の語は使わない。一時フォルダに guard_bash.sh を写し、隣に見本の語 example-production-cluster を置いて動かす。
from __future__ import annotations

import json
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name("guard_bash.sh")
WORD = "example-production-cluster"
STOP, PASS = 2, 0


class GuardBash(unittest.TestCase):
    """一時フォルダに guard_bash.sh と production-words を並べ、hook に Bash のコマンドを渡す"""

    words: str | None = f"# 見本\n\n{WORD}\n"  # None ならファイルを置かない

    def setUp(self) -> None:
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.script = Path(folder.name, "guard_bash.sh")
        shutil.copy(SCRIPT, self.script)
        if self.words is not None:
            Path(folder.name, "production-words").write_text(self.words, encoding="utf-8")

    def run_hook(self, command: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            ["sh", str(self.script)],
            input=json.dumps({"tool_input": {"command": command}}),
            capture_output=True,
            text=True,
        )

    def assert_stops(self, command: str, says: str = "") -> None:
        """止まり、理由が stderr に出る。says があれば、理由にその語が入っている"""
        p = self.run_hook(command)
        self.assertEqual(p.returncode, STOP, f"止まらなかった: {command}")
        self.assertTrue(p.stderr.startswith("【hook guard_bash】"), p.stderr)
        self.assertIn(says, p.stderr)

    def assert_passes(self, command: str) -> None:
        p = self.run_hook(command)
        self.assertEqual(p.returncode, PASS, f"止まった: {command}\n{p.stderr}")
        self.assertEqual(p.stderr, "")


class ProductionWords(GuardBash):
    """本番の語を含むコマンドは止める"""

    def test_stops_command_with_the_word(self) -> None:
        self.assert_stops(f"kubectl --context {WORD} get pods")

    def test_passes_other_cluster(self) -> None:
        self.assert_passes("kubectl --context example-staging-cluster get pods")

    def test_comment_and_blank_lines_are_not_words(self) -> None:
        # 語のファイルの「# 見本」と空行は語ではない（語なら、このコマンドも、どのコマンドも止まる）
        self.assert_passes("echo '# 見本'")


class KubectlConfig(GuardBash):
    """kubectl config は止める"""

    def test_stops_kubectl_config(self) -> None:
        self.assert_stops("kubectl config use-context foo")

    def test_passes_other_kubectl_word_containing_config(self) -> None:
        self.assert_passes("kubectl get configmaps")


class KubectlApply(GuardBash):
    """kubectl apply は止める"""

    def test_stops_kubectl_apply(self) -> None:
        self.assert_stops("kubectl apply -f app.yaml")

    def test_passes_kubectl_diff(self) -> None:
        self.assert_passes("kubectl diff -f app.yaml")


class TerraformApply(GuardBash):
    """terraform apply は止める"""

    def test_stops_terraform_apply(self) -> None:
        self.assert_stops("terraform apply -auto-approve")

    def test_passes_terraform_plan(self) -> None:
        self.assert_passes("terraform plan")


class ApplyFlag(GuardBash):
    """--apply という引数は止める"""

    def test_stops_apply_flag(self) -> None:
        self.assert_stops("./deploy.sh --apply")

    def test_passes_dry_run(self) -> None:
        self.assert_passes("./deploy.sh --dry-run")


class BulkUpdate(GuardBash):
    """brew bundle・brew upgrade と、それを呼ぶ mise のタスクは止める（アプリと道具が一括で上がる）"""

    def test_stops_brew_bundle_and_upgrade(self) -> None:
        self.assert_stops("brew bundle --file=Brewfile")
        self.assert_stops("brew upgrade gh")

    def test_stops_mise_tasks_that_call_brew_bundle(self) -> None:
        self.assert_stops("mise run setup")
        self.assert_stops("mise r packages")
        self.assert_stops("mise run tools")

    def test_passes_brew_reads_and_other_mise_tasks(self) -> None:
        self.assert_passes("brew list --versions")
        self.assert_passes("brew info --cask google-japanese-ime")
        self.assert_passes("mise run link")


class WordBoundaries(GuardBash):
    """コマンド名（kubectl・terraform・brew・mise）は、行頭・空白・& ; | の後ろで当てる。後ろは空白か行末"""

    def test_stops_after_semicolon_and_pipe(self) -> None:
        self.assert_stops("true;kubectl apply -f app.yaml")
        self.assert_stops("echo ok|terraform apply")
        self.assert_stops("cd ~/.dotfiles && brew bundle")

    def test_stops_on_second_line(self) -> None:
        self.assert_stops("echo ok\nkubectl config view")

    def test_passes_longer_word(self) -> None:
        self.assert_passes("kubectl-config view")
        self.assert_passes("terraform applyx")
        self.assert_passes("mise run setup-hooks")

    def test_apply_flag_needs_space_before(self) -> None:
        self.assert_passes("echo x--apply")


class NoWordsFile(GuardBash):
    """語のファイルが無いと、守りが外れないよう全部止める"""

    words = None

    def test_stops_everything_and_says_which_file(self) -> None:
        self.assert_stops("ls", says="production-words")


class EmptyWordsFile(NoWordsFile):
    """語が1つも無い（コメントと空行だけ）ときも、全部止める"""

    words = "# 見本\n\n   \n"


class Ordinary(GuardBash):
    def test_passes_ordinary_command(self) -> None:
        self.assert_passes("git status --short")


if __name__ == "__main__":
    unittest.main()
