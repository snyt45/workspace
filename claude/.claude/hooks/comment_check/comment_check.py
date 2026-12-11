#!/usr/bin/env python3
"""Claude Code の PostToolUse(Edit|Write) hook。今回の編集で足されたコメント行があれば、AI に差し戻す。

対象:  拡張子（無ければ shebang）で言語が分かるコードの、行全体がコメントの行。行の末尾のコメントは見ない
通す:  shebang、ツールへの指示（DIRECTIVE）、出力の例「# 例: …」、コードで表せない理由「# 理由: …」
テスト: test_comment_check.py（上から読めば仕様。実行のしかたはその先頭）
"""

import json
import re
import sys
from collections import Counter
from pathlib import Path

HASH = ("#",)
SLASH = ("//", "/*", "{/*")
DASH = ("--",)
MARKERS = {
    **dict.fromkeys([".sh", ".bash", ".zsh", ".py", ".rb", ".rake"], HASH),
    **dict.fromkeys([".js", ".jsx", ".mjs", ".cjs", ".ts", ".tsx", ".go", ".rs", ".swift"], SLASH),
    ".lua": DASH,
}
SHEBANG_MARKERS = {"sh": HASH, "bash": HASH, "zsh": HASH, "python": HASH, "python3": HASH, "ruby": HASH, "node": SLASH}
ALLOWED = re.compile(r"(例|理由)[:：]")
DIRECTIVE = re.compile(
    r"(shellcheck |eslint|prettier-ignore|biome-ignore|@ts-|@type\b|@jsx|istanbul |c8 |<reference |go:|"
    r"frozen_string_literal:|rubocop:|typed:|type: ?ignore|noqa|pylint:|pyright:|mypy:|ruff:|fmt: ?(on|off|skip)|"
    r"coding[:=])"
)


def markers_for(path: Path, content: str) -> tuple[str, ...]:
    if path.suffix:
        return MARKERS.get(path.suffix, ())
    if not content and path.is_file():
        content = path.read_text(encoding="utf-8", errors="ignore")[:200]
    first = content.split("\n", 1)[0]
    if not first.startswith("#!"):
        return ()
    interpreter = first[2:].split()[-1].rsplit("/", 1)[-1]
    return SHEBANG_MARKERS.get(interpreter, ())


def is_banned(line: str, markers: tuple[str, ...]) -> bool:
    marker = next((m for m in markers if line.startswith(m)), None)
    if marker is None or line.startswith("#!"):
        return False
    body = line[len(marker):].lstrip("#/*- ")
    return not (ALLOWED.match(body) or DIRECTIVE.match(body))


def added_comments(before: str, after: str, markers: tuple[str, ...]) -> list[str]:
    old = Counter(line.strip() for line in before.splitlines())
    new = Counter(line.strip() for line in after.splitlines())
    return [line for line in (new - old).elements() if is_banned(line, markers)]


def before_and_after(hook: dict) -> tuple[str, str]:
    tool_input = hook["tool_input"]
    if hook["tool_name"] == "Edit":
        return tool_input["old_string"], tool_input["new_string"]
    return (hook.get("tool_response") or {}).get("originalFile") or "", tool_input["content"]


def main() -> None:
    hook = json.load(sys.stdin)
    path = Path(hook["tool_input"]["file_path"])
    before, after = before_and_after(hook)
    markers = markers_for(path, after if hook["tool_name"] == "Write" else "")
    found = added_comments(before, after, markers)
    if not found:
        return
    reason = (
        f"{path} にコメントを足した:\n"
        + "\n".join(f"- {line}" for line in found)
        + "\n消すか、名前と構造で表す。外の道具の癖など、コードで表せない理由だけは「理由: 」で始めて残してよい"
        "（出力の例は「例: 」）。"
    )
    print(json.dumps({"decision": "block", "reason": reason}, ensure_ascii=False))


if __name__ == "__main__":
    try:
        main()
    except Exception as err:
        print(f"comment_check: {err}", file=sys.stderr)
