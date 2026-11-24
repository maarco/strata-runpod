#!/bin/bash
# Tests for scripts/gpu-hunt when the gpu-hunt-many (strata-on) that started it is gone, e.g. after Ctrl-C:
# background hunts ignore Ctrl-C, so they must notice on their own, and a pod caught after that is deleted.
# Run: bash tests/test_hunt.sh
# Offline: curl is a stub on PATH that answers "no capacity" or "caught latepod"; nothing reaches RunPod.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$HERE/.."
fails=0; passes=0
check() { if eval "$2"; then echo "  PASS $1"; passes=$((passes+1)); else echo "  FAIL $1"; fails=$((fails+1)); fi; }
T="$(mktemp -d "${STRATA_TEST_TMP:-$ROOT/.test-tmp}.hunt.XXXXXX")"
mkdir -p "$T/scripts/lib" "$T/scripts/providers" "$T/bin"
cp "$ROOT/scripts/gpu-hunt" "$T/scripts/"; cp "$ROOT/scripts/lib/common.sh" "$T/scripts/lib/"
cp "$ROOT/scripts/providers/runpod.sh" "$T/scripts/providers/"
cat > "$T/bin/curl" <<'EOF'
#!/bin/bash
m=GET; u=""
while [ $# -gt 0 ]; do case "$1" in -X) m="$2"; shift 2 ;; -H|--data-binary) shift 2 ;; -*) shift ;; *) u="$1"; shift ;; esac; done
echo "$m $u" >> "$CALLS"
if [ "$m" = POST ]; then
  sleep "${POST_DELAY:-0}"
  if [ -n "${CATCH:-}" ]; then echo '{"id":"latepod"}'; exit 0; fi
  echo '{"status":400,"detail":"There are no longer any instances available with the requested specifications."}'; exit 22
fi
echo '{}'
EOF
chmod +x "$T/bin/curl"
export PATH="$T/bin:$PATH" RUNPOD_API_KEY=x SSH_PUBLIC_KEY="ssh-ed25519 AAAAtest" HUNT_WON_DIR="$T/won" HUNT_TAG=t
unset CATCH POST_DELAY HUNT_RESULT_FILE

echo "== H1: the parent ends mid-hunt -> the hunt stops at its next try, creating nothing more"
export CALLS="$T/calls1"; : > "$CALLS"
bash -c "'$T/scripts/gpu-hunt' --yes --interval 1 --deadline 1 > '$T/h1.log' 2>&1 & echo \$! > '$T/h1.pid'; sleep 1.5"
sleep 2.5
check "hunt process gone" '! kill -0 "$(cat "$T/h1.pid")" 2>/dev/null'
check "says why it stopped" 'grep -q "the strata-on that started this hunt has ended; stopping" "$T/h1.log"'
check "at most 2 create calls (none after the parent ended)" '[ "$(grep -c "^POST" "$CALLS")" -le 2 ]'

echo "== H2: a create that succeeds after the parent ended -> that pod is deleted at once"
export CALLS="$T/calls2" CATCH=1 POST_DELAY=1; : > "$CALLS"
# the parent ends while the create is in flight (the stub answers after 1 s)
bash -c "'$T/scripts/gpu-hunt' --yes --interval 1 --deadline 1 > '$T/h2.log' 2>&1 & until grep -q ^POST '$CALLS'; do sleep 0.05; done"
sleep 2.5
check "deleted the late pod" 'grep -q "^DELETE .*/pods/latepod" "$CALLS"'
check "says why" 'grep -q "caught pod latepod after the strata-on that asked for it ended; deleting it" "$T/h2.log"'
check "did not claim the win" '[ ! -d "$T/won" ]'

echo "== H3: the parent still there -> a catch is kept (the normal path)"
export CALLS="$T/calls3" CATCH=1 POST_DELAY=0; : > "$CALLS"
"$T/scripts/gpu-hunt" --yes --interval 1 --deadline 1 > "$T/h3.log" 2>&1
check "caught and kept" 'grep -q "caught capacity after 1 attempt(s): latepod" "$T/h3.log" && ! grep -q "^DELETE" "$CALLS"'
check "claimed the win" '[ -d "$T/won" ]'

python3 -c 'import shutil,sys; shutil.rmtree(sys.argv[1])' "$T"
echo; echo "passed $passes, failed $fails"; [ "$fails" = 0 ]
