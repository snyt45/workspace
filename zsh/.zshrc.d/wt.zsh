# wt cd [branch]: その作業の場所へ移る（子プロセスの wt は cd できないので、ここだけシェル関数）。
# branch を省くと、いまのリポジトリの worktree（メインも含む）を fzf で選ぶ。ほかの引数は wt 本体へそのまま渡す。
wt() {
  if [[ $1 != cd ]]; then command wt "$@"; return; fi
  local dir
  if [[ -z $2 ]]; then
    dir=$(git worktree list | _wt_pick) || return
    dir=${dir%% *}
  else
    dir=$(command wt path "$2") || return
  fi
  cd "$dir"
}

_wt_pick() { fzf --prompt='wt cd> '; } # 一覧から1行選ぶ（テストでは差し替える）

# wt cd の後にブランチ名を補完する（wt ls は呼ばず git だけで引く）
_wt() {
  if (( CURRENT == 2 )); then
    compadd new rm ls path cd
  elif [[ $words[2] == (cd|path|rm) ]]; then
    local -a branches
    branches=(${(f)"$(git worktree list --porcelain 2>/dev/null | sed -n 's|^branch refs/heads/||p')"})
    compadd -a branches
  fi
}
compdef _wt wt
