wt() {
  case $1 in
    cd) _wt_cd "$2" ;;
    rm) _wt_rm "$@" ;;
    *)  command wt "$@" ;;
  esac
}

_wt_cd() {
  local dir
  if [[ -z $1 ]]; then
    dir=$(git worktree list | fzf --prompt='wt cd> ') || return
    dir=${dir%% *}
  else
    dir=$(command wt path "$1") || return
  fi
  cd "$dir"
}

_wt_rm() {
  local branch=${@[-1]} target
  target=$(command wt path "$branch" 2> /dev/null)
  if [[ -z $target || ${PWD:A}/ != "${target:A}"/* ]]; then
    command wt "$@"
    return
  fi
  local previous_dir=$PWD main_checkout
  main_checkout=$(git worktree list --porcelain | sed -n '1s/^worktree //p')
  cd "$main_checkout" || return
  command wt "$@" || {
    local exit_status=$?
    cd "$previous_dir"
    return $exit_status
  }
}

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
