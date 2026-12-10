# toypo-lma-builder の作業ごとの環境。wt が読む（実体: ~/.dotfiles/wt/work/toypo-lma-builder/.wt.sh）
# 他のリポジトリで使うときは、このファイルをコピーして中身を書き換える
#
# gitignore 済みの設定ファイル（config.json・.env・apps/core-spa/.env.local）をメインから持ってきて、
# pnpm install をする。DB やサーバーは立てない（pnpm dev は作業の中で手で動かす）。
#
# 置くとき: リポジトリの .git/info/exclude に .wt.sh を足す（リポジトリにはコミットしない）

# メインから持ってくるファイル（メインのチェックアウトからの相対パス）
ignored_files="config.json .env apps/core-spa/.env.local"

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
