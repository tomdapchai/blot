#!/bin/sh
# Captures the note editor for a human to look at.
#
# Seeds a demo note, launches this tree's Blot against a throwaway support
# directory, captures only that window with Cap, and kills only the process it
# started. The machine's real ~/Library/Application Support/Blot, the user's
# preferences and any Blot they opened themselves are left alone: the support
# directory override covers the notes folder, the session and the preference
# set, and the window is identified by a title that exists only for this run.
set -eu

cd "$(dirname "$0")"

NAME=${1:-editor}
OUT=".superpowers/sdd/snapshots"
mkdir -p "$OUT"

./build.sh >/dev/null

WORK=$(mktemp -d)
SUPPORT=$(mktemp -d)
APP_PID=
cleanup() {
    if [ -n "$APP_PID" ]; then
        kill "$APP_PID" 2>/dev/null || true
        wait "$APP_PID" 2>/dev/null || true
        APP_PID=
    fi
    rm -rf "$SUPPORT" "$WORK"
}
# Installed before anything else that can fail, so an early exit still leaves no
# throwaway directory and no orphaned Blot behind.
trap cleanup EXIT INT TERM

# The window title has to be unique per run: it is how this capture finds its
# own window, so another run's demo or a window the user opens mid-run cannot
# match it.
TITLE="UI Check $RANDOM$$"
NOTE="$WORK/$TITLE.note"
python3 Resources/demo/make_note.py "$WORK" "$TITLE"

# The demo fixture's height plus a margin. Its three stacked images do not fit
# on this display, so the capture window is allowed to be taller than the
# screen (see MainWindowController's CaptureWindow). If the fixture grows, this
# has to grow with it.
HEIGHT=1420

# Blot windows that already exist belong to the user, never to this capture.
# A failed listing aborts here, before anything is launched, rather than
# leaving an empty baseline that would make any Blot window eligible.
cap targets windows --json > "$WORK/windows-before.json"
python3 -c '
import json, sys
for window in json.load(open(sys.argv[1])):
    if window.get("ownerName") == "Blot":
        print(window["id"])
' "$WORK/windows-before.json" > "$WORK/baseline"

# The binary is launched directly rather than through `open`, so the support
# directory override applies to this process and the pid is ours to kill.
BLOT_SUPPORT_DIR="$SUPPORT" BLOT_WINDOW_HEIGHT="$HEIGHT" \
    "$PWD/Blot.app/Contents/MacOS/Blot" "$NOTE" &
APP_PID=$!
sleep 2

python3 - "$OUT/$NAME.png" "$WORK/baseline" "$TITLE" "$HEIGHT" <<'CAPTURE'
import json
import subprocess
import sys
import time

out, baseline_path, title, height = sys.argv[1:5]
requested = float(height)
with open(baseline_path) as handle:
    baseline = {line.strip() for line in handle if line.strip()}

def list_windows():
    raw = subprocess.run(["cap", "targets", "windows", "--json"],
                         capture_output=True, text=True).stdout
    try:
        return json.loads(raw)
    except json.JSONDecodeError:
        return []

def frame_height(window_id):
    for window in list_windows():
        if str(window.get("id")) == str(window_id):
            return window.get("bounds", {}).get("height")
    return None

# The window id changes on every relaunch, so the window list is read again
# immediately before each attempt, and a failed capture is retried instead of
# being reported as a missing window.
deadline = time.time() + 20
seen = []
while time.time() < deadline:
    windows = list_windows()
    ours = [w for w in windows
            if w.get("ownerName") == "Blot" and str(w["id"]) not in baseline]
    seen = ours
    # That window is titled after the note it has open, so it only counts once
    # the demo note has loaded.
    ready = [w for w in ours if w.get("name") == title]
    for window in ready:
        result = subprocess.run(
            ["cap", "screenshot", "--window", str(window["id"]),
             "--path", out, "--json"],
            capture_output=True, text=True,
        )
        if result.returncode != 0:
            continue
        try:
            png = json.loads(result.stdout)
        except json.JSONDecodeError:
            png = {}
        # A harness that silently captured a clamped or resized window would
        # hand back a picture that is missing the bottom of the note, so the
        # frame is measured again after the capture and compared with the file.
        frame = frame_height(window["id"])
        problems = []
        if frame is None:
            problems.append("could not read the window height afterwards")
        else:
            if frame < requested:
                problems.append(
                    "window is %.0f pt tall but asked for %.0f: it was clamped or resized"
                    % (frame, requested))
            if png.get("height") != 2 * frame:
                problems.append(
                    "captured %s px tall for a %.0f pt window: expected %.0f px at 2x"
                    % (png.get("height"), frame, 2 * frame))
        if problems:
            print("capture height check failed: " + "; ".join(problems),
                  file=sys.stderr)
            sys.exit(1)
        print(result.stdout.strip())
        sys.exit(0)
    time.sleep(0.5)

print("Blot window titled %r not found; saw: %s" % (title, seen or "none"),
      file=sys.stderr)
sys.exit(1)
CAPTURE

echo "captured $OUT/$NAME.png"
