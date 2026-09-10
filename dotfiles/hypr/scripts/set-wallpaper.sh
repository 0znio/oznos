#!/bin/bash

# Set wallpaper script using awww
# Usage: ./set-wallpaper.sh [path-to-image]

CURRENT_WALLPAPER_FILE="$HOME/.cache/current_wallpaper"
WALLPAPER_DIR="$HOME/Pictures/wallpapers"

# Function to send notifications safely
send_notification() {
    local title="$1"
    local message="$2"
    local image="$3"
    local urgency="${4:-normal}"
    
    if command -v notify-send &> /dev/null; then
        if [ -n "$image" ] && [ -f "$image" ]; then
            notify-send "$title" "$message" -i "$image" -t 3000 -u "$urgency" 2>/dev/null || true
        else
            notify-send "$title" "$message" -t 3000 -u "$urgency" 2>/dev/null || true
        fi
    fi
}

# Function to set wallpaper
set_wallpaper() {
    local img="$1"
    
    if [ ! -f "$img" ]; then
        send_notification "Wallpaper Setter" "Image not found: $img" "" "critical"
        return 1
    fi
    
    # Ensure awww-daemon is running
    if ! pgrep -x awww-daemon > /dev/null; then
        awww-daemon &
        disown
        sleep 1  # Give the daemon a moment to initialize
    fi
    
    # Set wallpaper using awww
    # Basic usage: awww img <image>
    # Transition options: --transition-type, --transition-pos, --transition-duration, --transition-fps
    # The new wallpaper grows out as a circle from the top-right corner.

    awww img "$img" --transition-type grow --transition-pos top-right --transition-duration 1.5 --transition-fps 60
    
    if [ $? -eq 0 ]; then
        # Save current wallpaper path
        echo "$img" > "$CURRENT_WALLPAPER_FILE"
        send_notification "Wallpaper Changed" "$(basename "$img")" "$img" "normal"
    else
        send_notification "Wallpaper Setter" "Failed to set wallpaper" "" "critical"
        return 1
    fi
}

# Main logic
if [ -n "$1" ]; then
    set_wallpaper "$1"
else
    if [ -f "$CURRENT_WALLPAPER_FILE" ]; then
        last_wallpaper=$(cat "$CURRENT_WALLPAPER_FILE")
        if [ -f "$last_wallpaper" ]; then
            set_wallpaper "$last_wallpaper"
        else
            send_notification "Wallpaper Setter" "Last wallpaper not found. Please select a new one." "" "normal"
            exit 1
        fi
    else
        send_notification "Wallpaper Setter" "No wallpaper selected yet. Please choose one." "" "normal"
        exit 1
    fi
fi
