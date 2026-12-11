eval "$(/opt/homebrew/bin/brew shellenv)"

# 補完システムの初期化 (fpath は上の brew shellenv が入れる。compdef を使う設定の読み込みより前に必要)
autoload -Uz compinit && compinit

for f in ~/.zshrc.d/*.zsh(N); do source "$f"; done
