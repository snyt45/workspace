#!/usr/bin/env python3
"""ユーザーが読むページ（Artifact の HTML）を、書いた後に数で調べる。判断はしない。モデルは使わない。

検査（どれも、同じページなら必ず同じ答え）:
  最初の文の読点  h1 の直後の段の、最初の文の読点（、）の数
  結論の数字      結論の段の、数字の並び（1、150、0.1 の 0 と 1 …）の数。英字に隣り合う数字（4store、ipv4、7ms）は名前の一部として数えない
                  結論の段 = 「結論」を含む見出しの下（次の h2 まで）。無ければ h1 の後で最初の、100字以上の段
  本文の字数      h1 より後の本文（段・項目・表・コード・見出し）の字数。空白は数えない
上限の出どころ: gold の実測（2026-12-10「返答を照合する仕組み」https://claude.ai/artifact/8zcYY7yjsnXZXQBX174X1c。
                ユーザーの評価「トップレベル」「神だった」）。gold より悪くしない、という上限で、よい値の証明ではない
限界:  よい例は2つ（gold と、題の違う run1「コードの検査の足場」）、悪い例は4つしかない。
       run1 は読点 1・数字 2 で、2つの検査が上限ちょうど。余裕は無い
       決まるのは数そのもので、数が読みやすさとつながるかは6つの例から見えた傾向にすぎない。
       数に合わせて書かせれば、数だけ合ったページも出せる。ng はユーザーへの知らせで、ページの良し悪しの判定ではない
例:    ユーザーが評価したページは非公開の資料を引いているので、このリポジトリに置かない。
       テストは PAGE_BRIEF_EXAMPLES のフォルダ（pages/<名前>.html）があるときだけ、それも使う
結果:  検査ごとに1行「ok／ng 名前 実測 ≤ 上限 ms 見た物」。ng が1つでもあれば終了コード 1
使い方: python3 page_check.py <page.html>
テスト: test_page_check.py（実行のしかたはその先頭）
"""

from __future__ import annotations

import html.parser
import re
import sys
import time

LIMITS = {"最初の文の読点": 1, "結論の数字": 2, "本文の字数": 7677}

BLOCK_TAGS = {"h1", "h2", "h3", "h4", "p", "li", "td", "th", "pre", "dt", "dd", "summary"}
SKIP_TAGS = {"head", "style", "script", "title"}
BODY_TAGS = BLOCK_TAGS - {"h1", "summary"}
OPEN, CLOSE, END = "（「(『", "）」)』", "。！？"


class _Blocks(html.parser.HTMLParser):
    """本文を (タグ, 文字) の列にする。ブロックが入れ子のときは、文字を一番内側に入れる"""

    def __init__(self) -> None:
        super().__init__()
        self.blocks: list[list[str]] = []
        self._open: list[int] = []
        self._skip = 0

    def handle_starttag(self, tag: str, attrs: object) -> None:
        if tag in SKIP_TAGS:
            self._skip += 1
        elif tag in BLOCK_TAGS:
            self.blocks.append([tag, ""])
            self._open.append(len(self.blocks) - 1)

    def handle_endtag(self, tag: str) -> None:
        if tag in SKIP_TAGS:
            self._skip -= 1
        elif tag in BLOCK_TAGS and self._open:
            self._open.pop()

    def handle_data(self, data: str) -> None:
        if not self._skip and self._open:
            self.blocks[self._open[-1]][1] += data


def blocks(page: str) -> list[tuple[str, str]]:
    """h1 から後のブロックを (タグ, 空白を1つにまとめた文字) で返す。h1 が先頭"""
    parser = _Blocks()
    parser.feed(page)
    found = [(t, re.sub(r"\s+", " ", x).strip()) for t, x in parser.blocks]
    found = [(t, x) for t, x in found if x]
    starts = [i for i, (t, _) in enumerate(found) if t == "h1"]
    return found[starts[0]:] if starts else found


def sentences(text: str) -> list[str]:
    """。！？ で切る。括弧（）「」の中では切らない"""
    out, cur, depth = [], "", 0
    for ch in text:
        cur += ch
        if ch in OPEN:
            depth += 1
        elif ch in CLOSE and depth:
            depth -= 1
        elif ch in END and depth == 0:
            out.append(cur.strip())
            cur = ""
    if cur.strip():
        out.append(cur.strip())
    return out


def first_sentence(bl: list[tuple[str, str]]) -> str:
    para = next((x for t, x in bl[1:] if t == "p"), "")
    return (sentences(para) or [""])[0]


def conclusion(bl: list[tuple[str, str]]) -> str:
    for i, (tag, text) in enumerate(bl):
        if tag in ("h2", "h3") and "結論" in text:
            rest = []
            for t, x in bl[i + 1:]:
                if t == "h2":
                    break
                rest.append(x)
            return " ".join(rest)
    return next((x for t, x in bl[1:] if t == "p" and len(x) >= 100), "")


def body_chars(bl: list[tuple[str, str]]) -> int:
    return len(re.sub(r"\s", "", "".join(x for t, x in bl[1:] if t in BODY_TAGS)))


def commas_in_first_sentence(bl: list[tuple[str, str]]) -> tuple[int, str]:
    head = first_sentence(bl)
    return head.count("、"), head


def numbers_in_conclusion(bl: list[tuple[str, str]]) -> tuple[int, str]:
    nums = re.findall(r"(?<![A-Za-z0-9０-９])[0-9０-９]+(?![A-Za-z0-9０-９])", conclusion(bl))
    return len(nums), " ".join(nums)


def chars_in_body(bl: list[tuple[str, str]]) -> tuple[int, str]:
    return body_chars(bl), ""


CHECKS = {
    "最初の文の読点": commas_in_first_sentence,
    "結論の数字": numbers_in_conclusion,
    "本文の字数": chars_in_body,
}


def check(page: str) -> list[tuple[str, bool, int, int, str, float]]:
    """[(名前, ok, 実測, 上限, 見た物, ms)]。ms は HTML を読む時間を除いた、その検査だけの時間"""
    bl = blocks(page)
    out = []
    for name, fn in CHECKS.items():
        t0 = time.perf_counter()
        value, seen = fn(bl)
        out.append((name, value <= LIMITS[name], value, LIMITS[name], seen, (time.perf_counter() - t0) * 1000))
    return out


def main() -> int:
    with open(sys.argv[1], encoding="utf-8") as f:
        page = f.read()
    t0 = time.perf_counter()
    results = check(page)
    total = (time.perf_counter() - t0) * 1000
    for name, ok, value, limit, seen, ms in results:
        why = f"  「{seen[:60]}」" if seen and not ok else ""
        print(f"{'ok' if ok else 'ng'}  {name}  {value} ≤ {limit}  {ms:.2f}ms{why}")
    print(f"検査 {len(results)} / ng {sum(not r[1] for r in results)}（HTML を読む時間を含め {total:.1f}ms）")
    return 0 if all(r[1] for r in results) else 1


if __name__ == "__main__":
    sys.exit(main())
