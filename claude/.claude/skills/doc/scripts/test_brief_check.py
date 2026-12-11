# brief_check のテスト。Pieces は手で作った小さな依頼文。LabeledBriefs はユーザーが評価したページの依頼文で、
# 例のフォルダ（PAGE_BRIEF_EXAMPLES、非公開なのでリポジトリには置かない）があるときだけ走る。
# 実行: python3 -B -m unittest discover -s ~/.dotfiles/claude/.claude/skills/doc/scripts -v
from __future__ import annotations

import sys

sys.dont_write_bytecode = True  # scripts/ に __pycache__ を作らない（link.sh が ~/.claude へ張ってしまう）

import os
import unittest

import brief_check

EXAMPLES = os.environ.get(
    "PAGE_BRIEF_EXAMPLES",
    "/private/tmp/claude-501/-Users-snyt45--dotfiles/adcf67d9-73de-4690-b5e7-66dc9589f4f8/scratchpad/doccheck",
)

# 依頼文の名前 → 止まるはずの検査。右は、その依頼文から書かれたページへのユーザーの評価
EXPECT_NG = {
    "gold": set(),  # トップレベル。神だった
    "run1": set(),  # 元のページに近い品質。話が発散しておらず、集中して読みやすい順序と構成
    "no-material": set(),  # 元のほうが圧倒的に分かりやすい。資料を外したことは形に出ないので、ここでは止められない
    "no-quality": {"品質の指示の欠け"},  # 最初の文が分からず離脱。品質の2文だけを抜いた依頼文
    "template": {"見立ての無い問い"},  # 全然だめ
    "bloated": {"問いの数", "見立ての無い問い"},  # 元に及ばない
}

QUALITY = "このページ自体を、不要な情報を削ぎ落とし…の手本に。用語は初出で一言説明し、内輪の言葉を作らない\n"


def stopped(text: str) -> set[str]:
    return {r[0] for r in brief_check.check(text) if not r[1]}


class Pieces(unittest.TestCase):
    def test_questions_are_numbered_lines_only(self) -> None:
        text = "## 調べること\n1. 一つ目（手がかり）\n### 2. 見出しは数えない\n- 3. 箇条も数えない\n  2. 入れ子の番号は数える\n"
        self.assertEqual(brief_check.questions(text), ["一つ目（手がかり）", "入れ子の番号は数える"])

    def test_a_question_with_brackets_or_an_example_has_a_hint(self) -> None:
        text = "1. A は何か（B と C の境目）\n2. D の例: E\n3. F はどうか\n"
        self.assertEqual(brief_check.questions_without_hint(text), (1, "F はどうか"))

    def test_quality_lines_must_both_be_present(self) -> None:
        self.assertEqual(brief_check.missing_quality("不要な情報を削ぎ落とし、…")[0], 1)


class SmallBriefs(unittest.TestCase):
    def test_five_questions_with_hints_and_the_quality_lines_pass(self) -> None:
        text = "".join(f"{i}. 問い{i}（手がかり）\n" for i in range(1, 6)) + QUALITY
        self.assertEqual(stopped(text), set())

    def test_six_questions_stop(self) -> None:
        text = "".join(f"{i}. 問い{i}（手がかり）\n" for i in range(1, 7)) + QUALITY
        self.assertEqual(stopped(text), {"問いの数"})

    def test_a_bare_question_stops(self) -> None:
        self.assertEqual(stopped("1. 問い（手がかり）\n2. 何と言えるか\n" + QUALITY), {"見立ての無い問い"})

    def test_missing_quality_lines_stop(self) -> None:
        self.assertEqual(stopped("1. 問い（手がかり）\n"), {"品質の指示の欠け"})


@unittest.skipUnless(os.path.isdir(os.path.join(EXAMPLES, "briefs")), "例のフォルダが無い")
class LabeledBriefs(unittest.TestCase):
    def brief(self, name: str) -> str:
        with open(os.path.join(EXAMPLES, "briefs", f"{name}.md"), encoding="utf-8") as f:
            return f.read()

    def test_each_brief_stops_exactly_where_expected(self) -> None:
        for name, expect in EXPECT_NG.items():
            with self.subTest(name):
                self.assertEqual(stopped(self.brief(name)), expect)

    def test_every_check_stops_at_least_one_bad_brief_and_no_good_brief(self) -> None:
        for check in brief_check.CHECKS:
            with self.subTest(check):
                names = [n for n, ng in EXPECT_NG.items() if check in ng]
                self.assertTrue(names)
                self.assertFalse({"gold", "run1"} & set(names))

    def test_limits_are_gold_measurements(self) -> None:
        measured = {r[0]: r[2] for r in brief_check.check(self.brief("gold"))}
        self.assertEqual(measured, brief_check.LIMITS)


if __name__ == "__main__":
    unittest.main()
