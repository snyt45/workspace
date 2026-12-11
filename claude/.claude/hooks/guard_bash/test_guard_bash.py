# guard_bash.sh のテスト。上から読めばそのまま仕様になる。
# 実行: python3 -B -m unittest discover -s ~/.dotfiles/claude/.claude/hooks/guard_bash -v
# 本物の本番の語は使わない。HOME を一時フォルダに向け、見本の語 example-production-cluster で動かす。
# 写しや壊した版を試すときは、環境変数 GUARD_BASH にその場所を入れる（無ければ同じフォルダの guard_bash.sh）
from __future__ import annotations

import sys

sys.dont_write_bytecode = (
    True  # hooks/ に __pycache__ を作らない（link.sh が ~/.claude へ張ってしまう）
)

import json
import os
import subprocess
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.environ.get("GUARD_BASH", os.path.join(HERE, "guard_bash.sh"))
WORD = "example-production-cluster"
STOP, PASS = 2, 0


class GuardBash(unittest.TestCase):
    """HOME の下（~/.claude/hooks/guard_bash/production-words）に本番の語を置き、hook に Bash のコマンドを渡す"""

    words: str | None = f"# 見本\n\n{WORD}\n"  # None ならファイルを置かない

    def setUp(self) -> None:
        home = tempfile.TemporaryDirectory()
        self.addCleanup(home.cleanup)
        self.home = home.name
        hooks = os.path.join(self.home, ".claude", "hooks", "guard_bash")
        os.makedirs(hooks)
        if self.words is not None:
            with open(
                os.path.join(hooks, "production-words"), "w", encoding="utf-8"
            ) as f:
                f.write(self.words)

    def run_hook(self, command: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            ["sh", SCRIPT],
            input=json.dumps({"tool_input": {"command": command}}),
            capture_output=True,
            text=True,
            env={**os.environ, "HOME": self.home},
            check=False,
        )

    def assert_stops(self, command: str, says: str = "") -> None:
        """止まり、理由が stderr に出る。says があれば、理由にその語が入っている"""
        p = self.run_hook(command)
        self.assertEqual(p.returncode, STOP, f"止まらなかった: {command}")
        self.assertTrue(p.stderr.startswith("guard-bash: "), p.stderr)
        self.assertIn(says, p.stderr)

    def assert_passes(self, command: str) -> None:
        p = self.run_hook(command)
        self.assertEqual(p.returncode, PASS, f"止まった: {command}\n{p.stderr}")
        self.assertEqual(p.stderr, "")


class ProductionWords(GuardBash):
    """1. 本番の語を含むコマンドは止める"""

    def test_stops_command_with_the_word(self) -> None:
        self.assert_stops(f"kubectl --context {WORD} get pods")

    def test_passes_other_cluster(self) -> None:
        self.assert_passes("kubectl --context example-staging-cluster get pods")

    def test_comment_and_blank_lines_are_not_words(self) -> None:
        # 語のファイルの「# 見本」と空行は語ではない（語なら、このコマンドも、どのコマンドも止まる）
        self.assert_passes("echo '# 見本'")


class KubectlConfig(GuardBash):
    """2. kubectl config は止める"""

    def test_stops_kubectl_config(self) -> None:
        self.assert_stops("kubectl config use-context foo")

    def test_passes_other_kubectl_word_containing_config(self) -> None:
        self.assert_passes("kubectl get configmaps")


class KubectlApply(GuardBash):
    """3. kubectl apply は止める"""

    def test_stops_kubectl_apply(self) -> None:
        self.assert_stops("kubectl apply -f app.yaml")

    def test_passes_kubectl_diff(self) -> None:
        self.assert_passes("kubectl diff -f app.yaml")


class TerraformApply(GuardBash):
    """4. terraform apply は止める"""

    def test_stops_terraform_apply(self) -> None:
        self.assert_stops("terraform apply -auto-approve")

    def test_passes_terraform_plan(self) -> None:
        self.assert_passes("terraform plan")


class ApplyFlag(GuardBash):
    """5. --apply という引数は止める"""

    def test_stops_apply_flag(self) -> None:
        self.assert_stops("./deploy.sh --apply")

    def test_passes_dry_run(self) -> None:
        self.assert_passes("./deploy.sh --dry-run")


class WordBoundaries(GuardBash):
    """コマンド名（kubectl・terraform）は、行頭・空白・& ; | の後ろで当てる。後ろは空白か行末"""

    def test_stops_after_semicolon_and_pipe(self) -> None:
        self.assert_stops("true;kubectl apply -f app.yaml")
        self.assert_stops("echo ok|terraform apply")

    def test_stops_on_second_line(self) -> None:
        self.assert_stops("echo ok\nkubectl config view")

    def test_passes_longer_word(self) -> None:
        # kubectl-config や terraform applyx は別の語
        self.assert_passes("kubectl-config view")
        self.assert_passes("terraform applyx")

    def test_apply_flag_needs_space_before(self) -> None:
        # --apply の前は行頭か空白だけ（x--apply は当てない）
        self.assert_passes("echo x--apply")


class NoWordsFile(GuardBash):
    """語のファイルが無いと、守りが外れないよう全部止める"""

    words = None

    def test_stops_everything_and_says_which_file(self) -> None:
        self.assert_stops("ls", says="production-words")


class EmptyWordsFile(GuardBash):
    """語が1つも無い（コメントと空行だけ）ときも、全部止める"""

    words = "# 見本\n\n   \n"

    def test_stops_everything_and_says_which_file(self) -> None:
        self.assert_stops("ls", says="production-words")


class Ordinary(GuardBash):
    def test_passes_ordinary_command(self) -> None:
        self.assert_passes("git status --short")


if __name__ == "__main__":
    unittest.main()
