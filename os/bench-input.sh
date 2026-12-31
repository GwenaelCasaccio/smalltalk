#!/bin/sh
# Measures the keyboard and mouse path (#618) in QEMU with KVM, without the virtual clock:
# os/bench-input.st, the host typing and moving the mouse through QEMU's monitor. Prints the
# script's lines and the kernel's latency report.
# Usage: os/bench-input.sh [--busy] [--direct] [--append "WORDS"] [-- QEMU ARGS]   (rustdrv=ps2:
# the kernel's Rust driver; irq-lazy: interrupts delivered at device calls and waits only;
# --direct: the Smalltalk driver in the desktop's input process, not in its supervised vat)
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
busy=false
direct=false
append=
while [ $# -gt 0 ]; do
  case "$1" in
    --busy) busy=true; shift ;;
    --direct) direct=true; shift ;;
    --append) append="$2"; shift 2 ;;
    --) shift; break ;;
    *) break ;;
  esac
done
{ echo "Eval [ Smalltalk at: #BenchInputBusy put: $busy. Ps2Controller direct: $direct ]"; cat os/bench-input.st; } >"$tmp/bench.st"
mkfifo "$tmp/mon.in" "$tmp/mon.out"
exec 4<>"$tmp/mon.in" 5<>"$tmp/mon.out"
timeout 180 os/qemu.sh --script "$tmp/bench.st" --append "fb=640x480 $append" -- -monitor "pipe:$tmp/mon" "$@" </dev/null 2>/dev/null | tr -d '\r' >"$tmp/out" &
qemu=$!
i=0
until grep -q '^ready' "$tmp/out" 2>/dev/null; do
  i=$((i + 1)); [ $i -gt 1200 ] && break; sleep 0.1
done
# 40 keys at 20 per second, Return
for _ in $(seq 40); do printf 'sendkey a\n' >&4; sleep 0.05; done
sleep 0.5; printf 'sendkey ret\n' >&4; sleep 1
# 100 keys as fast as the monitor takes them, Return
for _ in $(seq 100); do printf 'sendkey b\n'; done >&4
sleep 2; printf 'sendkey ret\n' >&4; sleep 1
# 100 mouse moves, Return
for _ in $(seq 100); do printf 'mouse_move 2 1\n'; done >&4
sleep 2; printf 'sendkey ret\n' >&4
wait $qemu
exec 4>&- 5>&-
grep -E '^(idle|typing|flood|mouse):|^st-os: (interrupt latency|PS/2 .* bytes|halted)' "$tmp/out"
