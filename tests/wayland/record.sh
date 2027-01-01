#!/bin/bash
# Records tests/wayland/weston-basic.wlrec: WlDemo (st/kernel/88-waylandsim.st) against weston's
# headless backend (epic #616, step 3; docs/wayland.md). Weston runs in a container
# (WL_DOCKER_IMAGE, default st-wayland-test: an Alpine image with weston, see
# tests/wayland/Dockerfile) or on the host when WL_DOCKER_IMAGE=none and weston is installed.
#
#   tests/wayland/record.sh [OUTPUT]      default tests/wayland/weston-basic.wlrec
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
ST=$ROOT/target/release/st
OUT=${1:-$ROOT/tests/wayland/weston-basic.wlrec}
IMAGE=${WL_DOCKER_IMAGE:-st-wayland-test}
TMP=$(mktemp -d)
chmod 700 "$TMP"
NAME=st-wl-rec-$$
PIDS=()
cleanup() {
  for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null; done
  [ "$IMAGE" != none ] && docker rm -f "$NAME" >/dev/null 2>&1
  rm -rf "$TMP"
}
trap cleanup EXIT
[ -x "$ST" ] || cargo build -q --release --bin st --manifest-path "$ROOT/Cargo.toml" || exit 1
WESTON=(weston --backend=headless --socket=wayland-rec --width=640 --height=480 --idle-time=0)
if [ "$IMAGE" = none ]; then
  XDG_RUNTIME_DIR=$TMP "${WESTON[@]}" >"$TMP/weston.log" 2>&1 &
  PIDS+=($!)
else
  docker run -d --rm --name "$NAME" --user "$(id -u):$(id -g)" -e XDG_RUNTIME_DIR=/wl -v "$TMP:/wl" "$IMAGE" "${WESTON[@]}" >/dev/null || exit 1
fi
for _ in $(seq 100); do [ -S "$TMP/wayland-rec" ] && break; sleep 0.1; done
[ -S "$TMP/wayland-rec" ] || { echo "wayland: weston did not start"; exit 1; }
HOME=$TMP ST_IMAGE_STORE=$TMP/images WL_SOCKET=$TMP/wayland-rec WL_RECORD=$OUT "$ST" "$ROOT/tests/wayland/record.st"
