#!/usr/bin/env python3
"""essence の検査。外に出す日本語の文章（Markdown）を読み、くり返し指摘されたことを機械で拾う。

使い方: python3 lint.py [--type <型>] <file.md> [...]   （- で標準入力）
  --type: types/<型>.md の「必ず要る見出し:」が、見出しか太字の行として全部あるかも見る
見つかったら 1 行ずつ出して、終了コード 1。直さない。

拾うもの（どれも過去の指摘から）:
  経緯    会話や制作の経緯を指す言葉（前の案、今の実装、決定済み、〜に変えた など）
  長い文  1 文が 80 字を超える（コード、表、見出し、URL は除く）
  並べすぎ 1 文か 1 マスに「、」が 4 つ以上（並べるなら表か箇条書きにする）
  括弧の注記 文末の（〜の調査）（〜時点）のような出どころの注記
  よそを探させる 「付録の〜の印」「〜章の表」のように、読み手に別の場所を探させる言い方
  印と凡例  表のマスに同じ注記（（〜））がくり返し付く、または「「〜」が付いた〜は」と印を文で説明している。列にする
"""
import os
import re
import sys

TYPES = os.path.join(os.path.dirname(os.path.dirname(os.path.realpath(__file__))), "types")

PROCESS = [
    "前の案", "前の版", "今の実装", "現在の実装", "決定済み", "に変えた", "に変更した", "に直した",
    "ご要望", "ご指摘", "要望に", "指摘を受け", "前回", "先ほど", "さきほど", "引き継いだ", "読み直して",
    "プロトタイプでは", "このセクションは", "整理中",
]
SOURCE_NOTE = re.compile(r"（[^（）]*(?:調査|時点|確認済み)[^（）]*）")
ELSEWHERE = re.compile(r"(?:付録|[0-9０-９]+ ?章|別紙|後述|前述|上記|下記)[^。]{0,24}(?:印|表|一覧)(?:を付けた|の|に)")
LEGEND = re.compile(r"「[^」]{1,30}」(?:が付いた|の付いた|のある|が付く)")
NOTE_IN_CELL = re.compile(r"（[^（）]{1,20}）")
REPEAT = 3
LONG = 80
COMMAS = 4


def strip_inline(s):
    s = re.sub(r"<[^>]+>", "", s)
    s = re.sub(r"`[^`]*`", "X", s)
    s = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", s)
    s = re.sub(r"https?://\S+", "URL", s)
    return s


def check(name, text):
    found = []
    in_code = False
    notes = {}
    for n, raw in enumerate(text.splitlines(), 1):
        line = raw.rstrip()
        if line.lstrip().startswith("```"):
            in_code = not in_code
            continue
        if in_code or not line.strip() or line.lstrip().startswith("#"):
            continue
        plain = strip_inline(line)
        for w in PROCESS:
            if w in plain:
                found.append((n, f"経緯の言葉「{w}」: 読み手は経緯を知らない。今の設計として書く"))
        for m in SOURCE_NOTE.finditer(plain):
            found.append((n, f"出どころの注記「{m.group(0)}」: 要るなら本文の 1 文に、要らないなら消す"))
        for m in LEGEND.finditer(plain):
            found.append((n, f"印の説明「{m.group(0)}」: 印と凡例をやめ、表の列にする"))
        if plain.lstrip().startswith("|"):
            for m in NOTE_IN_CELL.finditer(plain):
                notes.setdefault(m.group(0), []).append(n)
        for m in ELSEWHERE.finditer(plain):
            found.append((n, f"よそを探させる「{m.group(0)}」: 読み手が要るものは、使う場所に置く"))
        if plain.lstrip().startswith("|"):
            cells = [c for c in plain.strip().strip("|").split("|")]
            if all(set(c.strip()) <= set("-: ") for c in cells):
                continue
            for c in cells:
                if c.count("、") >= COMMAS:
                    found.append((n, f"1 マスに「、」が {c.count('、')} つ: 行を分けるか、短くする"))
            continue
        body = re.sub(r"^\s*(?:[-*]|\d+\.)\s+", "", plain)
        for sentence in re.split(r"(?<=[。！？])", body):
            s = sentence.strip()
            if not s:
                continue
            if len(s) > LONG:
                found.append((n, f"長い文（{len(s)} 字）: 「{s[:24]}…」を 2 文に分ける"))
            if s.count("、") >= COMMAS:
                found.append((n, f"「、」が {s.count('、')} つの文: 表か箇条書きにする"))
    found += list_followed_by_text(text)
    for note, lines in notes.items():
        if len(lines) >= REPEAT:
            found.append((lines[0], f"表のマスに同じ注記「{note}」が {len(lines)} 回: その注記を列にする"))
    found.sort()
    for n, msg in found:
        print(f"{name}:{n}: {msg}")
    return bool(found)


LIST_ITEM = re.compile(r"^\s*(?:[-*]|\d+\.)\s+")


def list_followed_by_text(text):
    """箇条書きの直後に空行なしで段落が続くと、Markdown はその段落を最後の項目に入れてしまう"""
    found = []
    lines = text.splitlines()
    in_code = False
    for n in range(1, len(lines)):
        prev, line = lines[n - 1], lines[n]
        if prev.lstrip().startswith("```"):
            in_code = not in_code
        if in_code or not line.strip() or not LIST_ITEM.match(prev):
            continue
        if LIST_ITEM.match(line) or line.startswith((" ", "\t")) or line.lstrip().startswith(("|", "#", "```", "<")):
            continue
        found.append((n + 1, "箇条書きの直後に空行が無い: この行が前の項目に入る。間に空行を入れる"))
    return found


def required(kind):
    for line in open(os.path.join(TYPES, f"{kind}.md"), encoding="utf-8"):
        if line.startswith("必ず要る見出し:"):
            return [w.strip() for w in line.split(":", 1)[1].split(",") if w.strip()]
    return []


def check_type(name, text, kind):
    labels = [re.sub(r"[#*<>/b\s]", "", l) for l in text.splitlines() if re.match(r"\s*(#|\*\*|<b>)", l)]
    missing = [w for w in required(kind) if not any(w in l for l in labels)]
    for w in missing:
        print(f"{name}: 型 {kind} の見出し「{w}」が無い")
    bad = bool(missing)
    if kind == "agenda":
        bad = check_problem_tables(name, text) or bad
    return bad


def check_problem_tables(name, text):
    """議題の「問題」は、具体の表（今の設定、例の 1 人など）を 1 つ持つ"""
    lines = text.splitlines()
    found = False
    for i, l in enumerate(lines):
        if re.sub(r"[#*<>/b\s]", "", l) != "問題" or not re.match(r"\s*(#|\*\*|<b>)", l):
            continue
        body = []
        for m in lines[i + 1:]:
            if re.match(r"\s*(#|\*\*|<b>)", m):
                break
            body.append(m)
        if not any(re.match(r"\s*(\||<table)", m) for m in body):
            print(f"{name}:{i + 1}: 問題に表が無い: 今の設定か、具体の 1 人で起きることを表にする")
            found = True
    return found


def main(args):
    kind = None
    if args[:1] == ["--type"]:
        kind, args = args[1], args[2:]
    bad = False
    for p in args or ["-"]:
        text = sys.stdin.read() if p == "-" else open(p, encoding="utf-8").read()
        bad = check(p, text) or bad
        if kind:
            bad = check_type(p, text, kind) or bad
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main(sys.argv[1:])
