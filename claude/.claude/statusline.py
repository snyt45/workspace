#!/usr/bin/env python3
"""Claude Code のステータス行: モデル │ ctx │ 5h │ 7d。各欄は「名前 棒 N%」で、棒は true color のグラデーション。
画面からこの行を読む statusline-usage.py は、ここの usage_pattern() で書式を知る（書式の正本はこのファイル）。"""
import json, sys

if sys.platform == 'win32':
    sys.stdout.reconfigure(encoding='utf-8')

BLOCKS = ' ▏▎▍▌▋▊▉█'
EMPTY = '░'
SEP = '│'
R = '\033[0m'
DIM = '\033[2m'

def gradient(pct):
    if pct < 50:
        r = int(pct * 5.1)
        return f'\033[38;2;{r};200;80m'
    else:
        g = int(200 - (pct - 50) * 4)
        return f'\033[38;2;255;{max(g,0)};60m'

def bar(pct, width=10):
    pct = min(max(pct, 0), 100)
    filled = pct * width / 100
    full = int(filled)
    frac = int((filled - full) * 8)
    b = '█' * full
    if full < width:
        b += BLOCKS[frac]
        b += EMPTY * (width - full - 1)
    return b

def fmt(label, pct):
    p = round(pct)
    return f'{label} {gradient(pct)}{bar(pct)} {p}%{R}'

def usage_pattern(label):
    """fmt(label, …) の欄を、色を抜いた画面の文字として読む形。% の数字を捕まえる"""
    import re  # 読む側だけが使う。毎回のステータス行の表示では読み込まない
    return rf'{SEP} {re.escape(label)} [{re.escape(BLOCKS + EMPTY)}]+ (\d+)%'

# 欄の名前と、Claude Code が渡す JSON の中の場所（その下の used_percentage を出す）
FIELDS = [
    ('ctx', 'context_window'),
    ('5h', 'rate_limits', 'five_hour'),
    ('7d', 'rate_limits', 'seven_day'),
]

def main():
    data = json.load(sys.stdin)
    parts = [data.get('model', {}).get('display_name', 'Claude')]
    for label, *path in FIELDS:
        node = data
        for key in path:
            node = node.get(key, {})
        if node.get('used_percentage') is not None:
            parts.append(fmt(label, node['used_percentage']))

    print(f'{DIM}{SEP}{R}'.join(f' {p} ' for p in parts), end='')

if __name__ == '__main__':
    main()
