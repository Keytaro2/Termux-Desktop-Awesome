#!/bin/bash

# If we are in the home folder (~), show nothing
if [ "$PWD" = "$HOME" ]; then
    exit 0
fi

# Get just the name of the current folder
folder=$(basename "$PWD")

# Decide which icon to use
case "$folder" in
    ".config") echo " .config" ;;
    "awesome") echo " awesome" ;;
    "nvim") echo " nvim" ;;
    ".cargo") echo " .cargo" ;;
    ".icons"|"icons") echo " $folder" ;;
    ".ssh") echo "󰢬 .ssh" ;;
    ".gnupg") echo "󰢬 .gnupg" ;;
    ".npm") echo " .npm" ;;
    ".dbus") echo " .dbus" ;;
    ".cache") echo "󰃨 .cache" ;;
    "kitty") echo " kitty" ;;
    "xfce4") echo " xfce4" ;;
    "starship") echo " starship" ;;
    "mozilla"|"firefox") echo "󰈹 $folder" ;;
    "terminal"|"alacritty") echo " $folder" ;;
    "desktop") echo " desktop" ;;
    "bin") echo " bin" ;;
    "python") echo " python" ;;
    "Documents"|"documents") echo "󰈙 $folder" ;;
    "Downloads"|"downloads") echo " $folder" ;;
    "Music"|"music") echo " $folder" ;;
    "Pictures"|"pictures") echo " $folder" ;;
    "Github"|"github") echo " $folder" ;;
    "storage") echo " storage" ;;
    
    # DEFAULT ICON FOR EVERYTHING ELSE (like cava)
    *) echo " $folder" ;;
esac
