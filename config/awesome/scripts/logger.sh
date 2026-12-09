#!/usr/bin/env bash
# scripts/logger.sh — sends a notice to the Awesome popup.
# Usage:  logger.sh APP TITLE MESSAGE [IMAGE]
# Appends a line to ~/.cache/awesome-notify.queue; ui/notifications.lua reads it
# with `tail -F` (no awesome-client or dbus needed).
Q="$HOME/.cache/awesome-notify.queue"
mkdir -p "$(dirname "$Q")"
clean() { printf '%s' "$1" | tr '\t\r\n' '   '; }
printf '%s\t%s\t%s\t%s\n' \
  "$(clean "${1:-System}")" "$(clean "${2:-Notification}")" \
  "$(clean "${3:-}")" "$(clean "${4:-}")" >> "$Q"
