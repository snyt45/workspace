# page_check のテスト。Pieces は手で作った小さな HTML。LabeledPages はユーザーが評価したページで、
# 例のフォルダ（PAGE_BRIEF_EXAMPLES、非公開なのでリポジトリには置かない）があるときだけ走る。
# 実行: python3 -B -m unittest discover -s ~/.dotfiles/claude/.claude/skills/doc/scripts -v
from __future__ import annotations

import sys

sys.dont_write_bytecode = True  # scripts/ に __pycache__ を作らない（link.sh が ~/.claude へ張ってしまう）

import os
import unittest

import page_check

EXAMPLES = os.environ.get(
    "PAGE_BRIEF_EXAMPLES",
    "/private/tmp/claude-501/-Users-snyt45--dotfiles/adcf67d9-73de-4690-b5e7-66dc9589f4f8/scratchpad/doccheck",
)

# ページの名前 → 止まるはずの検査。右はユーザーの評価
EXPECT_NG = {
    "gold": set(),  # トップレベル。ちゃんと読めた。神だった
    "run1": set(),  # 元のページに近い品質。話が発散しておらず、集中して読みやすい順序と構成
    "no-material": {"最初の文の読点", "結論の数字"},  # 元のほうが圧倒的に分かりやすい
    "no-quality": {"最初の文の読点", "本文の字数"},  # 最初の文が具体と抽象が混ざっていて分からず、そこで離脱
    "template": {"最初の文の読点", "結論の数字"},  # 全然だめ
    "bloated": {"結論の数字", "本文の字数"},  # 元に及ばない
}


def stopped(html: str) -> set[str]:
    return {r[0] for r in page_check.check(html) if not r[1]}


class Pieces(unittest.TestCase):
    def test_sentences_do_not_split_inside_brackets(self) -> None:
        self.assertEqual(page_check.sentences("A（B。C）D。「E。」F。G"), ["A（B。C）D。", "「E。」F。", "G"])

    def test_first_sentence_comes_from_the_paragraph_after_h1(self) -> None:
        html = "<p>前置き、日付、など</p><h1>題</h1><p>一つ目、です。二つ目、三つ目、です。</p>"
        self.assertEqual(page_check.commas_in_first_sentence(page_check.blocks(html)), (1, "一つ目、です。"))

    def test_conclusion_is_the_section_under_a_heading_with_the_word(self) -> None:
        html = "<h1>題</h1><p>導入</p><h2>結論</h2><p>答えは1つ。</p><ul><li>2つ目</li></ul><h2>細部</h2><p>3</p>"
        self.assertEqual(page_check.numbers_in_conclusion(page_check.blocks(html)), (2, "1 2"))

    def test_without_the_heading_the_conclusion_is_the_first_long_paragraph(self) -> None:
        long_para = "結論は" + "あ" * 100 + "で、数は 3 と 4。"
        html = f"<h1>題</h1><p>短い 1</p><p>{long_para}</p>"
        self.assertEqual(page_check.numbers_in_conclusion(page_check.blocks(html)), (2, "3 4"))

    def test_digits_next_to_latin_letters_are_part_of_a_name(self) -> None:
        html = "<h1>題</h1><h2>結論</h2><p>toypo4store と 4store-web と ipv4 を、7ms で見る。</p>"
        self.assertEqual(page_check.numbers_in_conclusion(page_check.blocks(html)), (0, ""))

    def test_body_ignores_style_and_whitespace_and_the_title(self) -> None:
        html = "<style>p{}</style><h1>題名は数えない</h1><p>あ い\nう</p><table><tr><td>え</td></tr></table>"
        self.assertEqual(page_check.chars_in_body(page_check.blocks(html)), (4, ""))


class SmallPages(unittest.TestCase):
    OK = "<h1>題</h1><p>答えは、これです。</p><h2>結論</h2><p>答えを1つに決める。</p>"

    def test_a_short_plain_page_passes(self) -> None:
        self.assertEqual(stopped(self.OK), set())

    def test_a_first_sentence_with_two_commas_stops(self) -> None:
        self.assertEqual(stopped(self.OK.replace("答えは、これです。", "答えは、たぶん、これです。")), {"最初の文の読点"})

    def test_a_conclusion_with_three_numbers_stops(self) -> None:
        self.assertEqual(stopped(self.OK.replace("答えを1つに決める。", "63 行で 157 回、107 個。")), {"結論の数字"})

    def test_a_name_with_digits_passes_but_three_counts_beside_it_stop(self) -> None:
        name_only = self.OK.replace("答えを1つに決める。", "4store を 4store-web から呼ぶ。")
        self.assertEqual(stopped(name_only), set())
        self.assertEqual(stopped(name_only.replace("呼ぶ。", "63 行で 157 回、107 個呼ぶ。")), {"結論の数字"})

    def test_a_body_longer_than_gold_stops(self) -> None:
        self.assertEqual(stopped(self.OK + "<p>" + "あ" * 8000 + "</p>"), {"本文の字数"})


@unittest.skipUnless(os.path.isdir(os.path.join(EXAMPLES, "pages")), "例のフォルダが無い")
class LabeledPages(unittest.TestCase):
    def page(self, name: str) -> str:
        with open(os.path.join(EXAMPLES, "pages", f"{name}.html"), encoding="utf-8") as f:
            return f.read()

    def test_each_page_stops_exactly_where_expected(self) -> None:
        for name, expect in EXPECT_NG.items():
            with self.subTest(name):
                self.assertEqual(stopped(self.page(name)), expect)

    def test_every_check_stops_at_least_one_bad_page_and_no_good_page(self) -> None:
        for check in page_check.CHECKS:
            with self.subTest(check):
                names = [n for n, ng in EXPECT_NG.items() if check in ng]
                self.assertTrue(names)
                self.assertFalse({"gold", "run1"} & set(names))

    def test_limits_are_gold_measurements(self) -> None:
        measured = {r[0]: r[2] for r in page_check.check(self.page("gold"))}
        self.assertEqual(measured, page_check.LIMITS)


if __name__ == "__main__":
    unittest.main()
