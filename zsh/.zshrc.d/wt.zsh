wt() {
  case $1 in
    cd)  _wt_cd "$2" ;;
    new) _wt_new "$@" ;;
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

_wt_new() {
  local branch=${@[-1]}
  command wt "$@" || return
  if _wt_in_herdr; then
    herdr-app do space.new --name "$branch" --folder "$(command wt path "$branch")" --focus false > /dev/null ||
      print -u2 "wt: could not open a herdr space"
  fi
}

_wt_rm() {
  local branch=${@[-1]} main_checkout folder
  main_checkout=$(command wt main) || return
  folder=$(command wt path "$branch" 2> /dev/null)
  command wt "$@" || return
  _wt_leave_removed_folder "$main_checkout"
  if [[ -n $folder ]] && _wt_in_herdr; then
    _wt_close_spaces_of "$folder"
  fi
}

_wt_leave_removed_folder() {
  if [[ ! -d $PWD ]]; then
    cd "$1"
  fi
}

_wt_close_spaces_of() {
  local id
  for id in $(_wt_local_space_ids_of "$1"); do
    herdr-app do space.close --id "$id" --confirmed true > /dev/null ||
      print -u2 "wt: could not close the herdr space $id"
  done
}

_wt_local_space_ids_of() {
  herdr-app ls | jq -r --arg folder "$1" '.spaces[] | select(.folder == $folder and .machine == null) | .id'
}

_wt_in_herdr() {
  [[ -n $HC_TERMINAL_ID ]] && (( $+commands[herdr-app] ))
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
