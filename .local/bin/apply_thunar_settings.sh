#!/bin/bash

set -euo pipefail

if ! command -v xfconf-query >/dev/null 2>&1; then
    echo "xfconf-query not found; skipping Thunar settings." >&2
    exit 0
fi

set_prop() {
    local prop="$1"
    local type="$2"
    local val="$3"
    xfconf-query -c thunar -p "$prop" -n -t "$type" -s "$val"
}

set_prop "/last-location-bar" string "ThunarLocationButtons"
set_prop "/last-side-pane" string "ThunarShortcutsPane"
set_prop "/last-statusbar-visible" bool true
set_prop "/last-menubar-visible" bool false
set_prop "/last-separator-position" int 190
set_prop "/last-icon-view-zoom-level" string "THUNAR_ZOOM_LEVEL_100_PERCENT"
set_prop "/last-details-view-zoom-level" string "THUNAR_ZOOM_LEVEL_38_PERCENT"
set_prop "/misc-single-click" bool false
set_prop "/misc-folders-first" bool true
set_prop "/misc-middle-click-in-tab" bool true
set_prop "/misc-open-new-window-as-tab" bool true
set_prop "/misc-show-delete-action" bool true
set_prop "/misc-full-path-in-tab-title" bool false
set_prop "/misc-date-style" string "THUNAR_DATE_STYLE_SHORT"
set_prop "/misc-thumbnail-mode" string "THUNAR_THUMBNAIL_MODE_ALWAYS"
set_prop "/misc-thumbnail-draw-frames" bool false
set_prop "/misc-directory-specific-settings" bool true
set_prop "/misc-volume-management" bool true
set_prop "/misc-highlighting-enabled" bool true
