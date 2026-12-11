#!/usr/bin/env python3
"""Claude Code の Stop hook。返答の中の「確かめた」に付いた根拠を、この会話の記録と照合する。判断はしない。

根拠の形:    `コマンド` → `出力の一部`
合格の条件:  この会話に、そのコマンドを含む Bash の実行があり、
             その出力に「出力の一部」がそのまま入っている（空白の違いは無視）
対象:        CLAIM に当たる言葉がある行だけ。「」で囲んだ中の語は見ない（「確かめた」と引用しただけでは主張にならない）。
             「確かめたこと」のように こと が続く形は名詞として見ない。コードブロックの中と、それ以外の行は見ない
結果:        対象の行が無ければ何も出さない。全部通れば「check n/n ✓」を画面に1行。
             通らない行があれば、その行と理由を画面とモデルに返し、書き直させる（続けて2回目は止めない）
テスト:      test_reply_check.py（上から読めば仕様。実行のしかたはその先頭）
"""

import json
import re
import sys
import time

CLAIM = re.compile(
    r"(確かめました|確認しました|確認済み)|(確かめた|確認した)(?=[。、）)\s]|$|ところ)"
)
HOOK_LABEL = "【hook reply_check】"
QUOTE = re.compile(r"「[^」]*」")
CERT = re.compile(r"`([^`]+)`\s*→\s*`([^`]+)`")


def norm(s: str) -> str:
    return re.sub(r"\s+", "", s)


def runs(transcript_path: str) -> list[tuple[str, str]]:
    """このセッションで実行した Bash の [(コマンド, 出力)]"""
    cmds, done = {}, []
    with open(transcript_path, encoding="utf-8") as f:
        for line in f:
            for x in (json.loads(line).get("message") or {}).get("content") or []:
                if not isinstance(x, dict):
                    continue
                if x.get("type") == "tool_use" and x.get("name") == "Bash":
                    cmds[x["id"]] = x["input"].get("command", "")
                elif x.get("type") == "tool_result" and x.get("tool_use_id") in cmds:
                    c = x.get("content") or ""
                    out = (
                        c
                        if isinstance(c, str)
                        else "".join(
                            p.get("text", "") for p in c if isinstance(p, dict)
                        )
                    )
                    done.append((cmds[x["tool_use_id"]], norm(out)))
    return done


def check(reply: str, transcript_path: str) -> list[tuple[str, str]]:
    """[(行, 結果)]。結果は ok / 根拠なし / 照合できない"""
    done, results, in_code = runs(transcript_path), [], False
    for line in reply.splitlines():
        if line.lstrip().startswith("```"):
            in_code = not in_code
        if in_code or not CLAIM.search(QUOTE.sub("", line)):
            continue
        certs = CERT.findall(line)
        if not certs:
            results.append((line, "根拠なし"))
            continue
        ok = all(
            any(cmd in c and norm(part) in o for c, o in done) for cmd, part in certs
        )
        results.append((line, "ok" if ok else "照合できない"))
    return results


def main() -> None:
    hook = json.load(sys.stdin)
    t0 = time.perf_counter()
    results = check(hook.get("last_assistant_message") or "", hook["transcript_path"])
    ms = (time.perf_counter() - t0) * 1000
    bad = [(l, r) for l, r in results if r != "ok"]
    summary = f"{HOOK_LABEL}check {len(results) - len(bad)}/{len(results)} ({ms:.0f}ms)"
    if not results:
        return
    if not bad:
        print(json.dumps({"systemMessage": summary + " ✓"}, ensure_ascii=False))
        return
    why = "\n".join(f"- {r}: {l.strip()}" for l, r in bad)
    if hook.get("stop_hook_active"):
        # 書き直しの後もまだ通らない。止め続けず、行と理由を画面にだけ出す
        out = {"systemMessage": summary + " ✗\n" + why}
    else:
        # 止める理由は Claude Code が画面にも出すので、ここでは1行だけにする
        out = {
            "systemMessage": summary + " ✗",
            "decision": "block",
            "reason": HOOK_LABEL
            + "No evidence for lines that say you checked:\n"
            + why
            + "\n実行したコマンドと、その出力の一部を `コマンド` → `出力の一部` の形で同じ行に付けるか、確かめていないと書き直す。"
            "\n直した返事は、最初に「（hook reply_check の指摘で直す）」と1行書いてから。",
        }
    print(json.dumps(out, ensure_ascii=False))


if __name__ == "__main__":
    main()
