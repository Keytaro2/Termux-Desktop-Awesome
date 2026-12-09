#!/usr/bin/env bash
# Copy / Delete buttons of the screenshot popup.
# Usage: screenshot_actions.sh copy|delete IMAGE_PATH
ACTION="$1"
IMG="$2"

case "$ACTION" in
  copy)
    [ -f "$IMG" ] || exit 1
    if command -v xclip >/dev/null 2>&1; then
      xclip -selection clipboard -t image/png -i "$IMG" >/dev/null 2>&1 &
      disown 2>/dev/null
    elif command -v termux-clipboard-set >/dev/null 2>&1; then
      termux-clipboard-set "$IMG"
    fi
    ;;
  delete)
    rm -f "$IMG"
    ;;
esac
exit 0
