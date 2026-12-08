#!/usr/bin/env bash
set -euo pipefail

USER_NAME="${1:-$(id -un)}"
SUDOERS_PATH="/etc/sudoers.d/sleep-controls"

if [[ ! "$USER_NAME" =~ ^[a-zA-Z0-9._-]+$ ]] || [[ "$USER_NAME" == -* ]]; then
    echo "Error: invalid username '$USER_NAME'" >&2
    exit 1
fi

TMPFILE="$(mktemp /tmp/sleep-controls-sudoers.XXXXXX)"
trap 'rm -f "$TMPFILE"' EXIT

cat > "$TMPFILE" <<EOF
# Managed by SleepControls desktop widget
# Grants passwordless access ONLY to toggling battery sleep disable via pmset.
${USER_NAME} ALL=(root) NOPASSWD: /usr/bin/pmset -b disablesleep 0, /usr/bin/pmset -b disablesleep 1
EOF

chmod 0440 "$TMPFILE"
echo "Validating sudoers rule with visudo..."
sudo /usr/sbin/visudo -cf "$TMPFILE"

echo "Installing $SUDOERS_PATH..."
sudo /bin/mkdir -p /etc/sudoers.d
sudo /usr/sbin/chown root:wheel "$TMPFILE"
sudo /bin/mv "$TMPFILE" "$SUDOERS_PATH"
sudo /bin/chmod 0440 "$SUDOERS_PATH"
sudo /usr/sbin/chown root:wheel "$SUDOERS_PATH"

# Hint to the widget UI that passwordless mode is ready
defaults write com.sleepcontrols.widget passwordlessRuleConfigured -bool true

echo "Installed $SUDOERS_PATH successfully."
echo "Allowed passwordless commands for '$USER_NAME':"
echo "  sudo /usr/bin/pmset -b disablesleep 0"
echo "  sudo /usr/bin/pmset -b disablesleep 1"
