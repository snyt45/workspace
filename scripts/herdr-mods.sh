#!/bin/sh
# herdr-mods.txt に書いた版どおりに、外の mod を herdr-app に入れる。何度走らせても同じになる。
# 1行ずつ: リポジトリを ~/.cache/herdr-mods/<名前> に取ってきて、書いたコミットに合わせ、その中で入れ方を走らせる。
# 入れ先は $HERDR_APP_HOME（無ければ ~/.config/herdr-app）。herdr-nvim は herdr-app が開いている時だけ入る。
# herdr-nvim の版は、インストーラが --version の tag のリリースを落とす。コミットはその tag の物を書く
set -eu
dotfiles=$(cd "$(dirname "$0")/.." && pwd)
cache="${XDG_CACHE_HOME:-$HOME/.cache}/herdr-mods"
export HERDR_APP_HOME="${HERDR_APP_HOME:-$HOME/.config/herdr-app}"

grep -v -e '^#' -e '^[[:space:]]*$' "$dotfiles/herdr-mods.txt" | while read -r name repo commit how; do
  # 入れたコミットを入れ先に控え、同じなら入れ直さない（herdr-nvim のインストーラは、開いている nvim を閉じる）
  stamp="$HERDR_APP_HOME/.herdr-mods/$name"
  if [ "$(cat "$stamp" 2> /dev/null)" = "$commit" ]; then echo "== $name 入れ済み"; continue; fi
  dir="$cache/$name"
  [ -d "$dir/.git" ] || git clone -q "$repo" "$dir"
  git -C "$dir" cat-file -e "$commit^{commit}" 2> /dev/null || git -C "$dir" fetch -q origin
  git -C "$dir" checkout -q --detach "$commit"
  echo "== $name $(git -C "$dir" log -1 --format='%h %cs')"
  (cd "$dir" && sh -c "$how")
  mkdir -p "$(dirname "$stamp")" && echo "$commit" > "$stamp"
done

# herdr-nvim のインストーラは keys.json のリンクを実ファイルに置き換える。キーの正本は dotfiles なので、リンクに戻す
if [ "$HERDR_APP_HOME" = "$HOME/.config/herdr-app" ]; then "$dotfiles/scripts/link.sh" > /dev/null; fi
