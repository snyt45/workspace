eval "$(zoxide init zsh)"

# 理由: エディタや LSP のように対話しないツールは mise activate を通らないので、shims を PATH に入れる
export PATH="$HOME/.local/share/mise/shims:$PATH"
eval "$(mise activate zsh)"

[ -s /opt/homebrew/share/zsh-autosuggestions/zsh-autosuggestions.zsh ] && source /opt/homebrew/share/zsh-autosuggestions/zsh-autosuggestions.zsh
