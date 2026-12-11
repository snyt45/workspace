eval "$(/opt/homebrew/bin/brew shellenv)"

# 理由: compinit は、fpath を入れる brew shellenv の後、compdef を使う設定より前に要る
autoload -Uz compinit && compinit

for f in ~/.zshrc.d/*.zsh; do source "$f"; done
