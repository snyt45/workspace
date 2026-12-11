#!/usr/bin/env python3
"""ページを書かせる依頼文（Markdown）を、作業者に渡す前に数で調べる。判断はしない。モデルは使わない。

検査（どれも、同じ依頼文なら必ず同じ答え）:
  問いの数        番号付きの行（「1. 」「2. 」…）の数
  見立ての無い問い  番号付きの行のうち、括弧（…）も「例」も無い行の数。問いだけ渡して、
                  何を当てはめるか・どこに境目がありそうかの手がかりを書いていない問い
  品質の指示の欠け  QUALITY の言い回しのうち、依頼文に無い物の数
上限の出どころ: gold の依頼文の実測（2026-12-10「返答を照合する仕組み」を書かせた依頼文、34行。
                そのページへのユーザーの評価「トップレベル」「神だった」）。gold より悪くしない、という上限
限界:  よい例は2つ（gold と、題の違う run1）、悪い例は4つしかない。資料を外した依頼文（no-material）は
       形に出ないので止められない。通っても、中身（問いの的、手がかりの当たり外れ）はリードが考えて書く物で、決まらない
例:    ユーザーが評価した依頼文は非公開の資料を引いているので、このリポジトリに置かない。
       テストは PAGE_BRIEF_EXAMPLES のフォルダ（briefs/<名前>.md）があるときだけ、それも使う
結果:  検査ごとに1行「ok／ng 名前 実測 ≤ 上限 ms 見た物」。ng が1つでもあれば終了コード 1
使い方: python3 brief_check.py <brief.md>
テスト: test_brief_check.py（実行のしかたはその先頭）
"""

from __future__ import annotations

import re
import sys
import time

LIMITS = {"問いの数": 5, "見立ての無い問い": 0, "品質の指示の欠け": 0}

# 抜いて書かせると、最初の文が分からないページになった言い回し（2026-12-10 の比べ実験の2本目、no-quality）
QUALITY = ("不要な情報を削ぎ落とし", "用語は初出で一言説明")

QUESTION = re.compile(r"^\s*\d+\.\s+(.*)$", re.M)


def questions(brief: str) -> list[str]:
    return QUESTION.findall(brief)


def count_questions(brief: str) -> tuple[int, str]:
    return len(questions(brief)), ""


def questions_without_hint(brief: str) -> tuple[int, str]:
    bare = [q for q in questions(brief) if "（" not in q and "(" not in q and "例" not in q]
    return len(bare), " / ".join(q[:30] for q in bare)


def missing_quality(brief: str) -> tuple[int, str]:
    missing = [w for w in QUALITY if w not in brief]
    return len(missing), " / ".join(missing)


CHECKS = {
    "問いの数": count_questions,
    "見立ての無い問い": questions_without_hint,
    "品質の指示の欠け": missing_quality,
}


def check(brief: str) -> list[tuple[str, bool, int, int, str, float]]:
    """[(名前, ok, 実測, 上限, 見た物, ms)]"""
    out = []
    for name, fn in CHECKS.items():
        t0 = time.perf_counter()
        value, seen = fn(brief)
        out.append((name, value <= LIMITS[name], value, LIMITS[name], seen, (time.perf_counter() - t0) * 1000))
    return out


def main() -> int:
    with open(sys.argv[1], encoding="utf-8") as f:
        brief = f.read()
    t0 = time.perf_counter()
    results = check(brief)
    total = (time.perf_counter() - t0) * 1000
    for name, ok, value, limit, seen, ms in results:
        why = f"  「{seen[:60]}」" if seen and not ok else ""
        print(f"{'ok' if ok else 'ng'}  {name}  {value} ≤ {limit}  {ms:.2f}ms{why}")
    print(f"検査 {len(results)} / ng {sum(not r[1] for r in results)}（{total:.1f}ms）")
    return 0 if all(r[1] for r in results) else 1


if __name__ == "__main__":
    sys.exit(main())
