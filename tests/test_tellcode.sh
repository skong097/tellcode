#!/usr/bin/env bash
# Offline tests for tellcode. Isolates state via a temp XDG_CONFIG_HOME.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$HERE/bin/tellcode"
PASS=0; FAIL=0
check() { # desc, expected, actual
  if [ "$2" = "$3" ]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1));
    echo "FAIL: $1"; echo "  expected: [$2]"; echo "  actual:   [$3]"; fi
}

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export XDG_CONFIG_HOME="$TMP/config"

# default = off
check "default status is off" "off" "$("$BIN" status --quiet)"
# on -> status on
"$BIN" on >/dev/null; check "after on, status on" "on" "$("$BIN" status --quiet)"
# off -> status off
"$BIN" off >/dev/null; check "after off, status off" "off" "$("$BIN" status --quiet)"

# say when OFF -> no output, exit 0
"$BIN" off >/dev/null
out="$("$BIN" say "hello" 2>&1)"; rc=$?
check "say off produces no output" "" "$out"
check "say off exits 0" "0" "$rc"

# say when ON (dry-run) -> prints intent
"$BIN" on >/dev/null
out="$(TELLCODE_DRY_RUN=1 "$BIN" say "hello world" 2>&1)"
check "say on dry-run echoes text" "[tellcode] (dry-run) hello world" "$out"

# say with no text -> usage error exit 2
TELLCODE_DRY_RUN=1 "$BIN" say >/dev/null 2>&1; rc=$?
check "say without text exits 2" "2" "$rc"

# real speak() path (NOT dry-run) with synth FAILING must stay non-fatal: exit 0,
# no "unbound variable" crash (regression guard for the RETURN-trap bug).
FAKEBIN="$TMP/fakebin"; mkdir -p "$FAKEBIN"
printf '#!/usr/bin/env bash\nexit 1\n' > "$FAKEBIN/edge-tts"   # synth always fails
printf '#!/usr/bin/env bash\nexit 0\n' > "$FAKEBIN/ffplay"
chmod +x "$FAKEBIN/edge-tts" "$FAKEBIN/ffplay"
"$BIN" on >/dev/null
err="$(PATH="$FAKEBIN:$PATH" "$BIN" say "leading dash safe" 2>&1)"; rc=$?
check "say with failing synth exits 0 (non-fatal)" "0" "$rc"
case "$err" in *"unbound variable"*) crash=yes;; *) crash=no;; esac
check "say real path has no unbound-variable crash" "no" "$crash"
"$BIN" off >/dev/null

# --- tellcode listen (STT) ---
SILENT="$TMP/silent.wav"
ffmpeg -f lavfi -i anullsrc=r=16000:cl=mono -t 0.5 -y "$SILENT" >/dev/null 2>&1

# listen --file on silence -> prints the "no speech" sentinel, exit 0
out="$("$BIN" listen --file "$SILENT" 2>/dev/null)"; rc=$?
check "listen silent file exits 0" "0" "$rc"
check "listen silent file -> no-speech sentinel" "(인식된 음성 없음)" "$out"

# listen --file on a missing file -> exit 1, empty stdout (error to stderr)
out="$("$BIN" listen --file "$TMP/nope.wav" 2>/dev/null)"; rc=$?
check "listen missing file exits 1" "1" "$rc"
check "listen missing file -> empty stdout" "" "$out"

echo "---"; echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
