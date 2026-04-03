#!/usr/bin/env bash
set -euo pipefail

# Consume stdin (executor always writes to it)
cat > /dev/null

RECORDINGS_DIR="$HOME/.sidebutton/recordings"

if [ ! -d "$RECORDINGS_DIR" ]; then
  echo '{"content":[{"type":"text","text":"No recordings directory found."}]}'
  exit 0
fi

files=$(ls -1 "$RECORDINGS_DIR"/*.mp4 2>/dev/null || true)

if [ -z "$files" ]; then
  echo '{"content":[{"type":"text","text":"No recordings found."}]}'
  exit 0
fi

listing=""
while IFS= read -r f; do
  size=$(du -h "$f" | cut -f1)
  modified=$(stat -c '%Y' "$f" 2>/dev/null || stat -f '%m' "$f" 2>/dev/null)
  date_str=$(date -d "@$modified" '+%Y-%m-%d %H:%M:%S' 2>/dev/null || date -r "$modified" '+%Y-%m-%d %H:%M:%S' 2>/dev/null)
  basename=$(basename "$f")
  listing="${listing}${basename}  ${size}  ${date_str}\n"
done <<< "$files"

# Escape for JSON
listing_escaped=$(printf '%b' "$listing" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr '\n' '|' | sed 's/|/\\n/g; s/\\n$//')

echo '{"content":[{"type":"text","text":"Recordings in '"$RECORDINGS_DIR"':\n'"$listing_escaped"'"}]}'
