# 各リポジトリの .wt.sh が読み込む共通の部品（実体: ~/.dotfiles/wt/.config/wt/common.sh）
# worktree の中で読み込む

main_checkout=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")

# メインの同じ相対パスへ持ってくる。メインに無いものは飛ばす。-c: APFS の copy-on-write で速い
copy_from_main() { # <ファイルやフォルダ…>
  for file in "$@"; do
    if [ -e "$main_checkout/$file" ]; then
      mkdir -p "$(dirname "$file")"
      cp -cRH "$main_checkout/$file" "$(dirname "$file")/"
    fi
  done
}

trust_mise_config() { mise trust -q 2> /dev/null || true; }
