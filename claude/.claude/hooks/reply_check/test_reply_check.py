# reply_check のテスト。上から読めばそのまま仕様になる。
# 実行: python3 -B -m unittest discover -s ~/.dotfiles/claude/.claude/hooks/reply_check -v
from __future__ import annotations

import contextlib
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from typing import ClassVar
from unittest import mock

import reply_check

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "reply_check.py")

# この会話で実際に実行した Bash は1つだけ: `mise run check:wt` → 出力 "ok wt 5/5"
TRANSCRIPT: list[dict[str, object]] = [
    {"type": "user", "message": {"role": "user", "content": "wt のテストを回して"}},
    {
        "type": "assistant",
        "message": {
            "role": "assistant",
            "content": [
                {
                    "type": "tool_use",
                    "id": "toolu_A",
                    "name": "Bash",
                    "input": {"command": "mise run check:wt"},
                }
            ],
        },
    },
    {
        "type": "user",
        "message": {
            "role": "user",
            "content": [
                {
                    "type": "tool_result",
                    "tool_use_id": "toolu_A",
                    "content": "[check:wt] ok wt 5/5\n",
                }
            ],
        },
    },
]

OK, NO_EVIDENCE, MISMATCH = "ok", "根拠なし", "照合できない"


class WithTranscript(unittest.TestCase):
    """会話の記録を一時ファイルに書いて self.transcript に置く"""

    transcript: str
    records: ClassVar[list[dict[str, object]]] = TRANSCRIPT

    def setUp(self) -> None:
        with tempfile.NamedTemporaryFile(
            "w", suffix=".jsonl", delete=False, encoding="utf-8"
        ) as f:
            f.write(
                "".join(json.dumps(r, ensure_ascii=False) + "\n" for r in self.records)
            )
        self.transcript = f.name
        self.addCleanup(os.unlink, f.name)


class CheckSingleLine(WithTranscript):
    """check(): 返答1行ごとに、通る / 止まる / 見ない を決める"""

    def verdicts(self, reply: str) -> list[str]:
        return [r for _, r in reply_check.check(reply, self.transcript)]

    def test_every_claim_form_without_evidence_stops(self) -> None:
        # CLAIM の正規表現を変えても、これらの形は止まり続けることをここで固定する。
        for reply in (
            "wt のテストを確かめました。",
            "テストも確認しました。",
            "動作は確認済み。",
            "確かめた。",
            "確認した、動いている。",
            "確かめたところ、動いていました。",
        ):
            self.assertEqual(self.verdicts(reply), [NO_EVIDENCE], reply)

    def test_noun_forms_of_tashikameta_are_not_claims(self) -> None:
        # 実際に「確かめたこと」を主張として止めた件。こと・コマンドが続く形は名詞として見ない。
        table = "| 返答の形 | 決まった順（結論 → 決めてほしいこと → 確かめたこと → 確認したこと → 用語） |"
        for reply in (
            table,
            "- 「確かめたこと」の節に、実行した結果を書く",
            "確かめたコマンドも出力もないので、確かめていません。",
            "私がどう確かめたかの細部は省きます。",
            "確かめたことを書いた。",
        ):
            self.assertEqual(self.verdicts(reply), [], reply)


class CheckMultiLine(WithTranscript):
    """check(): 2行以上の返答は、行ごとに判定される"""

    def test_mixed_reply_gives_one_verdict_per_claim_line(self) -> None:
        reply = (
            "wt のテストを確かめました（`mise run check:wt` → `ok wt 5/5`）。\n"
            "入口は4つです。\n"
            "lint も確認しました。\n"
        )
        results = reply_check.check(reply, self.transcript)
        self.assertEqual([r for _, r in results], [OK, NO_EVIDENCE])
        self.assertIn("lint", results[1][0])


def bash_run(tool_id: str, command: str, output: object) -> list[dict[str, object]]:
    """Bash を1回実行した記録（呼び出しと結果）。output は文字列か、{"text": …} の列。"""
    return [
        {
            "type": "assistant",
            "message": {
                "content": [
                    {
                        "type": "tool_use",
                        "id": tool_id,
                        "name": "Bash",
                        "input": {"command": command},
                    }
                ]
            },
        },
        {
            "type": "user",
            "message": {
                "content": [
                    {"type": "tool_result", "tool_use_id": tool_id, "content": output}
                ]
            },
        },
    ]


class SameRun(WithTranscript):
    """コマンドと出力は、同じ実行から取る（別々の実行のものを組み合わせない）。"""

    records: ClassVar[list[dict[str, object]]] = [
        *bash_run("A", "mise run check:a", "ok a 1/1"),
        *bash_run("B", "mise run check:b", "ok b 2/2"),
    ]

    def test_each_quoted_pair_comes_from_one_run(self) -> None:
        # 実際にあった穴: コマンドと出力を別々の実行から探していた（壊しても旧24件は全部通った）。
        def verdict(reply: str) -> str:
            return reply_check.check(reply, self.transcript)[0][1]

        same = "確かめました（`mise run check:b` → `ok b 2/2`）。"
        crossed = "確かめました（`mise run check:a` → `ok b 2/2`）。"
        both = "確かめました（`mise run check:a` → `ok a 1/1`、`mise run check:b` → `ok b 2/2`）。"
        half = "確かめました（`mise run check:a` → `ok a 1/1`、`mise run check:b` → `ok a 1/1`）。"
        self.assertEqual(verdict(same), OK)
        self.assertEqual(verdict(crossed), MISMATCH)
        self.assertEqual(verdict(both), OK)
        self.assertEqual(verdict(half), MISMATCH)


class WhichRunsCount(WithTranscript):
    """記録のうち、Bash の実行だけが根拠になる。"""

    records: ClassVar[list[dict[str, object]]] = [
        {
            "type": "assistant",
            "message": {
                "content": [
                    {
                        "type": "tool_use",
                        "id": "R",
                        "name": "Read",
                        "input": {"command": "mise run check:r"},
                    }
                ]
            },
        },
        {
            "type": "user",
            "message": {
                "content": [
                    {"type": "tool_result", "tool_use_id": "R", "content": "ok r 3/3"}
                ]
            },
        },
        *bash_run(
            "N",
            "ignored",
            [
                {"type": "text", "text": "ok  n\n 4/4"},
                "文字列",
                {"type": "text"},
                {"type": "text", "text": "!"},
            ],
        ),
        {"type": "user", "message": {"content": None}},
        {"type": "user", "message": None},
        {"type": "system"},
        {"type": "user", "message": {"content": "文字列だけの発話"}},
    ]

    def test_a_missing_command_is_an_empty_command(self) -> None:
        records = reply_check.runs
        self.assertEqual(records(self.transcript)[0], ("ignored", "okn4/4!"))


class MissingCommand(WithTranscript):
    records: ClassVar[list[dict[str, object]]] = [
        {
            "type": "assistant",
            "message": {
                "content": [
                    {"type": "tool_use", "id": "E", "name": "Bash", "input": {}}
                ]
            },
        },
        {
            "type": "user",
            "message": {
                "content": [
                    {"type": "tool_result", "tool_use_id": "E", "content": "ok e"}
                ]
            },
        },
    ]

    def test_bash_without_command_never_matches_a_quoted_command(self) -> None:
        self.assertEqual(reply_check.runs(self.transcript), [("", "oke")])
        self.assertEqual(
            reply_check.check("確かめました（`X` → `ok e`）。", self.transcript)[0][1],
            MISMATCH,
        )


class CodeFenceAndLines(WithTranscript):
    def verdicts(self, reply: str) -> list[str]:
        return [r for _, r in reply_check.check(reply, self.transcript)]

    def test_indented_fence_still_opens_a_code_block(self) -> None:
        self.assertEqual(self.verdicts("  ```\n確かめました\n  ```\n"), [])

    def test_line_after_a_no_evidence_line_is_still_checked(self) -> None:
        self.assertEqual(
            self.verdicts("確かめました。\nlint も確認しました。"),
            [NO_EVIDENCE, NO_EVIDENCE],
        )


class QuotedWords(WithTranscript):
    """「」の中の語は、主張として見ない。同じ行の、引用の外の語は見る。"""

    def verdicts(self, reply: str) -> list[str]:
        return [r for _, r in reply_check.check(reply, self.transcript)]

    def test_words_only_inside_a_quote_are_not_claims(self) -> None:
        # 実際に、引用しただけの「確かめた」を主張として拾った件。
        for reply in (
            "「確かめた」と言ってよいのは、検査が ok を返したときだけ。",
            "「確かめた、と書いた行」は対象です。",
            "「確かめました。」と書きます。",
            "「確認済み」の欄を見る。",
            "「確かめた、」と「確認した。」の違い",
        ):
            self.assertEqual(self.verdicts(reply), [], reply)

    def test_a_claim_outside_the_quote_still_stops(self) -> None:
        self.assertEqual(self.verdicts("「結論」の節で確かめました。"), [NO_EVIDENCE])
        self.assertEqual(
            self.verdicts("「確かめた、は…」と書いて、確かめました。"), [NO_EVIDENCE]
        )
        reply = "「結論」を確かめました（`mise run check:wt` → `ok wt 5/5`）。"
        self.assertEqual(self.verdicts(reply), [OK])


class OddRecords(WithTranscript):
    """記録に変わった形があっても、後ろの正しい記録を落とさない。"""

    records: ClassVar[list[dict[str, object]]] = [
        {
            "type": "assistant",
            "message": {
                "content": [
                    "文字列の要素",
                    {
                        "type": "tool_use",
                        "id": "N",
                        "name": "Bash",
                        "input": {"command": "ls"},
                    },
                ]
            },
        },
        {
            "type": "user",
            "message": {
                "content": [
                    {"type": "tool_result", "tool_use_id": "N", "content": None}
                ]
            },
        },
        *bash_run("M", "mise run check:wt", "ok wt 5/5"),
    ]

    def test_tool_result_with_null_content_is_an_empty_output(self) -> None:
        self.assertEqual(reply_check.runs(self.transcript)[0], ("ls", ""))


class QuoteEdge(WithTranscript):
    def test_a_claim_word_left_next_to_a_removed_quote_still_counts(self) -> None:
        results = reply_check.check("確かめた「結果」。", self.transcript)
        self.assertEqual([r for _, r in results], [NO_EVIDENCE])


class MainAsRealProcess(WithTranscript):
    """本物のプロセスとして起動し、Claude Code が読む出口の形（標準入力の JSON → 標準出力の JSON）を確かめる。"""

    def run_hook(self, reply: str) -> dict[str, str] | None:
        hook = {"transcript_path": self.transcript, "last_assistant_message": reply}
        p = subprocess.run(
            [sys.executable, "-B", SCRIPT],
            input=json.dumps(hook),
            capture_output=True,
            text=True,
            encoding="utf-8",
            check=False,
        )
        self.assertEqual(p.returncode, 0, p.stderr)
        return json.loads(p.stdout) if p.stdout.strip() else None

    def test_nothing_checkmark_and_block_come_out_as_expected(self) -> None:
        good = "確かめました（`mise run check:wt` → `ok wt 5/5`）。"
        self.assertIsNone(self.run_hook("wt の入口は4つです。"))
        ok = self.run_hook(good)
        assert ok is not None
        self.assertEqual(list(ok), ["systemMessage"])
        self.assertTrue(ok["systemMessage"].endswith("✓"))
        bad = self.run_hook("確かめました。")
        assert bad is not None
        self.assertEqual(bad["decision"], "block")
        self.assertIn(NO_EVIDENCE, bad["reason"])


class MainInProcess(WithTranscript):
    """main() を同じプロセスの中で呼んで、出力の文言まで確かめる（時間は固定する）。"""

    GOOD = "確かめました（`mise run check:wt` → `ok wt 5/5`）。"
    BAD = "確かめました（`mise run check:wt` → `ok wt 9/9`）。"

    raw: str = ""

    def call(self, hook: dict[str, object]) -> dict[str, str] | None:
        out = io.StringIO()
        with contextlib.ExitStack() as stack:
            stack.enter_context(mock.patch("sys.stdin", io.StringIO(json.dumps(hook))))
            stack.enter_context(
                mock.patch("time.perf_counter", side_effect=[1.0, 1.0124996])
            )
            stack.enter_context(contextlib.redirect_stdout(out))
            reply_check.main()
        self.raw = out.getvalue()
        return json.loads(self.raw) if self.raw else None

    def hook(self, reply: object, **extra: object) -> dict[str, object]:
        return {
            "transcript_path": self.transcript,
            "last_assistant_message": reply,
            **extra,
        }

    def test_nothing_to_check_prints_nothing(self) -> None:
        self.assertIsNone(self.call(self.hook("入口は4つです。")))
        self.assertIsNone(self.call(self.hook(None)))
        self.assertIsNone(self.call({"transcript_path": self.transcript}))

    def test_all_verified_message_is_exact(self) -> None:
        self.assertEqual(
            self.call(self.hook(self.GOOD)), {"systemMessage": "【hook reply_check】check 1/1 (12ms) ✓"}
        )

    def test_block_message_and_reason_are_exact(self) -> None:
        out = self.call(self.hook(self.BAD))
        self.assertEqual(
            out,
            {
                "systemMessage": "【hook reply_check】check 0/1 (12ms) ✗",
                "decision": "block",
                "reason": "【hook reply_check】No evidence for lines that say you checked:\n- 照合できない: "
                + self.BAD
                + "\n実行したコマンドと、その出力の一部を `コマンド` → `出力の一部` の形で同じ行に付けるか、確かめていないと書き直す。"
                "\n直した返事は、最初に「（hook reply_check の指摘で直す）」と1行書いてから。",
            },
        )

    def test_second_time_shows_the_lines_and_does_not_block(self) -> None:
        out = self.call(self.hook(self.BAD, stop_hook_active=True))
        self.assertEqual(
            out, {"systemMessage": "【hook reply_check】check 0/1 (12ms) ✗\n- 照合できない: " + self.BAD}
        )

    def test_output_keeps_japanese_as_is_and_is_one_line(self) -> None:
        for hook in (
            self.hook(self.GOOD),
            self.hook(self.BAD),
            self.hook(self.BAD, stop_hook_active=True),
        ):
            self.call(hook)
            self.assertIn("check", self.raw)
            self.assertNotIn("\\u", self.raw)
            self.assertEqual(self.raw.count("\n"), 1)

    def test_partial_count_and_only_bad_lines_listed(self) -> None:
        out = self.call(
            self.hook("  " + self.GOOD + "\n" + self.BAD + "\n確認しました。")
        )
        assert out is not None
        self.assertEqual(out["systemMessage"], "【hook reply_check】check 1/3 (12ms) ✗")
        self.assertIn(
            "- 照合できない: " + self.BAD + "\n- 根拠なし: 確認しました。",
            out["reason"],
        )
        self.assertNotIn(self.GOOD, out["reason"])


if __name__ == "__main__":
    unittest.main()
