#!/usr/bin/env zsh
set -e

echo "macOS settings..."
./scripts/macos.sh

echo "installing Rosetta 2..."
/usr/bin/pgrep -q oahd || softwareupdate --install-rosetta --agree-to-license

echo "logging in to the GitHub CLI..."
gh auth status 2>/dev/null || gh auth login

echo "starting the portless proxy (HTTP) at login..."
./scripts/portless-proxy/install.sh

echo "system setup done"
