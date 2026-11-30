#!/usr/bin/env bash
# Generates thumbnails for images and video wallpapers.
# Video thumbnails are stored as "<original name>.jpg" so they can never
# collide with an image that has the same name.

set -u

CONFIG="$1/config.json"

wallpaper_path="$HOME/$(jq -r '.wallpaper_path' "$CONFIG")"
cache_path="$HOME/$(jq -r '.cache_path' "$CONFIG")"
cache_batch_size=$(jq -r '.cache_batch_size // 20' "$CONFIG")
image_exts=",$(jq -r '.image_extensions // "jpg,jpeg,png,webp,gif"' "$CONFIG" | tr -d ' ' | tr '[:upper:]' '[:lower:]'),"
video_exts=",$(jq -r '.video_extensions // "mp4,webm,mkv,mov,m4v"' "$CONFIG" | tr -d ' ' | tr '[:upper:]' '[:lower:]'),"

mkdir -p "$cache_path"

echo "Wallpaper path: $wallpaper_path"
echo "Cache path: $cache_path"

# Keep at most $cache_batch_size background thumbnail jobs running.
wait_for_slot() {
    if (( cache_batch_size > 0 )); then
        while (( $(jobs -rp | wc -l) >= cache_batch_size )); do
            wait -n
        done
    fi
}

while IFS= read -r -d '' img; do
    filename=$(basename "$img")
    ext="${filename##*.}"
    ext="${ext,,}"

    if [[ "$image_exts" == *",$ext,"* ]]; then
        out="$cache_path/$filename"
        [[ -f "$out" ]] && continue
        echo "Generating thumbnail for $filename"
        convert "$img" -thumbnail x500 -strip -quality 85 "$out" &
        wait_for_slot
    elif [[ "$video_exts" == *",$ext,"* ]]; then
        out="$cache_path/$filename.jpg"
        [[ -f "$out" ]] && continue
        echo "Generating video thumbnail for $filename"
        ffmpegthumbnailer -i "$img" -o "$out" -s 500 -q 8 -t 10% &
        wait_for_slot
    fi
done < <(find "$wallpaper_path" -type f -print0 2>/dev/null)

wait

echo "Thumbnail generation complete."
