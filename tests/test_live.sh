#!/bin/bash
# Tests for the live hunt board in scripts/gpu-hunt-many: a spinner over one line per card, on a terminal only.
# Run: bash tests/test_live.sh
# Offline: gpu-hunt is a stub that "catches" a pod for one card; nothing reaches RunPod.
# shellcheck disable=SC2034  # out and ESC are read inside the check strings (eval)
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$HERE/.."
fails=0; passes=0
check() { if eval "$2"; then echo "  PASS $1"; passes=$((passes+1)); else echo "  FAIL $1"; fails=$((fails+1)); fi; }
# a pseudo-terminal: BSD script on macOS, util-linux script on Linux
pty() { if script -q /dev/null true </dev/null >/dev/null 2>&1; then TERM=xterm script -q /dev/null "$@" </dev/null
        else TERM=xterm script -qec "$(printf '%q ' "$@")" /dev/null </dev/null; fi; }
T="$(mktemp -d "${STRATA_TEST_TMP:-$ROOT/.test-tmp}.live.XXXXXX")"
ESC=$(printf '\033')

# a copy of gpu-hunt-many with a stub gpu-hunt: card A misses twice then catches pod fakepod, card B is rate-limited
# (429) until A has won, then stops (as the real one does)
mkdir -p "$T/scripts/lib"
cp "$ROOT/scripts/gpu-hunt-many" "$T/scripts/"; cp "$ROOT/scripts/lib/common.sh" "$ROOT/scripts/lib/live.sh" "$T/scripts/lib/"
cat > "$T/scripts/gpu-hunt" <<'EOF'
#!/bin/bash
printf '  NOTE:     billing starts the moment one is caught\n' >&2
for i in 1 2 3 4 5 6 7 8 9 10; do
  if [ "$RUNPOD_GPU_TYPE_ID" = "NVIDIA GeForce Card B" ] && [ -d "$HUNT_WON_DIR" ]; then
    printf '\n  another hunt already caught a pod; stopping\n' >&2; exit 0
  fi
  if [ "$RUNPOD_GPU_TYPE_ID" = "NVIDIA GeForce Card A" ] && [ "$i" = 3 ]; then
    mkdir "$HUNT_WON_DIR"
    printf '\n✔ caught capacity after 3 attempt(s): fakepod\n' >&2
    echo '{"id":"fakepod","gpu":{"id":"NVIDIA GeForce Card A"}}' > "$HUNT_RESULT_FILE"
    printf '{\n    "id": "fakepod"\n}\n'
    exit 0
  fi
  if [ "$RUNPOD_GPU_TYPE_ID" = "NVIDIA GeForce Card B" ]; then why="429 Too Many Requests"
  else why="400 There are no longer any instances available"; fi
  printf '\r  [%s/60] no capacity — %s        ' "$i" "$why" >&2
  sleep 1.2
done
exit 1
EOF
chmod +x "$T/scripts/"*

echo "== B1: on a terminal: a spinner, one line per card, the catch, no log-file lines"
out=$(pty "$T/scripts/gpu-hunt-many" "NVIDIA GeForce Card A|NVIDIA GeForce Card B" --yes 2>&1)
check "spinner header" 'echo "$out" | grep -q "⠋ hunting a GPU  00:0"'
check "a plain miss reads no capacity yet" 'echo "$out" | grep -q "Card A  try 2/60  no capacity yet"'
check "any other answer shows as is (a 429)" 'echo "$out" | grep -q "Card B  try 2/60  429 Too Many Requests"'
check "the winner shows its catch" 'echo "$out" | grep -q "Card A  ✔ caught capacity after 3 attempt(s): fakepod"'
check "the other card ends stopped" 'echo "$out" | grep -q "Card B  another hunt already caught a pod; stopping"'
check "redrawn in place (cursor up 3 lines)" 'echo "$out" | grep -q "${ESC}\[3A"'
check "final header says how long it hunted" 'echo "$out" | grep -q "hunted for 00:0"'
check "names the pod caught" 'echo "$out" | grep -q "caught: fakepod NVIDIA GeForce Card A"'
check "no per-card log-file lines on a terminal" '! echo "$out" | grep -q "(log: .runtime"'

echo "== B2: off a terminal: the plain lines, no terminal codes"
out=$("$T/scripts/gpu-hunt-many" "NVIDIA GeForce Card A|NVIDIA GeForce Card B" --yes 2>&1)
check "one log-file line per card" '[ "$(echo "$out" | grep -c "(log: .runtime")" = 2 ]'
check "names the pod caught" 'echo "$out" | grep -q "caught: fakepod"'
check "no terminal codes" '[[ "$out" != *"$ESC"* ]]'

python3 -c 'import shutil,sys; shutil.rmtree(sys.argv[1])' "$T"
echo; echo "passed $passes, failed $fails"; [ "$fails" = 0 ]
