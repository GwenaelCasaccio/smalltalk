#!/bin/bash
# The window manager against a real X server and real clients (epic #560, step 9; docs/wm.md).
# Starts Xvfb on a free display, `st wm`, an xterm and an xeyes (or xlogo), then tests/x11/check.st
# as one more X client: client list, frames and extents, focus, the title band's pixels (checksum
# of our own rendering), a dock's strut, workspaces, a client that never answers pings.
#
#   tests/x11/run.sh                         Xvfb, xterm, xeyes/xlogo and xprop installed here
#   X11_DOCKER_IMAGE=img tests/x11/run.sh    the server and the clients in a container instead
#                                            (an image with Xvfb, xterm, xeyes, xprop)
#   X11_RECORD=1 tests/x11/run.sh            also re-records tests/x11/demo.xrec on this server
#   X11_TIME_LIMIT=s                         time limit of the whole run (default 110 s)
#
# On failure it prints the manager's log and xprop of the root and of the managed windows.
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
ST=$ROOT/target/release/st
LIMIT=${X11_TIME_LIMIT:-110}
IMAGE=${X11_DOCKER_IMAGE:-}
TMP=$(mktemp -d)
NAME=st-x11-$$
PIDS=()
cleanup() {
  for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null; done
  # the container's server made its socket as root: removed from inside
  [ -n "$IMAGE" ] && { docker exec "$NAME" sh -c 'rm -rf /tmp/.X11-unix/*' >/dev/null 2>&1; docker rm -f "$NAME" >/dev/null 2>&1; }
  rm -rf "$TMP"
}
trap cleanup EXIT
[ -x "$ST" ] || cargo build -q --release --bin st --manifest-path "$ROOT/Cargo.toml" || exit 1
export HOME=$TMP/home ST_IMAGE_STORE=$TMP/images
mkdir -p "$HOME"

# a free display number
N=90
while [ -e /tmp/.X11-unix/X$N ] || [ -e /tmp/.X$N-lock ]; do N=$((N + 1)); done

if [ -n "$IMAGE" ]; then
  mkdir -p "$TMP/x11" && chmod 1777 "$TMP/x11"
  docker run -d --rm --name "$NAME" -v "$TMP/x11:/tmp/.X11-unix" "$IMAGE" Xvfb ":$N" -screen 0 1024x768x24 -nolisten tcp >/dev/null || exit 1
  SOCKET=$TMP/x11/X$N
  # a display named by its socket path (host /path, display N: socket /path:N)
  ln -s "X$N" "$TMP/x11/s:$N"
  DISP=$TMP/x11/s:$N
  client() { docker exec -d "$NAME" sh -c "DISPLAY=:$N $*"; }
  xp() { docker exec "$NAME" sh -c "DISPLAY=:$N xprop $*"; }
else
  for t in Xvfb xterm xprop; do command -v $t >/dev/null || { echo "x11: $t is missing (or set X11_DOCKER_IMAGE)"; exit 1; }; done
  Xvfb ":$N" -screen 0 1024x768x24 -nolisten tcp >"$TMP/xvfb.log" 2>&1 &
  PIDS+=($!)
  SOCKET=/tmp/.X11-unix/X$N
  DISP=:$N
  client() { DISPLAY=:$N sh -c "$* &"; }
  xp() { DISPLAY=:$N xprop "$@"; }
fi
for _ in $(seq 100); do [ -S "$SOCKET" ] && break; sleep 0.1; done
[ -S "$SOCKET" ] || { echo "x11: Xvfb did not start"; exit 1; }

if [ "${X11_RECORD:-}" = 1 ]; then
  X11_SOCKET=$SOCKET X11_RECORD=$ROOT/tests/x11/demo.xrec "$ST" "$ROOT/tests/x11/record.st" || exit 1
fi

DISPLAY=$DISP timeout "$LIMIT" "$ST" wm >"$TMP/wm.log" 2>&1 &
PIDS+=($!)
client xterm -T term-x11
if [ -n "$IMAGE" ] || command -v xeyes >/dev/null; then client xeyes; else client xlogo; fi

X11_DISPLAY=$DISP timeout "$LIMIT" "$ST" "$ROOT/tests/x11/check.st" >"$TMP/check.log" 2>&1
cat "$TMP/check.log"
if grep -q '^X11 CHECKS OK' "$TMP/check.log"; then exit 0; fi
echo "--- st wm"
cat "$TMP/wm.log"
echo "--- xprop -root"
xp -root 2>&1 | head -60
for w in $(xp -root _NET_CLIENT_LIST 2>/dev/null | grep -o '0x[0-9a-f]*'); do
  echo "--- xprop -id $w"
  xp -id "$w" 2>&1 | head -40
done
exit 1
