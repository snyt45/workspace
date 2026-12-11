#!/usr/bin/env zsh

# テストは DOTFILES_DIR と HOME を一時フォルダに差し替えて動かす（隣の test_link.py）
DOTFILES_DIR="${DOTFILES_DIR:-$HOME/.dotfiles}"
# リンク対象外の直下ディレクトリ。それ以外の直下ディレクトリはすべて $HOME へリンクされる
# (隠しディレクトリ .git .claude 等は glob で除外される)
EXCLUDE=(docs scripts)

ok=0
ng=0
pruned=0
skipped=0

# src_root配下の全ファイルを dest_root へ同じ相対パスでファイル単位リンクする
link_tree() {
  local src_root="$1" dest_root="$2"
  while read -r src; do
    local rel="${src#$src_root/}"
    local dest="$dest_root/$rel"
    mkdir -p "${dest:h}"
    # 親ディレクトリの実パスが src_root 配下になる場合はスキップ。
    # 宛先が symlink を辿って src_root（dotfiles実ファイル）自身に着地すると、-f が実ファイルを自己参照リンクで破壊する。
    local dest_real="${dest:h:A}"
    if [[ "$dest_real" == "${src_root:A}"/* ]]; then
      echo "  SKIP(自己参照回避): ${dest/#$HOME/~}"
      ((skipped++))
      continue
    fi
    # 宛先が実ファイルのときは、中身が同じ場合だけリンクに置き換える。違うと、dotfiles に取り込む前の変更が消える
    if [[ -f "$dest" && ! -L "$dest" ]] && ! cmp -s "$src" "$dest"; then
      echo "  NG(実ファイルの中身が違う。先に dotfiles へ取り込む): ${dest/#$HOME/~}"
      ((ng++))
      continue
    fi
    ln -sf "$src" "$dest"
    if [[ -L "$dest" && "$(readlink "$dest")" == "$src" ]]; then
      echo "  OK: ${dest/#$HOME/~}"
      linked+=("$dest")
      ((ok++))
    else
      echo "  NG: ${dest/#$HOME/~}"
      ((ng++))
    fi
  done < <(find -L "$src_root" -name __pycache__ -prune -o -type f -not -name '.DS_Store' -not -name '*.swp' -print)
}

# 前回までに張ったリンクの一覧。パッケージやファイルを dotfiles から消しても、ここから消し残しが分かる
# ($HOME 全体を歩かずに済む)。初回は一覧が無いので何も消さない
MANIFEST="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/links.txt"
typeset -a linked=()

# 一覧のうち、dotfiles の中のもう無いファイルを指すリンクを削除し、空になった親ディレクトリを畳む
prune_links() {
  [[ -f "$MANIFEST" ]] || return 0
  local link target
  while read -r link; do
    [[ -L "$link" && ! -e "$link" ]] || continue
    target="$(readlink "$link")"
    [[ "$target" == "$DOTFILES_DIR"/* ]] || continue
    echo "  PRUNE: ${link/#$HOME/~} -> $target"
    rm "$link"
    rmdir "${link:h}" 2>/dev/null
    ((pruned++))
  done < "$MANIFEST"
}

echo "dotfilesのシンボリックリンクを作成中..."

mkdir -p "$HOME/work"

prune_links

for pkg in "$DOTFILES_DIR"/*(N/); do
  (( ${EXCLUDE[(Ie)${pkg:t}]} )) && continue
  link_tree "$pkg" "$HOME"
done

mkdir -p "${MANIFEST:h}"
print -rl -- "${linked[@]}" > "$MANIFEST"

echo
echo "合計: OK=${ok} NG=${ng} PRUNED=${pruned} SKIPPED=${skipped}"
if (( ng > 0 )); then
  echo "一部リンクに失敗しています。確認してください。"
  exit 1
fi
echo "すべてのリンクが正常に作成されました。"
