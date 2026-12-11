# 各リポジトリの .wt.sh が読み込む

# 例: ~/work/toypo-api
source_checkout() {
  shared_git_dir=$(git rev-parse --path-format=absolute --git-common-dir)
  dirname "$shared_git_dir"
}

copy_from_main() {
  for path in "$@"; do
    source="$(source_checkout)/$path"
    [ -e "$source" ] || continue
    parent=$(dirname "$path")
    mkdir -p "$parent"
    cp -cR "$source" "$parent/"
  done
}

trust_mise_config() { mise trust -q 2> /dev/null || true; }
