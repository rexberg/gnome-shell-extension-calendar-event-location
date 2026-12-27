#!/bin/bash
# Seeds a calendar, starts headless GNOME Shell with the extension, and checks
# the date menu's event list through org.gnome.Shell.Eval (needs --unsafe-mode).
set -euo pipefail

UUID=$(python3 -c 'import json; print(json.load(open("/src/metadata.json"))["uuid"])')
echo "--- $(gnome-shell --version)"

# Install the extension as the zip would: only the packed files.
EXT=$HOME/.local/share/gnome-shell/extensions/$UUID
mkdir -p "$EXT"
cp /src/{metadata.json,extension.js,eds.js,stylesheet.css} "$EXT/"
gsettings set org.gnome.shell enabled-extensions "['$UUID']"
gsettings set org.gnome.shell disable-extension-version-validation true

# Seed the built-in local calendar.
TODAY=$(date -u +%Y%m%d)
YESTERDAY=$(date -u -d yesterday +%Y%m%d)
CAL=$HOME/.local/share/evolution/calendar/system
mkdir -p "$CAL"
cat > "$CAL/calendar.ics" <<ICS
BEGIN:VCALENDAR
VERSION:2.0
PRODID:-//calendar-event-location//test//EN
BEGIN:VEVENT
UID:single@test
DTSTAMP:${TODAY}T000000Z
DTSTART:${TODAY}T100000Z
DTEND:${TODAY}T110000Z
SUMMARY:Single event
LOCATION:Conference Room\, Floor 2
END:VEVENT
BEGIN:VEVENT
UID:recurring@test
DTSTAMP:${TODAY}T000000Z
DTSTART:${YESTERDAY}T080000Z
DTEND:${YESTERDAY}T083000Z
RRULE:FREQ=DAILY
SUMMARY:Recurring event
LOCATION:Kitchen
END:VEVENT
BEGIN:VEVENT
UID:nolocation@test
DTSTAMP:${TODAY}T000000Z
DTSTART:${TODAY}T140000Z
DTEND:${TODAY}T150000Z
SUMMARY:No location event
END:VEVENT
END:VCALENDAR
ICS

ARGS=(--headless --virtual-monitor 1280x720 --unsafe-mode)
gnome-shell --help 2>&1 | grep -q -- '--wayland' && ARGS+=(--wayland)
LOG=$(mktemp)
gnome-shell "${ARGS[@]}" >"$LOG" 2>&1 &
SHELL_PID=$!
trap 'kill $SHELL_PID 2>/dev/null; wait $SHELL_PID 2>/dev/null || true' EXIT

shell_eval() {
    gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell \
        --method org.gnome.Shell.Eval "$1" 2>/dev/null
}

# Wait for the shell to come up.
for _ in $(seq 60); do
    shell_eval 1 | grep -q '^(true' && break
    if ! kill -0 $SHELL_PID 2>/dev/null; then echo "gnome-shell exited:"; cat "$LOG"; exit 1; fi
    sleep 1
done

QUERY='(() => {
    const ext = Main.extensionManager.lookup("'"$UUID"'");
    const dm = Main.panel.statusArea.dateMenu;
    if (!dm.menu.isOpen) dm.menu.open();
    const item = dm._eventsItem;
    return {
        state: ext?.state ?? null,
        error: ext?.error ? String(ext.error) : null,
        loading: item._eventSource?.isLoading ?? null,
        events: [...item._eventsList].map(b => (b.get_children?.() ?? [b]).map(c => c.text ?? "")),
    };
})()'

# Expected: summary -> location ("" = no location line).
CHECK='
import ast, json, sys
expect = {"Single event": "Conference Room, Floor 2", "Recurring event": "Kitchen", "No location event": ""}
mode = sys.argv[1]
out = sys.stdin.read().strip()
out = out.replace("(true,", "(True,", 1).replace("(false,", "(False,", 1)
ok, raw = ast.literal_eval(out)
if not ok:
    print("   eval failed:", raw); sys.exit(1)
r = json.loads(raw)
rows = {e[0]: e for e in r["events"] if e}
if r["error"]:
    print("extension error:", r["error"]); sys.exit(2)
def fine():
    for summary, loc in expect.items():
        e = rows.get(summary)
        if e is None: return False
        want = 3 if (loc and mode == "enabled") else 2
        if len(e) != want: return False
        if want == 3 and e[2] != loc: return False
    return True
if fine():
    print("  ", json.dumps(r["events"])); sys.exit(0)
print("   waiting:", json.dumps(r)); sys.exit(1)
'

wait_for() { # mode
    local out
    for _ in $(seq 30); do
        out=$(shell_eval "$QUERY") || true
        if [ -n "$out" ]; then
            local rc=0; python3 -c "$CHECK" "$1" <<<"$out" >/tmp/check.out || rc=$?
            [ $rc -eq 0 ] && { cat /tmp/check.out; return 0; }
            [ $rc -eq 2 ] && { cat /tmp/check.out; return 1; }
        fi
        sleep 1
    done
    cat /tmp/check.out 2>/dev/null; return 1
}

diagnose() {
    echo "--- diagnostics"
    echo "enabled-extensions: $(gsettings get org.gnome.shell enabled-extensions)"
    shell_eval '(() => { const em = Main.extensionManager; const es = Main.panel.statusArea.dateMenu._eventsItem._eventSource; return {mode: Main.sessionMode.currentMode, allowExtensions: Main.sessionMode.allowExtensions, startingUp: Main.layoutManager._startingUp, enabledList: em._enabledExtensions, extensionsEnabled: em._extensionsEnabled ?? null, hasCalendars: es?.hasCalendars, events: es?._events?.size ?? null}; })()' || true
    gdbus introspect --session --dest org.gnome.Shell.CalendarServer --object-path /org/gnome/Shell/CalendarServer --only-properties 2>&1 | grep -E 'readonly' || true
    gdbus call --session --dest org.gnome.evolution.dataserver.Sources5 --object-path /org/gnome/evolution/dataserver/SourceManager --method org.freedesktop.DBus.ObjectManager.GetManagedObjects 2>&1 | grep -o "\[Calendar\][^']*" | head -5 || true
}

fail() { echo "FAIL: $1"; diagnose; echo "--- gnome-shell log (filtered)"; grep -iE 'js error|warning|error|calendar-event-location' "$LOG" | tail -40; exit 1; }

echo "--- enabled: locations shown"
wait_for enabled || fail "locations not shown"

echo "--- disabled: locations removed"
shell_eval 'Main.extensionManager.disableExtension("'"$UUID"'")' >/dev/null
wait_for disabled || fail "locations not removed on disable"

echo "--- re-enabled: locations shown again"
shell_eval 'Main.extensionManager.enableExtension("'"$UUID"'")' >/dev/null
wait_for enabled || fail "locations not shown after re-enable"

if grep -iE 'js error|calendar-event-location' "$LOG" | grep -iv 'unsafe' >/tmp/errs; then
    echo "--- log mentions (review):"; cat /tmp/errs
fi
echo "PASS"
