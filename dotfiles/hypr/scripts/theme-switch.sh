#!/bin/bash

# Waybar Theme Switcher Script
# Place this in ~/.config/waybar/theme-switch.sh

CONFIG_DIR="$HOME/.config/waybar"
THEMES_DIR="$CONFIG_DIR/themes"
CURRENT_THEME_FILE="$CONFIG_DIR/.current_theme"

# Create themes directory if it doesn't exist
mkdir -p "$THEMES_DIR"

# Function to get current theme
get_current_theme() {
    if [ -f "$CURRENT_THEME_FILE" ]; then
        cat "$CURRENT_THEME_FILE"
    else
        echo "dark"
    fi
}

# Function to set theme
set_theme() {
    local theme=$1
    
    # Copy the selected theme's colors.css
    if [ -f "$THEMES_DIR/colors-$theme.css" ]; then
        cp "$THEMES_DIR/colors-$theme.css" "$CONFIG_DIR/colors.css"
        echo "$theme" > "$CURRENT_THEME_FILE"
        
        # Restart waybar
        killall waybar
        waybar &
        
        # Send notification
        notify-send "Waybar Theme" "Switched to $theme theme" -i preferences-desktop-theme
    else
        notify-send "Error" "Theme '$theme' not found" -i dialog-error
    fi
}

# If run with argument, set that theme
if [ -n "$1" ]; then
    set_theme "$1"
    exit 0
fi

# Otherwise, show rofi menu
CURRENT=$(get_current_theme)

# Define available themes
THEMES="dark\nlight\ngruvbox\nnord\ncatppuccin\nonedark\ndracula\ntokyonight"

# Show rofi menu
SELECTED=$(echo -e "$THEMES" | rofi -dmenu -i -p "Select Theme" \
    -theme ~/.config/hypr/scripts/rofi/waybar-theme-switcher.rasi \
    -selected-row $(echo -e "$THEMES" | grep -n "^$CURRENT$" | cut -d: -f1 | awk '{print $1-1}'))

# Apply selected theme
if [ -n "$SELECTED" ]; then
    set_theme "$SELECTED"
fi