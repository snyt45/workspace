# wt cd <branch>: その作業の場所へ移る（子プロセスの wt は cd できないので、ここだけシェル関数）。branch は、いまのリポジトリの中から探す。
# branch を省くと、全リポジトリの作業（wt ls --all）と各リポジトリのメインのチェックアウト（「(main) <いまの branch>」）を fzf で選ぶ。
# 行は「リポジトリ名 / branch / 場所」。いまのリポジトリが上。ほかの引数は wt 本体へそのまま渡す。
wt() {
  if [[ $1 != cd ]]; then command wt "$@"; return; fi
  local branch=$2 dir line all current repo main_dir
  if [[ -z $branch ]]; then
    all=$(command wt ls --all) || return
    current=$(basename "$(command wt path --main 2> /dev/null)")
    line=$(
      for repo in ${(f)"$(jq -r --arg c "$current" '[.[].repository] | unique | sort_by(. != $c) | .[]' <<< $all)"}; do
        main_dir=$(jq -r --arg r "$repo" 'first(.[] | select(.repository == $r) | .main)' <<< $all)
        printf '%s\t(main) %s\t%s\n' "$repo" "$(git -C "$main_dir" branch --show-current)" "$main_dir"
        jq -r --arg r "$repo" '.[] | select(.repository == $r) | "\(.repository)\t\(.branch)\t\(.path)"' <<< $all
      done | _wt_pick
    ) || return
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

# worktree の中では、コマンドを打つ直前に wt env を読んで export する（wt_env が決めた値が、そのコマンドに渡る）。
# 作業の外では何もしない。出た後は export した値を消す。cd のときだけ「作業の中か」を調べ、打つたびの負担は wt env 1回
autoload -Uz add-zsh-hook
typeset -g _wt_in_worktree=0
typeset -ga _wt_env_keys=()

_wt_chpwd() {
  local dirs=(${(f)"$(git rev-parse --git-dir --git-common-dir 2> /dev/null)"})
  if (( ${#dirs} == 2 )) && [[ ${dirs[1]:A} != ${dirs[2]:A} ]]; then # git-dir と共通の git-dir が違う = 追加の worktree
    _wt_in_worktree=1
  else
    _wt_in_worktree=0
    local key
    for key in $_wt_env_keys; do unset $key; done
    _wt_env_keys=()
  fi
}

_wt_preexec() {
  (( _wt_in_worktree )) || return 0
  local line key
  _wt_env_keys=()
  for line in ${(f)"$(command wt env 2> /dev/null)"}; do
    key=${line%%=*}
    export "$key=${line#*=}"
    _wt_env_keys+=($key)
  done
}

add-zsh-hook chpwd _wt_chpwd
add-zsh-hook preexec _wt_preexec
_wt_chpwd # 作業の中で開いたシェルのため
