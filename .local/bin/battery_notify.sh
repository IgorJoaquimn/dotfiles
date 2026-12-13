#!/bin/bash

# Battery levels to notify at (while discharging)
LOW_BATTERY=20
CRITICAL_BATTERY=10
EMERGENCY_BATTERY=5

RUNTIME_DIR="${XDG_RUNTIME_DIR:-/tmp}"
LOCK_FILE="${RUNTIME_DIR}/battery_notify.lock"

# Prevent multiple instances
exec 9>"$LOCK_FILE"
if ! flock -n 9; then
    exit 0
fi

# Find first battery in /sys/class/power_supply
find_battery_path() {
    local ps
    for ps in /sys/class/power_supply/*; do
        if [ -r "$ps/type" ] && [ "$(cat "$ps/type" 2>/dev/null)" = "Battery" ]; then
            echo "$ps"
            return 0
        fi
    done
    return 1
}

# Read battery percentage (integer) and status
get_battery_info() {
    local bat_path="$1"
    if [ -n "$bat_path" ] && [ -r "$bat_path/capacity" ]; then
        PERCENTAGE=$(cat "$bat_path/capacity" 2>/dev/null)
        BAT_STATUS=$(cat "$bat_path/status" 2>/dev/null)
    else
        local upower_dev info
        upower_dev=$(upower -e 2>/dev/null | grep -m1 'battery')
        [ -z "$upower_dev" ] && return 1
        info=$(upower -i "$upower_dev" 2>/dev/null)
        PERCENTAGE=$(echo "$info" | awk '/percentage:/ {gsub(/%/, "", $2); printf "%.0f", $2; exit}')
        BAT_STATUS=$(echo "$info" | awk '/state:/ {print $2; exit}')
        case "$BAT_STATUS" in
            discharging) BAT_STATUS="Discharging" ;;
            charging) BAT_STATUS="Charging" ;;
            fully-charged) BAT_STATUS="Full" ;;
            *) BAT_STATUS="Not charging" ;;
        esac
    fi

    # Strip any decimals/whitespace and validate integer
    PERCENTAGE="${PERCENTAGE%%.*}"
    PERCENTAGE="${PERCENTAGE//[^0-9]/}"
    [ -n "$PERCENTAGE" ]
}

# Check if external power (AC / USB-C) is connected
get_charger_state() {
    local ps
    for ps in /sys/class/power_supply/*; do
        if [ -r "$ps/type" ] && [ "$(cat "$ps/type" 2>/dev/null)" != "Battery" ]; then
            if [ -r "$ps/online" ] && [ "$(cat "$ps/online" 2>/dev/null)" = "1" ]; then
                echo "plugged"
                return 0
            fi
        fi
    done

    if [ "$BAT_STATUS" = "Charging" ] || [ "$BAT_STATUS" = "Full" ]; then
        echo "plugged"
    else
        echo "unplugged"
    fi
}

# Switch power profile and Hyprland compositor effects based on power source
apply_power_mode() {
    local state="$1"
    if [ "$state" = "unplugged" ]; then
        command -v powerprofilesctl >/dev/null 2>&1 && powerprofilesctl set power-saver >/dev/null 2>&1 || true
        if command -v hyprctl >/dev/null 2>&1; then
            hyprctl eval 'hl.config({ decoration = { blur = { enabled = false }, shadow = { enabled = false } } })' >/dev/null 2>&1 \
                || hyprctl --batch "keyword decoration:blur:enabled false; keyword decoration:shadow:enabled false" >/dev/null 2>&1 || true
        fi
    else
        command -v powerprofilesctl >/dev/null 2>&1 && powerprofilesctl set balanced >/dev/null 2>&1 || true
        if command -v hyprctl >/dev/null 2>&1; then
            hyprctl eval 'hl.config({ decoration = { blur = { enabled = true }, shadow = { enabled = true } } })' >/dev/null 2>&1 \
                || hyprctl --batch "keyword decoration:blur:enabled true; keyword decoration:shadow:enabled true" >/dev/null 2>&1 || true
        fi
    fi
}

check_battery() {
    # Re-discover battery path if it disappeared/changed
    if [ -n "$BAT_PATH" ] && [ ! -r "$BAT_PATH/capacity" ]; then
        BAT_PATH=$(find_battery_path)
    fi

    if ! get_battery_info "$BAT_PATH"; then
        return
    fi

    CURRENT_CHARGER_STATE=$(get_charger_state)

    # --- Power Mode & Charger Plug/Unplug Notifications ---
    if [ -z "$LAST_CHARGER_STATE" ]; then
        apply_power_mode "$CURRENT_CHARGER_STATE"
    elif [ "$CURRENT_CHARGER_STATE" != "$LAST_CHARGER_STATE" ]; then
        apply_power_mode "$CURRENT_CHARGER_STATE"
        if [ "$CURRENT_CHARGER_STATE" = "plugged" ]; then
            notify-send -u low -h string:x-dunst-stack-tag:battery \
                "Charger Connected" \
                "Battery is now charging (${PERCENTAGE}%)." \
                -i ac-adapter-symbolic
        else
            notify-send -u low -h string:x-dunst-stack-tag:battery \
                "Charger Disconnected" \
                "Running on battery (${PERCENTAGE}%)." \
                -i battery-symbolic
        fi
    fi
    LAST_CHARGER_STATE="$CURRENT_CHARGER_STATE"

    # --- Low Battery Notifications ---
    if [ "$BAT_STATUS" = "Discharging" ]; then
        if [ "$PERCENTAGE" -le "$EMERGENCY_BATTERY" ] && [ "$NOTIFIED_LEVEL" -lt 3 ]; then
            notify-send -u critical -h string:x-dunst-stack-tag:battery \
                "Battery Critically Low (${PERCENTAGE}%)" \
                "Plug in your charger immediately! System will shut down very soon." \
                -i battery-level-0-symbolic
            NOTIFIED_LEVEL=3
        elif [ "$PERCENTAGE" -le "$CRITICAL_BATTERY" ] && [ "$NOTIFIED_LEVEL" -lt 2 ]; then
            notify-send -u critical -h string:x-dunst-stack-tag:battery \
                "Battery Critical (${PERCENTAGE}%)" \
                "Plug in your charger now." \
                -i battery-level-10-symbolic
            NOTIFIED_LEVEL=2
        elif [ "$PERCENTAGE" -le "$LOW_BATTERY" ] && [ "$NOTIFIED_LEVEL" -lt 1 ]; then
            notify-send -u normal -h string:x-dunst-stack-tag:battery \
                "Battery Low (${PERCENTAGE}%)" \
                "Consider plugging in your charger." \
                -i battery-level-20-symbolic
            NOTIFIED_LEVEL=1
        fi
    else
        # Reset warning state once no longer discharging
        NOTIFIED_LEVEL=0
    fi
}

BAT_PATH=$(find_battery_path)
if [ -z "$BAT_PATH" ] && ! upower -e 2>/dev/null | grep -q 'battery'; then
    # Desktop PC without battery: exit cleanly
    exit 0
fi

# Wait briefly for notification daemon on session startup
for _ in 1 2 3 4 5; do
    pgrep -x dunst >/dev/null 2>&1 && break
    sleep 1
done

LAST_CHARGER_STATE=""
# Monotonic warning level while discharging: 0=ok, 1=low, 2=critical, 3=emergency
NOTIFIED_LEVEL=0

# Initial check
check_battery

# React instantly to kernel/udev power_supply events, with a 30s fallback check
if command -v udevadm >/dev/null 2>&1; then
    exec 3< <(exec 9>&-; exec stdbuf -oL udevadm monitor --udev --subsystem-match=power_supply 2>/dev/null)
    UDEV_PID=$!
    trap 'kill "$UDEV_PID" 2>/dev/null || true' EXIT

    while true; do
        if read -r -t 30 -u 3 line; then
            [[ "$line" == UDEV* ]] || continue
            # Coalesce rapid bursts of events (e.g., USB-C + BAT0 firing together)
            while read -r -t 0.05 -u 3 _; do :; done
            check_battery
        else
            rc=$?
            if [ "$rc" -ge 128 ]; then
                check_battery
            else
                sleep 5
                check_battery
            fi
        fi
    done
else
    while true; do
        sleep 5
        check_battery
    done
fi
