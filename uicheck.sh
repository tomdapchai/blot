#!/bin/sh
# Captures the note editor for a human to look at.
#
# Seeds a demo note, launches this tree's Blot against a throwaway support
# directory, captures only that window with Cap, and kills only the process it
# started. The machine's real ~/Library/Application Support/Blot and any Blot
# the user opened themselves are left alone: the environment override keeps
# this instance out of the real folder, and the window is identified by the id
# that appeared after the launch, not by "a Blot window".
set -eu

cd "$(dirname "$0")"

NAME=${1:-editor}
OUT=".superpowers/sdd/snapshots"
mkdir -p "$OUT"

./build.sh >/dev/null

WORK=$(mktemp -d)
SUPPORT=$(mktemp -d)
NOTE="$WORK/UI Check.note"
python3 Resources/demo/make_note.py "$NOTE"

# Blot windows that already exist belong to the user, never to this capture.
# A failed listing aborts here, before anything is launched, rather than
# leaving an empty baseline that would make any "UI Check" window eligible.
cap targets windows --json > "$WORK/windows-before.json"
python3 -c '
import json, sys
for window in json.load(open(sys.argv[1])):
    if window.get("ownerName") == "Blot":
        print(window["id"])
' "$WORK/windows-before.json" > "$WORK/baseline"

APP_PID=
cleanup() {
    if [ -n "$APP_PID" ]; then
        kill "$APP_PID" 2>/dev/null || true
        wait "$APP_PID" 2>/dev/null || true
        APP_PID=
    fi
    rm -rf "$SUPPORT" "$WORK"
}
trap cleanup EXIT INT TERM

# The binary is launched directly rather than through `open`, so the support
# directory override applies to this process and the pid is ours to kill.
# BLOT_WINDOW_HEIGHT is the demo note's height plus a margin: its three stacked
# images do not fit on this display, so the capture window is allowed to be
# taller than the screen (see MainWindowController's CaptureWindow).
BLOT_SUPPORT_DIR="$SUPPORT" BLOT_WINDOW_HEIGHT=1420 \
    "$PWD/Blot.app/Contents/MacOS/Blot" "$NOTE" &
APP_PID=$!
sleep 2

python3 - "$OUT/$NAME.png" "$WORK/baseline" <<'CAPTURE'
import json
import subprocess
import sys
import time

out = sys.argv[1]
with open(sys.argv[2]) as handle:
    baseline = {line.strip() for line in handle if line.strip()}

# The window id changes on every relaunch, so the window list is read again
# immediately before each attempt, and a failed capture is retried instead of
# being reported as a missing window.
deadline = time.time() + 20
seen = []
while time.time() < deadline:
    raw = subprocess.run(["cap", "targets", "windows", "--json"],
                         capture_output=True, text=True).stdout
    try:
        windows = json.loads(raw)
    except json.JSONDecodeError:
        windows = []
    ours = [w for w in windows
            if w.get("ownerName") == "Blot" and str(w["id"]) not in baseline]
    seen = ours
    # That window is titled after the note it has open, so it only counts once
    # the demo note has loaded.
    ready = [w for w in ours if w.get("name") == "UI Check"]
    for window in ready:
        result = subprocess.run(
            ["cap", "screenshot", "--window", str(window["id"]),
             "--path", out, "--json"],
            capture_output=True, text=True,
        )
        if result.returncode == 0:
            print(result.stdout.strip())
            sys.exit(0)
    time.sleep(0.5)

print("Blot window showing the demo note not found; saw: %s" % (seen or "none"),
      file=sys.stderr)
sys.exit(1)
CAPTURE

echo "captured $OUT/$NAME.png"
