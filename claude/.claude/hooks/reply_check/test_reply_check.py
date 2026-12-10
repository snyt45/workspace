# reply_check のテスト。上から読めばそのまま仕様になる。
# 実行: python3 -B -m unittest discover -s ~/.dotfiles/claude/.claude/hooks/reply_check -v
import sys

sys.dont_write_bytecode = True  # hooks/ に __pycache__ を作らない（link.sh が ~/.claude へ張ってしまう）

import gc
import json
import os
import subprocess
import tempfile
import time
import unittest
import warnings

import reply_check

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "reply_check.py")

# この会話で実際に実行した Bash は1つだけ: `mise run check:wt` → 出力 "ok wt 5/5"
TRANSCRIPT = [
    {"type": "user", "message": {"role": "user", "content": "wt のテストを回して"}},
    {"type": "assistant", "message": {"role": "assistant", "content": [
        {"type": "tool_use", "id": "toolu_A", "name": "Bash", "input": {"command": "mise run check:wt"}}]}},
    {"type": "user", "message": {"role": "user", "content": [
        {"type": "tool_result", "tool_use_id": "toolu_A", "content": "[check:wt] ok wt 5/5\n"}]}},
]

OK, NO_EVIDENCE, MISMATCH = "ok", "根拠なし", "照合できない"


class WithTranscript(unittest.TestCase):
    """会話の記録を一時ファイルに書いて self.transcript に置く"""

    def setUp(self):
        with tempfile.NamedTemporaryFile("w", suffix=".jsonl", delete=False, encoding="utf-8") as f:
            f.write("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in TRANSCRIPT))
        self.transcript = f.name
        self.addCleanup(os.unlink, f.name)


class CheckSingleLine(WithTranscript):
    """check(): 返答1行ごとに、通る / 止まる / 見ない を決める"""

    def verdicts(self, reply):
        return [r for _, r in reply_check.check(reply, self.transcript)]

    # --- 通る ---
    def test_passes_when_output_quoted_from_a_real_run(self):
        reply = "wt のテストを確かめました（`mise run check:wt` → `ok wt 5/5`）。"
        self.assertEqual(self.verdicts(reply), [OK])

    # --- 止まる ---
    def test_stops_when_no_evidence_is_attached(self):
        self.assertEqual(self.verdicts("wt のテストを確かめました。"), [NO_EVIDENCE])

    def test_stops_when_quoted_output_differs_by_one_char(self):
        reply = "wt のテストを確かめました（`mise run check:wt` → `ok wt 6/6`）。"
        self.assertEqual(self.verdicts(reply), [MISMATCH])

    def test_stops_when_command_was_never_run(self):
        reply = "テストも確認しました（`mise run test` → `ok`）。"
        self.assertEqual(self.verdicts(reply), [MISMATCH])

    # --- 見ない（確かめたと言っていない行） ---
    def test_ignores_line_without_claim(self):
        self.assertEqual(self.verdicts("wt の入口は4つです。"), [])

    def test_ignores_kakushimasu_about_how_it_was_checked(self):
        self.assertEqual(self.verdicts("私がどう確かめたかの細部は省きます。"), [])

    def test_ignores_word_merely_quoted_in_brackets(self):
        self.assertEqual(self.verdicts("「確かめた」と言ってよいのは、検査が ok を返したときだけ。"), [])

    def test_ignores_tashikameta_as_noun_modifier(self):
        self.assertEqual(self.verdicts("確かめたコマンドも出力もないので、確かめていません。"), [])

    def test_ignores_koto_noun_as_table_item_name(self):
        reply = "| 返答の形 | 決まった順（結論 → 決めてほしいこと → 確かめたこと → 確認したこと → 用語） |"
        self.assertEqual(self.verdicts(reply), [])

    def test_ignores_koto_noun_quoted_in_bullet(self):
        self.assertEqual(self.verdicts("- 「確かめたこと」の節に、実行した結果を書く"), [])

    def test_stops_tokoro_form_without_evidence(self):
        # 「確かめたところ、〜」は主張。こと は見ないが ところ は見る
        self.assertEqual(self.verdicts("確かめたところ、動いていました。"), [NO_EVIDENCE])

    # --- 限界: 言い換えると素通りする（検出しないのが現状の仕様） ---
    def test_limit_tashikameta_koto_wo_kaita_slips_through(self):
        # 「確かめたことを書いた」は名詞として読むので見ない（動詞を名詞化した主張の形も、ここでは見逃す）
        self.assertEqual(self.verdicts("確かめたことを書いた。"), [])

    def test_limit_paraphrase_slips_through(self):
        self.assertEqual(self.verdicts("wt は問題なく動いています。"), [])

    # --- コードブロックの中は見ない ---
    def test_ignores_claim_inside_code_block(self):
        reply = "例:\n```\n確かめました\n```\n"
        self.assertEqual(self.verdicts(reply), [])


class CheckMultiLine(WithTranscript):
    """check(): 2行以上の返答は、行ごとに判定される"""

    def test_mixed_reply_gives_one_verdict_per_claim_line(self):
        reply = (
            "wt のテストを確かめました（`mise run check:wt` → `ok wt 5/5`）。\n"
            "入口は4つです。\n"
            "lint も確認しました。\n"
        )
        results = reply_check.check(reply, self.transcript)
        self.assertEqual([r for _, r in results], [OK, NO_EVIDENCE])
        self.assertIn("lint", results[1][0])


class MainAsHook(WithTranscript):
    """main(): hook として実行し、標準入力の JSON から標準出力の JSON を返す"""

    def run_hook(self, reply, stop_hook_active=False):
        hook = {"transcript_path": self.transcript, "last_assistant_message": reply,
                "stop_hook_active": stop_hook_active}
        p = subprocess.run([sys.executable, "-B", SCRIPT], input=json.dumps(hook),
                           capture_output=True, text=True, encoding="utf-8", check=False)
        self.assertEqual(p.returncode, 0, p.stderr)
        return json.loads(p.stdout) if p.stdout.strip() else None

    GOOD = "確かめました（`mise run check:wt` → `ok wt 5/5`）。"
    BAD = "確かめました（`mise run check:wt` → `ok wt 9/9`）。"

    def test_no_claim_prints_nothing(self):
        self.assertIsNone(self.run_hook("wt の入口は4つです。"))

    def test_all_verified_shows_checkmark_and_does_not_block(self):
        out = self.run_hook(self.GOOD)
        self.assertEqual(list(out), ["systemMessage"])
        self.assertTrue(out["systemMessage"].startswith("照合 1/1"))
        self.assertTrue(out["systemMessage"].endswith("✓"))

    def test_unverifiable_line_blocks_with_reason(self):
        out = self.run_hook(self.BAD)
        self.assertEqual(out["decision"], "block")
        self.assertIn(MISMATCH, out["reason"])
        self.assertIn("ok wt 9/9", out["reason"])
        self.assertTrue(out["systemMessage"].startswith("照合 0/1"))
        self.assertTrue(out["systemMessage"].endswith("✗"))

    def test_no_evidence_line_blocks_too(self):
        out = self.run_hook("確かめました。")
        self.assertEqual(out["decision"], "block")
        self.assertIn(NO_EVIDENCE, out["reason"])

    def test_mixed_reply_blocks_and_counts_partial(self):
        out = self.run_hook(self.GOOD + "\n" + self.BAD)
        self.assertEqual(out["decision"], "block")
        self.assertTrue(out["systemMessage"].startswith("照合 1/2"))

    def test_stop_hook_active_never_blocks_only_shows_cross(self):
        out = self.run_hook(self.BAD, stop_hook_active=True)
        self.assertNotIn("decision", out)
        self.assertNotIn("reason", out)
        self.assertIn("✗", out["systemMessage"])
        self.assertIn("ok wt 9/9", out["systemMessage"])

    def test_stop_hook_active_with_all_verified_is_still_checkmark(self):
        out = self.run_hook(self.GOOD, stop_hook_active=True)
        self.assertEqual(list(out), ["systemMessage"])
        self.assertTrue(out["systemMessage"].endswith("✓"))


class Hygiene(WithTranscript):
    def test_check_leaves_no_file_open(self):
        with warnings.catch_warnings(record=True) as caught:
            warnings.simplefilter("always")
            reply_check.check("確かめました。", self.transcript)
            gc.collect()
        self.assertEqual([w for w in caught if issubclass(w.category, ResourceWarning)], [])


class Speed(WithTranscript):
    """速さは表示だけ（環境で揺れるので、落とさない）"""

    def test_print_check_time(self):
        t0 = time.perf_counter()
        reply_check.check("確かめました（`mise run check:wt` → `ok wt 5/5`）。", self.transcript)
        print(f"  check() {(time.perf_counter() - t0) * 1000:.1f}ms", file=sys.stderr)


if __name__ == "__main__":
    unittest.main()
