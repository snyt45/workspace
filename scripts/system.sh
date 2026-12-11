#!/usr/bin/env zsh
# 新しい Mac の初回設定: macOS の設定 → Rosetta 2 → GitHub CLI の認証。mise run system（setup からも）で走る
# どれかが失敗したらそこで止める（setup を「完了」にしない）
set -e

echo "macOS システム設定..."
"${0:h}/macos.sh"

echo "Rosetta 2 インストール..."
/usr/bin/pgrep -q oahd || softwareupdate --install-rosetta --agree-to-license

echo "GitHub CLI 認証..."
gh auth status 2>/dev/null || gh auth login

echo "システム設定完了"
