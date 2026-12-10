# wt cd <branch>: その作業の場所へ移る（子プロセスの wt は cd できないので、ここだけシェル関数）。
# branch を省くと、メインのチェックアウト（先頭、「(main) <いまの branch>」）と wt ls を fzf で選ぶ。ほかの引数は wt 本体へそのまま渡す。
wt() {
  if [[ $1 != cd ]]; then command wt "$@"; return; fi
  local branch=$2 dir line main_dir
  if [[ -z $branch ]]; then
    main_dir=$(command wt path --main) || return
    line=$({
      printf '(main) %s\t%s\n' "$(git -C "$main_dir" branch --show-current)" "$main_dir"
      command wt ls | jq -r '.[] | "\(.branch)\t\(.path)"'
    } | _wt_pick) || return
    dir=${line##*$'\t'}
  else
    dir=$(command wt path "$branch") || return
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
