#!/usr/bin/env bash
set -euo pipefail

SUDOERS_PATH="/etc/sudoers.d/sleep-controls"
echo "Removing $SUDOERS_PATH..."
sudo /bin/rm -f "$SUDOERS_PATH"
defaults write com.sleepcontrols.widget passwordlessRuleConfigured -bool false
echo "Removed $SUDOERS_PATH. Sleep Controls will prompt for macOS admin auth when toggling pmset."
