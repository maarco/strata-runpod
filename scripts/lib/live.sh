#!/usr/bin/env bash
# Live terminal lines for the long waits (the GPU hunt, the model download): a spinner line redrawn in place.
# Only when stderr is a terminal; pipes, logs and the tests get the plain lines they always got.
#   live_ok          true on a terminal that can redraw
#   live_line TEXT   draw "<spinner> TEXT" over the current line, cut to the terminal width (no newline)
#   live_clear       wipe that line, so the next printed line starts clean (no-op off a terminal)
#   live_mmss SECS   04:12
LIVE_SPIN=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
LIVE_I=0
LIVE_COLS=100

live_ok() { [[ -t 2 && "${TERM:-dumb}" != dumb ]]; }
live_cols() {   # sets LIVE_COLS from the terminal (a fresh pty can say 0 columns: keep 100 then)
  local c; c="$(stty size </dev/tty 2>/dev/null)" || c=""
  c="${c#* }"
  if [[ "$c" =~ ^[0-9]+$ ]] && (( c >= 20 )); then LIVE_COLS="$c"; fi
  return 0
}
live_line() {
  live_cols
  printf '\r\033[K%s %s' "${LIVE_SPIN[LIVE_I % 10]}" "${1:0:LIVE_COLS - 3}" >&2
  LIVE_I=$(( LIVE_I + 1 ))
}
live_clear() { if live_ok; then printf '\r\033[K' >&2; fi; }
live_mmss() { printf '%02d:%02d' $(( $1 / 60 )) $(( $1 % 60 )); }
