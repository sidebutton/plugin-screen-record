#!/usr/bin/env bash
set -euo pipefail

RECORDINGS_DIR="$HOME/.sidebutton/recordings"
STATE_DIR="$HOME/.sidebutton/plugins/screen-record/.state"
PID_FILE="$STATE_DIR/recording.pid"

mkdir -p "$RECORDINGS_DIR" "$STATE_DIR"

# Check if already recording
if [ -f "$PID_FILE" ]; then
  pid=$(cat "$PID_FILE")
  if kill -0 "$pid" 2>/dev/null; then
    echo '{"content":[{"type":"text","text":"Recording already in progress (PID '"$pid"'). Stop it first."}]}'
    exit 0
  fi
  # Stale PID file — clean up
  rm -f "$PID_FILE"
fi

# Parse optional filename from stdin JSON
input=$(cat)
filename=$(echo "$input" | grep -oP '"filename"\s*:\s*"[^"]*"' | head -1 | sed 's/.*:.*"\(.*\)"/\1/' || true)

if [ -z "$filename" ]; then
  filename="recording-$(date +%Y%m%d-%H%M%S)"
fi

output_path="$RECORDINGS_DIR/${filename}.mp4"

# Start ffmpeg in background
ffmpeg -f x11grab -framerate 10 -video_size 1920x1080 -i :1.0 \
  -c:v libx264 -preset ultrafast -y "$output_path" \
  </dev/null >/dev/null 2>/dev/null &

ffmpeg_pid=$!

# Verify ffmpeg started
sleep 0.5
if ! kill -0 "$ffmpeg_pid" 2>/dev/null; then
  echo '{"content":[{"type":"text","text":"Failed to start ffmpeg recording."}]}'
  exit 1
fi

echo "$ffmpeg_pid" > "$PID_FILE"

echo '{"content":[{"type":"text","text":"Recording started: '"$output_path"' (PID '"$ffmpeg_pid"')"}]}'
