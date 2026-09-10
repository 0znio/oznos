#!/bin/bash

# Wallpaper selector script using rofi and swww
# Usage: ./wallpaper-selector.sh

WALLPAPER_DIR="$HOME/Pictures/wallpapers"
CACHE_DIR="$HOME/.cache/wallpaper-selector"
CURRENT_WALLPAPER_FILE="$HOME/.cache/current_wallpaper"
THUMBNAIL_DIR="$CACHE_DIR/thumbnails"

# Create necessary directories
mkdir -p "$CACHE_DIR" "$THUMBNAIL_DIR"

# Function to generate thumbnail
generate_thumbnail() {
    local img="$1"
    local thumb="$THUMBNAIL_DIR/$(basename "$img").thumb.jpg"
    
    if [ ! -f "$thumb" ]; then
        convert "$img" -resize 300x200^ -gravity center -extent 300x200 "$thumb" 2>/dev/null || {
            # Fallback if ImageMagick is not available
            cp "$img" "$thumb"
        }
    fi
    echo "$thumb"
}

# Check if wallpaper directory exists
if [ ! -d "$WALLPAPER_DIR" ]; then
    notify-send "Wallpaper Selector" "Wallpaper directory not found: $WALLPAPER_DIR" -u critical
    exit 1
fi

# Get list of images
mapfile -t images < <(find "$WALLPAPER_DIR" -type f \( -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.png" -o -iname "*.webp" \) | sort)

if [ ${#images[@]} -eq 0 ]; then
    notify-send "Wallpaper Selector" "No wallpapers found in $WALLPAPER_DIR" -u normal
    exit 1
fi

# Build rofi menu entries
menu_entries=""
for img in "${images[@]}"; do
    basename=$(basename "$img")
    # Remove extension for cleaner display
    name="${basename%.*}"
    # Create entry with icon (thumbnail path as metadata)
    menu_entries+="$name\x00icon\x1f$img\n"
done

# Show rofi menu
selected=$(echo -e "$menu_entries" | rofi -dmenu -i \
    -theme ~/.config/hypr/scripts/rofi/wallpaper-selector.rasi \
    -p "Choose Wallpaper" \
    -show-icons \
    -me-select-entry '' \
    -me-accept-entry 'MousePrimary')

if [ -n "$selected" ]; then
    # Find the full path of selected wallpaper
    for img in "${images[@]}"; do
        basename=$(basename "$img")
        name="${basename%.*}"
        if [ "$name" = "$selected" ]; then
            echo "$img";
            # Set wallpaper using set-wallpaper script
            "$HOME/.config/hypr/scripts/set-wallpaper.sh" "$img"
            exit 0
        fi
    done
fi
