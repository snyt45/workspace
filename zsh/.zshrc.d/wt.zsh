wt() {
  local main_checkout worktree
  case $1 in
    cd)
      if [[ -n $2 ]]; then
        worktree=$(command wt path "$2") || return
      else
        worktree=$(git worktree list --porcelain | sed -n 's/^worktree //p' | fzf --prompt='wt cd> ') || return
      fi
      cd "$worktree"
      ;;
    rm)
      main_checkout=$(command wt main) || return
      command wt "$@" || return
      if [[ ! -d $PWD ]]; then
        cd "$main_checkout"
      fi
      ;;
    *)
      command wt "$@"
      ;;
  esac
}

_wt() {
  if (( CURRENT == 2 )); then
    compadd new rm start stop ls path cd
  elif [[ $words[2] == (cd|path|rm|start|stop) ]]; then
    local -a branches
    branches=(${(f)"$(git worktree list --porcelain 2>/dev/null | sed -n 's|^branch refs/heads/||p')"})
    compadd -a branches
  fi
}
compdef _wt wt
