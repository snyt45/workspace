#!/usr/bin/env python3
"""まだ誰も使っていないキャラクターの名前を、ランダムに1つ返す。

使い方: pick_name.py lead|worker
名前の一覧は agent-cards の characters.json の、その role の物。
使用中かどうかは、生きている端末の name ラベル（hc）で見る。返しただけでは使用中にならないので、次を呼ぶ前にラベルを付ける。
空きが無いときは、何も出さずに 1 で終わる。
"""
import json
import os
import random
import subprocess
import sys
from pathlib import Path

CHARACTERS = Path(os.environ.get("LEAD_CHARACTERS", "~/.config/herdr-app/mods/agent-cards/characters.json")).expanduser()


def used(name):
    hc = subprocess.run(["hc", "ls", "--json", "--label", f"name={name}"], capture_output=True, text=True, check=True)
    return bool(json.loads(hc.stdout)["terminals"])


def main():
    if sys.argv[1:] not in (["lead"], ["worker"]):
        sys.exit("使い方: pick_name.py lead|worker")
    names = [c["name"] for c in json.loads(CHARACTERS.read_text())["characters"] if c["role"] == sys.argv[1]]
    random.shuffle(names)
    for name in names:
        if not used(name):
            print(name)
            return
    sys.exit(1)


if __name__ == "__main__":
    main()
