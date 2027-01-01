#!/bin/bash
# The compositor against real Wayland clients (epic #616, step 9; docs/wayland.md). Starts
# tests/wayland/check.st (the compositor on a headless output, and the checks) on a socket of a
# private runtime directory, then the clients found: weston-terminal, foot, gtk4-demo
# (GSK_RENDERER=cairo: no EGL without linux-dmabuf), weston-simple-shm, gnome-calculator (GTK 4 and
# libadwaita, Mesa's software EGL), and wayland-info (it lists the globals and leaves). Firefox too
# with WL_FIREFOX=1 (slow to start; the snap of Ubuntu cannot reach a socket outside its runtime
# directory). When Xwayland is installed here, the compositor starts it (step 10) and X clients run
# too: xterm (in the container or here) and xeyes (it repaints as the pointer moves).
#
#   tests/wayland/run.sh                           the clients installed here
#   WL_DOCKER_IMAGE=st-wayland-test tests/wayland/run.sh
#                                                  the clients in a container instead (tests/wayland/Dockerfile)
#   WL_CLIENTS="foot gtk4-demo" tests/wayland/run.sh   only these clients
#   WL_TIME_LIMIT=s                                time limit of the whole run (default 150 s)
#   WL_SHOT=file.ppm                               the output written there on failure
#   WL_XWAYLAND=0                                  no Xwayland
#
# Prints each check and its time; on failure, the compositor's log, the windows and the clients' output.
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
ST=$ROOT/target/release/st
LIMIT=${WL_TIME_LIMIT:-150}
IMAGE=${WL_DOCKER_IMAGE:-}
TMP=$(mktemp -d)
chmod 700 "$TMP"
NAME=st-wl-run-$$
PIDS=()
cleanup() {
  for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null; done
  [ -n "$IMAGE" ] && docker rm -f "$NAME" >/dev/null 2>&1
  rm -rf "$TMP"
}
trap cleanup EXIT
[ -x "$ST" ] || cargo build -q --release --bin st --manifest-path "$ROOT/Cargo.toml" || exit 1
export HOME=$TMP/home ST_IMAGE_STORE=$TMP/images
mkdir -p "$HOME" "$TMP/run"
chmod 700 "$TMP/run"
SOCKET=$TMP/run/wayland-ci

# the clients: name, the word its window is found by, the command
CANDIDATES=(
  "weston-terminal|terminal|weston-terminal"
  "foot|foot|foot"
  "gtk4-demo|gtk4|env GSK_RENDERER=cairo GDK_BACKEND=wayland gtk4-demo"
  "weston-simple-shm|simple-shm|weston-simple-shm"
  "gnome-calculator|calculator|env GDK_BACKEND=wayland gnome-calculator"
)
[ "${WL_FIREFOX:-}" = 1 ] && CANDIDATES+=("firefox|firefox|env MOZ_ENABLE_WAYLAND=1 LIBGL_ALWAYS_SOFTWARE=1 firefox --no-remote --profile $TMP/ff about:blank")
XWAYLAND=0
if [ "${WL_XWAYLAND:-1}" = 1 ] && command -v Xwayland >/dev/null; then XWAYLAND=1; fi
X_CANDIDATES=(
  "xterm|xterm|xterm -T xterm"
  "xeyes|xeyes|xeyes"
)
if [ -n "$IMAGE" ]; then
  # the X socket directory of the host, where Xwayland makes its socket
  docker run -d --rm --name "$NAME" --user "$(id -u):$(id -g)" -e XDG_RUNTIME_DIR=/wl -e WAYLAND_DISPLAY=wayland-ci \
    -e HOME=/tmp -v "$TMP/run:/wl" -v /tmp/.X11-unix:/tmp/.X11-unix "$IMAGE" sleep "$LIMIT" >/dev/null || exit 1
  have() { docker exec "$NAME" sh -c "command -v $1" >/dev/null 2>&1; }
  client() { docker exec -d "$NAME" sh -c "DISPLAY=\$(cat /wl/xdisplay 2>/dev/null) $2 >/tmp/$1.log 2>&1"; }
  client_log() { docker exec "$NAME" sh -c "cat /tmp/$1.log" 2>/dev/null; }
  run_info() { docker exec "$NAME" wayland-info; }
else
  have() { command -v "$1" >/dev/null 2>&1; }
  client() { (XDG_RUNTIME_DIR=$TMP/run WAYLAND_DISPLAY=wayland-ci DISPLAY=$(cat "$TMP/run/xdisplay" 2>/dev/null) sh -c "exec $2" >"$TMP/$1.log" 2>&1 &); }
  client_log() { cat "$TMP/$1.log" 2>/dev/null; }
  run_info() { XDG_RUNTIME_DIR=$TMP/run WAYLAND_DISPLAY=wayland-ci wayland-info; }
fi

EXPECT=()
STARTED=()
for c in "${CANDIDATES[@]}"; do
  IFS='|' read -r name word cmd <<<"$c"
  if [ -n "${WL_CLIENTS:-}" ] && [[ " $WL_CLIENTS " != *" $name "* ]]; then continue; fi
  if have "$name"; then EXPECT+=("$word"); STARTED+=("$name|$cmd"); else echo "skip $name: not installed"; fi
done
if [ $XWAYLAND = 1 ]; then
  for c in "${X_CANDIDATES[@]}"; do
    IFS='|' read -r name word cmd <<<"$c"
    if [ -n "${WL_CLIENTS:-}" ] && [[ " $WL_CLIENTS " != *" $name "* ]]; then continue; fi
    if have "$name"; then EXPECT+=("$word"); STARTED+=("$name|$cmd"); else echo "skip $name: not installed"; fi
  done
else
  echo "skip X clients: no Xwayland here"
fi
[ ${#EXPECT[@]} -gt 0 ] || { echo "wayland: no client installed (weston-terminal, foot, gtk4-demo, weston-simple-shm), or set WL_DOCKER_IMAGE"; exit 1; }

START=$(date +%s%N)
WL_XWAYLAND=$XWAYLAND WL_XDISPLAY_FILE=$TMP/run/xdisplay WL_SOCKET=$SOCKET WL_EXPECT="${EXPECT[*]}" timeout "$LIMIT" "$ST" "$ROOT/tests/wayland/check.st" >"$TMP/check.log" 2>&1 &
CHECK=$!
PIDS+=($CHECK)
for _ in $(seq 600); do [ -S "$SOCKET" ] && break; sleep 0.1; done
[ -S "$SOCKET" ] || { echo "wayland: the compositor did not start"; cat "$TMP/check.log"; exit 1; }
echo "ok the compositor listens ($(( ($(date +%s%N) - START) / 1000000 )) ms)"
if [ $XWAYLAND = 1 ]; then
  for _ in $(seq 300); do [ -s "$TMP/run/xdisplay" ] && break; sleep 0.1; done
  echo "Xwayland display: $(cat "$TMP/run/xdisplay" 2>/dev/null)"
fi

STATUS=0
if have wayland-info; then
  if run_info >"$TMP/info.log" 2>&1 && grep -q xdg_wm_base "$TMP/info.log" && grep -q wl_seat "$TMP/info.log"; then
    echo "ok wayland-info lists the globals and leaves"
  else
    echo "FAIL wayland-info"; cat "$TMP/info.log"; STATUS=1
  fi
fi
# the clients start together; the checks take their windows one at a time
for s in "${STARTED[@]}"; do
  IFS='|' read -r name cmd <<<"$s"
  client "$name" "$cmd"
done
wait $CHECK
cat "$TMP/check.log"
if grep -q '^WAYLAND CHECKS OK' "$TMP/check.log" && [ $STATUS = 0 ]; then exit 0; fi
for s in "${STARTED[@]}"; do
  IFS='|' read -r name cmd <<<"$s"
  echo "--- $name"
  client_log "$name" | tail -30
done
exit 1
