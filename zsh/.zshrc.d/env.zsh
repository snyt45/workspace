export EDITOR=nvim

# 理由: ~/.local/bin には Herdr の hc・herdr-app・herdr-core が入る
export PATH="$HOME/bin:$HOME/.local/bin:$PATH"

export FZF_DEFAULT_OPTS="--ansi -e --prompt='QUERY> ' --layout=reverse --border=rounded --height 100%"
