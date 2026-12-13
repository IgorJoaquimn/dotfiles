#!/usr/bin/env bash
set -euo pipefail

# OSD notification helper for volume, microphone, and screen brightness (Dunst)
# Usage: osd_notify.sh {volume-up|volume-down|volume-mute|mic-mute|brightness-up|brightness-down}

STACK_TAG="osd"
OSD_TIMEOUT=1800

notify_osd() {
    local urgency="$1"
    local timeout="$2"
    local icon="$3"
    local title="$4"
    local body="$5"
    local value="${6:-}"

    if [[ -n "$value" ]]; then
        notify-send \
            -u "$urgency" \
            -t "$timeout" \
            -h "string:x-dunst-stack-tag:${STACK_TAG}" \
            -h "int:value:${value}" \
            -i "$icon" \
            "$title" "$body"
    else
        notify-send \
            -u "$urgency" \
            -t "$timeout" \
            -h "string:x-dunst-stack-tag:${STACK_TAG}" \
            -i "$icon" \
            "$title" "$body"
    fi
}

handle_volume() {
    local action="$1"

    if ! command -v wpctl >/dev/null 2>&1; then
        notify_osd normal 4000 "audio-volume-muted-symbolic" "Audio Control Unavailable" "Install wireplumber (wpctl) to control volume"
        exit 0
    fi

    case "$action" in
        volume-up)
            wpctl set-mute @DEFAULT_AUDIO_SINK@ 0
            wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+
            ;;
        volume-down)
            wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-
            ;;
        volume-mute)
            wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle
            ;;
    esac

    local raw vol icon label
    raw="$(wpctl get-volume @DEFAULT_AUDIO_SINK@)"
    vol="$(LC_ALL=C awk '{ printf "%d", ($2 * 100) + 0.5 }' <<< "$raw")"
    (( vol < 0 )) && vol=0
    (( vol > 100 )) && vol=100

    if [[ "$raw" == *"[MUTED]"* ]]; then
        icon="audio-volume-muted-symbolic"
        label="Muted (${vol}%)"
    else
        label="${vol}%"
        if (( vol == 0 )); then
            icon="audio-volume-muted-symbolic"
        elif (( vol <= 33 )); then
            icon="audio-volume-low-symbolic"
        elif (( vol <= 66 )); then
            icon="audio-volume-medium-symbolic"
        else
            icon="audio-volume-high-symbolic"
        fi
    fi

    notify_osd low "$OSD_TIMEOUT" "$icon" "Volume" "$label" "$vol"
}

handle_mic_mute() {
    if ! command -v wpctl >/dev/null 2>&1; then
        notify_osd normal 4000 "microphone-sensitivity-muted-symbolic" "Microphone Control Unavailable" "Install wireplumber (wpctl) to control microphone"
        exit 0
    fi

    wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle

    local raw icon label
    raw="$(wpctl get-volume @DEFAULT_AUDIO_SOURCE@)"

    if [[ "$raw" == *"[MUTED]"* ]]; then
        icon="microphone-sensitivity-muted-symbolic"
        label="Muted"
    else
        icon="microphone-sensitivity-high-symbolic"
        label="Active"
    fi

    notify_osd low "$OSD_TIMEOUT" "$icon" "Microphone" "$label"
}

handle_brightness() {
    local action="$1"

    if ! command -v brightnessctl >/dev/null 2>&1; then
        notify_osd normal 4000 "display-brightness-symbolic" "Brightness Control Unavailable" "Install brightnessctl: sudo pacman -S brightnessctl"
        exit 0
    fi

    case "$action" in
        brightness-up)
            brightnessctl -e4 -n2 set 5%+ >/dev/null
            ;;
        brightness-down)
            brightnessctl -e4 -n2 set 5%- >/dev/null
            ;;
    esac

    local pct
    pct="$(brightnessctl -m | awk -F, '{gsub(/%/,"",$4); print $4}')"
    pct="${pct//[^0-9]/}"
    pct="${pct:-0}"
    (( pct < 0 )) && pct=0
    (( pct > 100 )) && pct=100

    notify_osd low "$OSD_TIMEOUT" "display-brightness-symbolic" "Brightness" "${pct}%" "$pct"
}

case "${1:-}" in
    volume-up|volume-down|volume-mute)
        handle_volume "$1"
        ;;
    mic-mute)
        handle_mic_mute
        ;;
    brightness-up|brightness-down)
        handle_brightness "$1"
        ;;
    *)
        echo "Usage: $(basename "$0") {volume-up|volume-down|volume-mute|mic-mute|brightness-up|brightness-down}" >&2
        exit 1
        ;;
esac
