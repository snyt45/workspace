# 各リポジトリの .wt.sh が読み込む

# 例: ~/work/toypo-api
source_checkout() {
  shared_git_dir=$(git rev-parse --path-format=absolute --git-common-dir)
  dirname "$shared_git_dir"
}

# 例: copy_from_main apps/core-spa/.env.local
#     ~/work/toypo-lma-builder/apps/core-spa/.env.local → ./apps/core-spa/.env.local
copy_from_main() { # <メインからの相対パス…>
  for path in "$@"; do
    source="$(source_checkout)/$path"
    [ -e "$source" ] || continue
    parent=$(dirname "$path")
    mkdir -p "$parent"
    cp -cR "$source" "$parent/"
  done
}

trust_mise_config() { mise trust -q 2> /dev/null || true; }
