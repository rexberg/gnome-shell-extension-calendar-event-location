#!/bin/bash
# Runs inside the test container: sets up a clean user environment, starts a
# private system bus (the shell needs one for proxies like accountsservice) and
# a session bus, and runs the test. The environment must be set before the
# session bus starts, since D-Bus-activated services (dconf, Evolution Data
# Server) inherit it.
set -e
export HOME=$(mktemp -d) XDG_RUNTIME_DIR=$(mktemp -d) TZ=UTC LANG=C.UTF-8
chmod 700 "$XDG_RUNTIME_DIR"
mkdir -p /tmp/.X11-unix && chmod 1777 /tmp/.X11-unix
# No logind in the container: make the shell use its dummy login manager.
rm -rf /run/systemd
mkdir -p /run/dbus
dbus-daemon --system --fork
exec dbus-run-session -- bash /src/test/session-test.sh
