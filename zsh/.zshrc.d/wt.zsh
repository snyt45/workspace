wt() {
  case $1 in
    cd)  _wt_cd "$2" ;;
    rm)  _wt_rm "$@" ;;
    *)   command wt "$@" ;;
  esac
}

_wt_cd() {
  local dir
  if [[ -z $1 ]]; then
    dir=$(git worktree list --porcelain | sed -n 's/^worktree //p' | fzf --prompt='wt cd> ') || return
  else
    dir=$(command wt path "$1") || return
  fi
  cd "$dir"
}

_wt_rm() {
  local main_checkout
  main_checkout=$(command wt main) || return
  command wt "$@" || return
  _wt_leave_removed_folder "$main_checkout"
}

_wt_leave_removed_folder() {
  if [[ ! -d $PWD ]]; then
    cd "$1"
  fi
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
