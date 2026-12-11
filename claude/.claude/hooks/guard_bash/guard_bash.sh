#!/bin/sh
# Claude Code の PreToolUse hook（Bash）。本番と「反映」の操作を止める。判断はしない。
# 止める物（上から順に調べる）:
#   本番を指す語（クラスタ名・アカウント ID など）を含むコマンド
#   kubectl config（コンテキストの一覧・切り替え）、kubectl apply、terraform apply、--apply という引数
#   brew bundle・brew upgrade と、それを呼ぶ mise のタスク（setup・packages・tools）。アプリと道具が一括で上がる
# 反映と一括の更新はユーザーが自分で実行する。止めたら exit 2 で、理由を stderr に出す（Claude に見える）
#
# 本番の語は、このスクリプトと同じフォルダの production-words（.gitignore 済み）。書き方は production-words.sample。
# ファイルが無い・語が1つも無いときは、守りが外れたまま動かないよう、全部の Bash を止める。
# テスト: test_guard_bash.py（打ち方はその先頭）
PRODUCTION_WORDS="${0%/*}/production-words"

cmd=$(jq -r '.tool_input.command // ""')

stop() {
  echo "【hook guard_bash】$1" >&2
  exit 2
}

# 本番の語。コメントと空行は語ではない
words=$(grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$PRODUCTION_WORDS" 2> /dev/null)
[ -n "$words" ] || stop "本番の語のファイル ${PRODUCTION_WORDS} が無いか空なので、Bash を止めています。ユーザーに、同じフォルダの production-words.sample を production-words に写し、本番のクラスタ名と AWS アカウント ID に書き換えてもらってください"
while IFS= read -r word; do
  case "$cmd" in
    *"$word"*) stop "本番（${word}）には触らない。本番の値はユーザーが確かめる" ;;
  esac
done << EOF
$words
EOF

# 反映の操作。語の境目を決めて、kubectl-config や --apply-x のような別の語には当てない
COMMAND_START='(^|[[:space:]&;|])'  # コマンド名の前: 行頭・空白・& ; |
ARG_START='(^|[[:space:]])'         # 引数の前: 行頭・空白
WORD_END='([[:space:]]|$)'          # 後ろ: 空白・行末
has() { printf '%s' "$cmd" | grep -Eq -- "$1"; }
APPLY_BY_USER="はユーザーが実行する。dry run か sandbox の読み取りまで"

has "${COMMAND_START}kubectl[[:space:]]+config${WORD_END}" && stop "kubectl config ${APPLY_BY_USER}"
has "${COMMAND_START}kubectl[[:space:]]+apply${WORD_END}" && stop "kubectl apply ${APPLY_BY_USER}"
has "${COMMAND_START}terraform[[:space:]]+apply${WORD_END}" && stop "terraform apply ${APPLY_BY_USER}"
has "${ARG_START}--apply${WORD_END}" && stop "--apply ${APPLY_BY_USER}"

# 一括の更新。アプリと道具が全部上がり、壊れても前の版に戻しにくい
UPDATE_BY_USER="はユーザーが実行する（アプリと道具が一括で上がる）"
has "${COMMAND_START}brew[[:space:]]+(bundle|upgrade)${WORD_END}" && stop "brew bundle / brew upgrade ${UPDATE_BY_USER}"
has "${COMMAND_START}mise[[:space:]]+(run|r)[[:space:]]+(setup|packages|tools)${WORD_END}" && stop "mise run setup / packages / tools ${UPDATE_BY_USER}"

exit 0
