#!/usr/bin/env bash
set -euo pipefail

# Consume stdin (executor always writes to it)
cat > /dev/null

STATE_DIR="$HOME/.sidebutton/plugins/screen-record/.state"
PID_FILE="$STATE_DIR/recording.pid"

if [ ! -f "$PID_FILE" ]; then
  echo '{"content":[{"type":"text","text":"No recording in progress."}]}'
  exit 0
fi

pid=$(cat "$PID_FILE")

if ! kill -0 "$pid" 2>/dev/null; then
  rm -f "$PID_FILE"
  echo '{"content":[{"type":"text","text":"No active recording found (stale PID). Cleaned up."}]}'
  exit 0
fi

# Send SIGINT for graceful ffmpeg shutdown (finalizes mp4 container)
kill -INT "$pid" 2>/dev/null || true

# Wait for ffmpeg to finish writing (up to 10 seconds)
for i in $(seq 1 20); do
  if ! kill -0 "$pid" 2>/dev/null; then
    break
  fi
  sleep 0.5
done

# Force kill if still running
if kill -0 "$pid" 2>/dev/null; then
  kill -9 "$pid" 2>/dev/null || true
fi

rm -f "$PID_FILE"

# Find the most recently modified mp4 in recordings dir
RECORDINGS_DIR="$HOME/.sidebutton/recordings"
latest=$(ls -t "$RECORDINGS_DIR"/*.mp4 2>/dev/null | head -1 || true)

if [ -n "$latest" ]; then
  size=$(du -h "$latest" | cut -f1)
  echo '{"content":[{"type":"text","text":"Recording stopped. File: '"$latest"' ('"$size"')"}]}'
else
  echo '{"content":[{"type":"text","text":"Recording stopped. No output file found."}]}'
fi
