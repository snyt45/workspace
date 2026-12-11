#!/bin/sh
# Claude Code の PreToolUse hook（Bash）。本番と「反映」の操作を止める。判断はしない。
# 止める物（上から順に調べる）:
#   1. 本番を指す語（クラスタ名・アカウント ID など）を含むコマンド
#   2. kubectl config（コンテキストの一覧・切り替え）
#   3. kubectl apply
#   4. terraform apply
#   5. --apply という引数
# 反映（2〜5）はユーザーが自分で実行する。止めたら exit 2 で、理由を stderr に出す（Claude に見える）
#
# 本番の語は、同じフォルダの production-words（.gitignore 済み）に1行1語で置く。書き方は production-words.sample。
# ファイルが無い・語が1つも無いときは、守りが外れたまま動かないよう、全部の Bash を止める。
# テスト: test_guard_bash.py（打ち方はその先頭）
PRODUCTION_WORDS="$HOME/.claude/hooks/guard_bash/production-words"

cmd=$(jq -r '.tool_input.command // ""')

stop() {
  echo "guard-bash: $1" >&2
  exit 2
}

# 1. 本番の語。コメントと空行は語ではない
words=$(grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$PRODUCTION_WORDS" 2> /dev/null)
[ -n "$words" ] || stop "本番の語のファイル ${PRODUCTION_WORDS} が無いか空なので、Bash を止めています。ユーザーに、同じフォルダの production-words.sample を production-words に写し、本番のクラスタ名と AWS アカウント ID に書き換えてもらってください"
while IFS= read -r word; do
  case "$cmd" in
    *"$word"*) stop "本番（${word}）には触らない。本番の値はユーザーが確かめる" ;;
  esac
done << EOF
$words
EOF

# 2〜5. 反映の操作。語の境目を決めて、kubectl-config や --apply-x のような別の語には当てない
COMMAND_START='(^|[[:space:]&;|])'  # コマンド名の前: 行頭・空白・& ; |
ARG_START='(^|[[:space:]])'         # 引数の前: 行頭・空白
WORD_END='([[:space:]]|$)'          # 後ろ: 空白・行末
has() { printf '%s' "$cmd" | grep -Eq -- "$1"; }
APPLY_BY_USER="はユーザーが実行する。dry run か sandbox の読み取りまで"

has "${COMMAND_START}kubectl[[:space:]]+config${WORD_END}" && stop "kubectl config ${APPLY_BY_USER}"
has "${COMMAND_START}kubectl[[:space:]]+apply${WORD_END}" && stop "kubectl apply ${APPLY_BY_USER}"
has "${COMMAND_START}terraform[[:space:]]+apply${WORD_END}" && stop "terraform apply ${APPLY_BY_USER}"
has "${ARG_START}--apply${WORD_END}" && stop "--apply ${APPLY_BY_USER}"

exit 0
