#!/bin/bash

# Cached folder to save simulated states
CACHE_DIR="$HOME/.cache/awesome_toggles"
mkdir -p "$CACHE_DIR"

BUTTON="$1"   # wifi, vol, air, bri, bt, mic, crop, sync
ACTION="$2"   # status or toggle

# Default state (WiFi starts on 'on', the others off 'off')
if [ "$BUTTON" = "wifi" ]; then
    DEFAULT="on"
else
    DEFAULT="off"
fi

FILE="$CACHE_DIR/$BUTTON"

# If the status file does not exist, it is created
if [ ! -f "$FILE" ]; then
    echo "$DEFAULT" > "$FILE"
fi

CURRENT=$(cat "$FILE")

if [ "$ACTION" = "status" ]; then
    # Print the current state (read by the dashboard)
    echo "$CURRENT"
elif [ "$ACTION" = "toggle" ]; then
    # Reverse the state by clicking
    if [ "$CURRENT" = "on" ]; then
        NEW="off"
        # Here you can enter real commands in the future (e.g., cmd_to_disable_wifi)
    else
        NEW="on"
        # Here you can enter real commands in the future (e.g., cmd_to_activate_wifi)
    fi
    echo "$NEW" > "$FILE"
    echo "$NEW"
fi
