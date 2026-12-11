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
    dir=$(git worktree list | fzf --prompt='wt cd> ') || return
    dir=${dir%% *}
  else
    dir=$(command wt path "$1") || return
  fi
  cd "$dir"
}

_wt_new() {
  local created
  created=$(command wt "$@") || return
  print -r -- "$created"
  _wt_in_herdr || return 0
  herdr-app do space.new --name "$(jq -r .branch <<< $created)" --folder "$(jq -r .path <<< $created)" --focus false > /dev/null ||
    print -u2 "wt: could not open a herdr space"
}

_wt_rm() {
  local branch=${@[-1]} target
  target=$(command wt path "$branch" 2> /dev/null)
  _wt_rm_from_outside "$target" "$@" || return
  [[ -z $target ]] || _wt_close_spaces_of "$target"
}

_wt_rm_from_outside() {
  local target=$1
  shift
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

_wt_close_spaces_of() {
  _wt_in_herdr || return 0
  local id
  for id in $(herdr-app ls | jq -r --arg folder "$1" '.spaces[] | select(.folder == $folder and .machine == null) | .id'); do
    herdr-app do space.close --id "$id" --confirmed true > /dev/null ||
      print -u2 "wt: could not close the herdr space $id"
  done
}

_wt_in_herdr() {
  [[ -n $HC_TERMINAL_ID ]] && (( $+commands[herdr-app] ))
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
