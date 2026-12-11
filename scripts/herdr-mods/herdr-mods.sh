#!/bin/sh
# herdr-mods.txt に書いた版どおりに、herdr-app の部品を入れる。何度走らせても同じになる。
# 1行ずつ: リポジトリを ~/.cache/herdr-mods/<名前> に取ってきて、書いたコミットに合わせ、その中で入れ方を走らせる。
# 入れ先は $HERDR_APP_HOME（無ければ ~/.config/herdr-app）。入れたコミットを入れ先に控え、同じなら入れ直さない。
# herdr-nvim のように Herdr が動いていないと入らない物がある。動いていなければ、裏で開いて待つ。
# それでも通らなければ、入れ方の失敗は「Herdr を開いてから mise run herdr-mods」と出して飛ばす（setup は止めない。控えは書かないので、次に打てば入る）。
# テストは HERDR_MODS_LIST（一覧のファイル）と HERDR_WAIT_SECONDS（待つ秒数）を差し替えて動かす（隣の test_herdr_mods.py）
set -eu
dotfiles=$(cd "$(dirname "$0")/../.." && pwd)
cache="${XDG_CACHE_HOME:-$HOME/.cache}/herdr-mods"
list="${HERDR_MODS_LIST:-$dotfiles/herdr-mods.txt}"
export HERDR_APP_HOME="${HERDR_APP_HOME:-$HOME/.config/herdr-app}"

herdr_ready() { herdr-app status > /dev/null 2>&1; }

# Herdr が動いていなければ裏で開き、答えるまで待つ。答えなければ 1
start_herdr() {
  herdr_ready && return 0
  command -v herdr-app > /dev/null || return 1
  open -g -a Herdr 2> /dev/null || return 1
  waited=0
  while [ "$waited" -lt "${HERDR_WAIT_SECONDS:-60}" ]; do
    herdr_ready && return 0
    sleep 1
    waited=$((waited + 1))
  done
  return 1
}

entries=$(grep -v -e '^#' -e '^[[:space:]]*$' "$list")
skipped=no
while read -r name repo commit how; do
  stamp="$HERDR_APP_HOME/.herdr-mods/$name"
  if [ "$(cat "$stamp" 2> /dev/null)" = "$commit" ]; then echo "== $name 入れ済み"; continue; fi
  case $repo in \~/*) repo="$HOME/${repo#\~/}" ;; esac  # ~/work/... を、家のフォルダのパスに
  dir="$cache/$name"
  [ -d "$dir/.git" ] || git clone -q "$repo" "$dir"
  git -C "$dir" cat-file -e "$commit^{commit}" 2> /dev/null || git -C "$dir" fetch -q origin
  git -C "$dir" checkout -q --detach "$commit"
  echo "== $name $(git -C "$dir" log -1 --format='%h %cs')"
  start_herdr || true
  if ! (cd "$dir" && sh -c "$how"); then
    # Herdr が答えるのに失敗したなら本当の失敗。答えないなら、Herdr が要る物が入らなかっただけ
    herdr_ready || { echo "== $name: Herdr が動いていないので、一部は入っていません。Herdr を開いてから mise run herdr-mods" >&2; skipped=yes; continue; }
    echo "== $name: 入れ方が失敗しました" >&2
    exit 1
  fi
  mkdir -p "$(dirname "$stamp")" && echo "$commit" > "$stamp"
done << EOF2
$entries
EOF2

# herdr-nvim のインストーラは keys.json のリンクを実ファイルに置き換える。キーの正本は dotfiles なので、リンクに戻す
if [ "$HERDR_APP_HOME" = "$HOME/.config/herdr-app" ]; then "$dotfiles/scripts/link/link.sh" > /dev/null; fi
[ "$skipped" = no ] || echo "Herdr が動いていないため、入っていない物があります。Herdr を開いてから mise run herdr-mods を打ってください"
