# toypo-lma-builder の作業ごとの環境。wt が読む（実体: ~/.dotfiles/wt/work/toypo-lma-builder/.wt.sh）
# DB やサーバーは立てない（pnpm dev は作業の中で手で動かす）。
#
# 置くとき: リポジトリの .git/info/exclude に .wt.sh を足す（リポジトリにはコミットしない）

. ~/.config/wt/common.sh

wt_setup() {
  copy_from_main config.json .env apps/core-spa/.env.local
  trust_mise_config
  mise exec -- pnpm install
}
