#!/bin/sh
set -eu

label=sh.portless.proxy
domain="gui/$(id -u)"
installed_plist="$HOME/Library/LaunchAgents/$label.plist"

mkdir -p "$HOME/Library/LaunchAgents"
cp "$(dirname "$0")/$label.plist" "$installed_plist"

if launchctl print "$domain/$label" > /dev/null 2>&1; then
  launchctl bootout "$domain/$label"
  while launchctl print "$domain/$label" > /dev/null 2>&1; do sleep 1; done
fi
launchctl bootstrap "$domain" "$installed_plist"
