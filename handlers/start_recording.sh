#!/usr/bin/env bash
set -euo pipefail

RECORDINGS_DIR="$HOME/.sidebutton/recordings"
STATE_DIR="$HOME/.sidebutton/plugins/screen-record/.state"
PID_FILE="$STATE_DIR/recording.pid"
FFMPEG_LOG="$STATE_DIR/ffmpeg.log"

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

# Record the inherited X display rather than a hardcoded one. The SideButton
# server sets DISPLAY on its systemd unit and the plugin executor passes its
# full env through, so $DISPLAY is the display the desktop actually runs on
# (e.g. Xvfb :10 on a provisioned runner). Hardcoding :1.0 captured a display
# that does not exist on these VMs, so ffmpeg failed and nothing was recorded.
# Fall back to :0 when DISPLAY is unset.
display="${DISPLAY:-:0}"

# Remove any same-named leftover first so the "is the output growing?" check
# below reflects only THIS capture. ffmpeg opens its input (the display) before
# it truncates the output, so a failed capture (bad display) dies without ever
# touching the file — a pre-existing clip of the same name would otherwise be
# mistaken for live frames and report a false "Recording started".
rm -f "$output_path"

# Start ffmpeg in the background, keeping its stderr (the only place ffmpeg
# logs) so we can surface the real error if the capture never starts.
ffmpeg -f x11grab -framerate 10 -video_size 1920x1080 -i "$display" \
  -c:v libx264 -preset ultrafast -y "$output_path" \
  </dev/null >/dev/null 2>"$FFMPEG_LOG" &

ffmpeg_pid=$!

# Confirm the capture actually started. A dying ffmpeg can still satisfy a
# single immediate `kill -0` — a bad display makes ffmpeg exit ~0.2s in, so the
# old `sleep 0.5; kill -0` check raced its death and reported false success.
# Wait for a longer settle: treat "still alive" as the decisive signal, and
# break early once the output file begins to grow (the happy path).
started=false
for _ in $(seq 1 20); do            # up to ~2s (20 × 0.1s)
  sleep 0.1
  if ! kill -0 "$ffmpeg_pid" 2>/dev/null; then
    break                           # ffmpeg exited → failed to open the display
  fi
  if [ -s "$output_path" ]; then
    started=true                    # alive AND writing frames → capture running
    break
  fi
done
# Survived the whole settle window without dying → it is capturing even if the
# muxer has not flushed its header to disk yet.
if [ "$started" = false ] && kill -0 "$ffmpeg_pid" 2>/dev/null; then
  started=true
fi

if [ "$started" = false ]; then
  # Reap the dead process and drop the empty/garbage output so list_recordings
  # does not show a phantom clip.
  wait "$ffmpeg_pid" 2>/dev/null || true
  rm -f "$output_path"
  # On a non-zero exit the executor returns the handler's STDERR (stdout is
  # discarded), so write the diagnostic there to make the failure visible to
  # the caller instead of a bare "Handler exited with code 1".
  {
    echo "start_recording: ffmpeg failed to capture display ${display} — no recording started."
    echo "----- ffmpeg stderr (tail) -----"
    tail -n 20 "$FFMPEG_LOG" 2>/dev/null || true
  } >&2
  exit 1
fi

echo "$ffmpeg_pid" > "$PID_FILE"

echo '{"content":[{"type":"text","text":"Recording started: '"$output_path"' on display '"$display"' (PID '"$ffmpeg_pid"')"}]}'
