#!/usr/bin/env zsh
set -e

echo "Finder: show the path bar, hidden files and extensions"
defaults write com.apple.finder ShowPathbar -bool true
defaults write com.apple.finder AppleShowAllFiles -bool true
defaults write NSGlobalDomain AppleShowAllExtensions -bool true

echo "menu bar: always show sound"
defaults -currentHost write com.apple.controlcenter Sound -int 18
defaults write com.apple.controlcenter "NSStatusItem Visible Sound" -bool true
defaults write com.apple.controlcenter "NSStatusItem Preferred Position Sound" -float 100

echo "keyboard: F1, F2... as standard function keys, fastest key repeat"
defaults write NSGlobalDomain com.apple.keyboard.fnState -bool true
defaults write NSGlobalDomain KeyRepeat -int 2
defaults write NSGlobalDomain InitialKeyRepeat -int 15

echo "hot corners: none"
for corner in tl tr bl br; do
  defaults write com.apple.dock wvous-$corner-corner -int 1
  defaults write com.apple.dock wvous-$corner-modifier -int 0
done

echo "installing Rosetta 2..."
/usr/bin/pgrep -q oahd || softwareupdate --install-rosetta --agree-to-license

echo "logging in to the GitHub CLI..."
gh auth status 2>/dev/null || gh auth login

echo "starting the portless proxy (HTTP) at login..."
./scripts/portless-proxy/install.sh

echo "system setup done"
