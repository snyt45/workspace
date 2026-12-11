#!/usr/bin/env python3
"""リポジトリのリードの名前を1つ返す。同じリポジトリにはいつも同じ名前、別のリポジトリには別の名前。

使い方: lead_name.py [--next] [リポジトリ内のフォルダ]（省くと今のフォルダ。worktree は元のリポジトリと同じ扱い）
--next はリードの引き継ぎ用。今と違う空きの名前に割り当て直して返す（元の名前は空きに戻る）。
名前の一覧は agent-cards の characters.json の role が lead の物。対応は STATE に残る。
空きが無いときは、何も書かずに 1 で終わる。
"""
import fcntl
import json
import os
import subprocess
import sys
from pathlib import Path

CHARACTERS = Path(os.environ.get("LEAD_CHARACTERS", "~/.config/herdr-app/mods/agent-cards/characters.json")).expanduser()
STATE = Path(os.environ.get("LEAD_NAMES", "~/.local/state/lead/names.json")).expanduser()


def repo_of(folder):
    git = subprocess.run(
        ["git", "-C", folder, "rev-parse", "--path-format=absolute", "--git-common-dir"],
        capture_output=True, text=True,
    )
    if git.returncode != 0:
        return os.path.realpath(folder)
    common = Path(git.stdout.strip())
    return str(common.parent if common.name == ".git" else common)


def main():
    args = sys.argv[1:]
    renew = "--next" in args
    if renew:
        args.remove("--next")
    folder = args[0] if args else "."
    if not os.path.isdir(folder):
        sys.exit(f"フォルダがありません: {folder}")
    repo = repo_of(folder)
    leads = [c["name"] for c in json.loads(CHARACTERS.read_text())["characters"] if c["role"] == "lead"]

    STATE.parent.mkdir(parents=True, exist_ok=True)
    with open(STATE, "a+") as f:
        fcntl.flock(f, fcntl.LOCK_EX)  # 2人のリードが同時に呼んでも、同じ名前を渡さない
        f.seek(0)
        names = json.loads(f.read() or "{}")  # リポジトリ → 名前
        if renew or repo not in names:
            free = [n for n in leads if n not in names.values()]
            if not free:
                sys.exit(f"リードの名前の空きがありません（{len(leads)}個とも割り当て済み）。使わないリポジトリの行を {STATE} から消すか、キャラクターを足してください")
            names[repo] = free[0]
            f.truncate(0)
            f.write(json.dumps(names, ensure_ascii=False, indent=1) + "\n")
    print(names[repo])


if __name__ == "__main__":
    main()
