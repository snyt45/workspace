#!/usr/bin/env python3
import json
import re
import sys
import tempfile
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
HOOK_LABEL = "【hook comment_check】"
SHEBANG_MARKERS = {"sh": HASH, "bash": HASH, "zsh": HASH, "python": HASH, "python3": HASH, "ruby": HASH, "node": SLASH}
EXAMPLE = re.compile(r"例[:：]")
REASON = re.compile(r"理由[:：]")
QUESTIONS = {
    "理由": (REASON, "外の道具の癖で、自分のコードでは直せない物か確かめる。自分の設計の説明なら、名前と構造で表して消す。"
             "確かめて外の道具の癖だったら、その行を一度消してから、同じ行を書き直す（2回目は通る）。"),
    "例": (EXAMPLE, "処理の説明ではなく、出力や値の具体的な例か確かめる。説明なら、名前と構造で表して消す。"
           "確かめて具体的な例だったら、その行を一度消してから、同じ行を書き直す（2回目は通る）。"),
}
TOOL_DIRECTIVE = re.compile(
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


def comment_body(line: str, markers: tuple[str, ...]) -> str | None:
    marker = next((m for m in markers if line.startswith(m)), None)
    if marker is None or line.startswith("#!"):
        return None
    return line[len(marker):].lstrip("#/*- ")


def is_banned_comment_line(line: str, markers: tuple[str, ...]) -> bool:
    body = comment_body(line, markers)
    return body is not None and not (EXAMPLE.match(body) or REASON.match(body) or TOOL_DIRECTIVE.match(body))


def is_comment_line_starting(prefix: re.Pattern, line: str, markers: tuple[str, ...]) -> bool:
    body = comment_body(line, markers)
    return body is not None and bool(prefix.match(body))


def added_lines(before: str, after: str) -> list[str]:
    old = Counter(line.strip() for line in before.splitlines())
    new = Counter(line.strip() for line in after.splitlines())
    return list((new - old).elements())


def not_yet_questioned(session_id: str, path: Path, lines: list[str]) -> list[str]:
    record = Path(tempfile.gettempdir()) / "claude-comment_check" / f"{session_id}.json"
    questioned = set(json.loads(record.read_text(encoding="utf-8"))) if record.exists() else set()
    first_time = [line for line in lines if f"{path}\t{line}" not in questioned]
    if first_time:
        record.parent.mkdir(parents=True, exist_ok=True)
        questioned.update(f"{path}\t{line}" for line in first_time)
        record.write_text(json.dumps(sorted(questioned), ensure_ascii=False), encoding="utf-8")
    return first_time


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
    added = added_lines(before, after)
    banned = [line for line in added if is_banned_comment_line(line, markers)]
    session_id = hook.get("session_id") or "no-session"
    findings = []
    if banned:
        findings.append(
            f"{path} にコメントを足した:\n"
            + "\n".join(f"- {line}" for line in banned)
            + "\n回避策を説明するコメントなら、コメントを名前に移さず、回避策そのものをファーストプリンシプルで直す（要らなければ消す）。"
            "ほかは、消すか、名前と構造で表す。"
            "「理由: 」で残してよいのは、外の道具の癖のように自分のコードでは直せない物だけ（出力の例は「例: 」）。"
        )
    unconfirmed_count = 0
    for label, (prefix, question) in QUESTIONS.items():
        labeled = [line for line in added if is_comment_line_starting(prefix, line, markers)]
        unconfirmed = not_yet_questioned(session_id, path, labeled)
        if unconfirmed:
            unconfirmed_count += len(unconfirmed)
            findings.append(
                f"{path} に「{label}: 」のコメントを足した:\n"
                + "\n".join(f"- {line}" for line in unconfirmed)
                + f"\n{question}"
            )
    if not findings:
        return
    reason = HOOK_LABEL + "\n\n".join(findings) + "\n直す前に「（hook comment_check の指摘で直す）」と1行書く。"
    notice = f"{HOOK_LABEL}足されたコメント {len(banned) + unconfirmed_count} 行を差し戻した"
    print(json.dumps({"systemMessage": notice, "decision": "block", "reason": reason}, ensure_ascii=False))


if __name__ == "__main__":
    try:
        main()
    except Exception as err:
        print(f"comment_check: {err}", file=sys.stderr)
