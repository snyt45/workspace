# toypo-lma-builder の作業ごとの環境。wt が読む（実体: ~/.dotfiles/wt/work/toypo-lma-builder/.wt.sh）
# DB やサーバーは立てない（pnpm dev は作業の中で手で動かす）。
#
# 置くとき: リポジトリの .git/info/exclude に .wt.sh を足す（リポジトリにはコミットしない）

ignored_config_files="config.json .env apps/core-spa/.env.local"

wt_setup() {
  copy_ignored_config_files_from_main
  install_dependencies
}

copy_ignored_config_files_from_main() {
  for file in $ignored_config_files; do
    if [ -e "$WT_MAIN/$file" ]; then
      mkdir -p "$(dirname "$file")"
      cp "$WT_MAIN/$file" "$file"
    fi
  done
}

install_dependencies() {
  mise trust -q 2> /dev/null || true
  mise exec -- pnpm install
}
