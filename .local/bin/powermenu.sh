#!/usr/bin/env bash
set -euo pipefail

# Minimalist Tokyo Night Power Menu for Hyprland (Rofi dmenu)

LOCK="󰌾  Lock"
SUSPEND="󰤄  Suspend"
LOGOUT="󰍃  Logout"
REBOOT="󰜉  Reboot"
SHUTDOWN="󰐥  Shutdown"

OPTIONS="${LOCK}\n${SUSPEND}\n${LOGOUT}\n${REBOOT}\n${SHUTDOWN}"

THEME_OVERRIDE='
window {
    width: 320px;
    padding: 14px;
    location: center;
    anchor: center;
}
mainbox {
    children: [ listview ];
    spacing: 0px;
}
listview {
    lines: 5;
    columns: 1;
    fixed-height: true;
    spacing: 4px;
    scrollbar: false;
}
element {
    padding: 10px 14px;
    border-radius: 8px;
}
element-icon {
    enabled: false;
}
'

chosen="$(printf '%b' "$OPTIONS" | rofi -dmenu -i -p "Power" -no-custom -theme-str "$THEME_OVERRIDE" || true)"

case "$chosen" in
    "$LOCK")
        if command -v hyprlock >/dev/null 2>&1; then
            exec hyprlock
        else
            notify-send -u normal -t 4000 -i system-lock-screen-symbolic \
                "Lock Screen Unavailable" \
                "Install hyprlock: sudo pacman -S hyprlock"
        fi
        ;;
    "$SUSPEND")
        systemctl suspend
        ;;
    "$LOGOUT")
        hyprctl dispatch 'hl.dsp.exit()'
        ;;
    "$REBOOT")
        systemctl reboot
        ;;
    "$SHUTDOWN")
        systemctl poweroff
        ;;
    *)
        exit 0
        ;;
esac
