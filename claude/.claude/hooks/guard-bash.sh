#!/bin/sh
# Claude Code の PreToolUse hook（Bash）。本番と「反映」の操作を止める。判断はしない。
# 止めるもの:
#   本番を指す語（クラスタ名・アカウント ID など）を含むコマンド。語は下の PRODUCTION_WORDS に1行1語で書く
#   kubectl config（コンテキストの一覧・切り替え）
#   --apply、kubectl apply、terraform apply（反映は私が実行する）
# 止めたら exit 2 で、理由を stderr に出す（Claude に見える）
#
# 本番の語は公開リポジトリに入れないので、dotfiles の外のファイルに置く。
# ファイルが無い・語が1つも無いときは、守りが外れたまま動かないよう、全部の Bash を止める。
PRODUCTION_WORDS="$HOME/.config/claude-guard/production-words"

cmd=$(jq -r '.tool_input.command // ""')

words=$(grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$PRODUCTION_WORDS" 2> /dev/null)
if [ -z "$words" ]; then
  echo "guard-bash: 本番の語のファイル ${PRODUCTION_WORDS} が無いか空なので、Bash を止めています。ユーザーに、本番のクラスタ名と AWS アカウント ID を1行1語で書いて置いてもらってください（docs/manual-setup.md の「Claude Code の本番ガード」）" >&2
  exit 2
fi

while IFS= read -r word; do
  case "$cmd" in
    *"$word"*)
      echo "guard-bash: 本番（${word}）には触らない。本番の値は私が確かめる" >&2
      exit 2 ;;
  esac
done << EOF
$words
EOF

if printf '%s' "$cmd" | grep -Eq -- '(^|[[:space:]])--apply([[:space:]]|$)|(^|[[:space:]&;|])kubectl[[:space:]]+(config|apply)([[:space:]]|$)|(^|[[:space:]&;|])terraform[[:space:]]+apply([[:space:]]|$)'; then
  echo "guard-bash: --apply / kubectl config / kubectl apply / terraform apply は私が実行する。dry run か sandbox の読み取りまで" >&2
  exit 2
fi

exit 0
