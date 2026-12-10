# toypo-lma-builder の作業ごとの環境。wt が読む（実体: ~/.dotfiles/wt/work/toypo-lma-builder/.wt.sh）
# 他のリポジトリで使うときは、このファイルをコピーして中身を書き換える
#
# gitignore 済みの設定ファイル（config.json・.env・apps/core-spa/.env.local）をメインから持ってきて、
# pnpm install をする。DB やサーバーは立てない。
#
# dev（pnpm dev など、どのコマンドでも）は、worktree の中で普通に打つ。zsh が打つ直前に wt env を読み、
# 同じブランチ名の API の作業があればその住所へ、無ければメインの API へ /api/v2 をつなぐ（wt_env）。
# API の作業を後から作っても消しても、次に打つコマンドから追従する。つなぎ先は PROXY_TARGET で vite に渡る。
# 別のつなぐ側（toypo4store-web / app）も、api_repo と api_default を書き換えて同じ形で使える。
# AI の Bash は zsh のフックが効かないので、wt env を前に付ける: wt env pnpm dev
#
# 置くとき: リポジトリの .git/info/exclude に .wt.sh を足す（リポジトリにはコミットしない）

# メインから持ってくるファイル（メインのチェックアウトからの相対パス）
ignored_files="config.json .env apps/core-spa/.env.local"

# つなぐ先の API。同じブランチ名の作業が無いときは api_default（メインの API）につなぐ
api_repo="$HOME/work/toypo-api"
api_default="http://localhost:3000"

wt_setup() {
  copy_ignored_files

  # node と pnpm は .tool-versions が決める
  mise trust -q 2> /dev/null || true
  mise exec -- pnpm install
}

# メインに無いファイルは飛ばす
copy_ignored_files() {
  for f in $ignored_files; do
    if [ -e "$WT_MAIN/$f" ]; then
      mkdir -p "$(dirname "$f")"
      cp "$WT_MAIN/$f" "$f"
    fi
  done
}

# wt env が呼ぶ。つなぎ先は wt ls の local（http://localhost:<port>）。portless の URL は使わない
wt_env() {
  branch=$(git branch --show-current)
  target=$(wt -C "$api_repo" ls | jq -r --arg b "$branch" '[.[] | select(.branch == $b) | .local // empty] | first // empty')
  echo "PROXY_TARGET=${target:-$api_default}"
}
