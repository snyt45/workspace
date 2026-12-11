#!/usr/bin/env zsh
# どれかが失敗したらそこで止める（setup を「完了」にしない）
set -e

echo "macOS システム設定..."
"${0:h}/macos.sh"

echo "Rosetta 2 インストール..."
/usr/bin/pgrep -q oahd || softwareupdate --install-rosetta --agree-to-license

echo "GitHub CLI 認証..."
gh auth status 2>/dev/null || gh auth login

echo "portless の proxy（HTTP）を Mac の起動時に立てる..."
portless service status 2>/dev/null | grep -q 'Installed: yes' || portless service install --no-tls

echo "システム設定完了"
