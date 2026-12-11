#!/usr/bin/env python3
"""自分の画面のステータス行から、使用量（5h と 7d の %）を読んで「5h 47% 7d 56%」と出す。
lead スキルが作業者のモデルを選ぶのに使う。書式は隣の statusline.py が持つ（usage_pattern）。
読めなければ理由を言って 1 で終わる。空や古い数は返さない。
5h か 7d の片方だけある行は、無い方を 0% と読む（その窓にまだ使用が無いと、Claude Code が値を渡さず、statusline.py は欄を出さない）。

  statusline-usage.py [<hc の番号>]   既定は $HC_TERMINAL_ID（自分の画面）
"""
import os, re, subprocess, sys

from statusline import usage_pattern

LABELS = ('5h', '7d')
PATTERNS = {label: re.compile(usage_pattern(label)) for label in LABELS}


def fail(why):
    sys.exit(f'statusline-usage: {why}')


def screen(terminal):
    r = subprocess.run(['hc', 'read', '--lines', '0', terminal], capture_output=True, text=True)
    if r.returncode != 0:
        fail(f'hc read {terminal} が失敗しました: {r.stderr.strip()}')
    return r.stdout.splitlines()


# ステータス行は画面の下にあるので、下から探して最初に 5h か 7d の欄がある行を使う
def usage(lines):
    for line in reversed(lines):
        found = {label: PATTERNS[label].search(line) for label in LABELS}
        if any(found.values()):
            return {label: m.group(1) if m else '0' for label, m in found.items()}
    fail('画面に 5h か 7d の欄があるステータス行が見つかりません'
         '（ステータス行が出ていないか、statusline.py の書式が変わった）')


def main():
    terminal = sys.argv[1] if len(sys.argv) > 1 else os.environ.get('HC_TERMINAL_ID') or fail('$HC_TERMINAL_ID がありません（hc の端末の中で動かす）')
    print(' '.join(f'{label} {pct}%' for label, pct in usage(screen(terminal)).items()))


if __name__ == '__main__':
    main()
