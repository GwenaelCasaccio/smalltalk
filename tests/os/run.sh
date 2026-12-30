#!/bin/sh
# Headless tests of the bare-metal system (epic #81) in QEMU, serial console on stdio:
# - each tests/os/NAME.st runs as a script (virtual clock, 640 x 480 frame buffer); its output,
#   without the kernel's own lines ("st-os: ..."), must equal tests/os/NAME.txt (OS_BLESS=1
#   writes it);
# - each tests/os/input/NAME.st too, the lines of NAME.monitor sent to the QEMU monitor (keys,
#   mouse) once the script prints "ready";
# - the scripts of tests/os/disk/N-*.st run in order on one blank disk (AHCI), so each boot finds
#   what the previous ones left (a first line "os: ARGS" gives more os/qemu.sh arguments: a
#   simulated power cut); then tests/os/disk/boot.st boots from a disk holding the image only;
# - each SUnit suite named in tests/os/suites.txt runs and must pass;
# - the REPL answers a line typed on the serial port.
# Build first with os/build.sh. Usage: tests/os/run.sh [NAME-PREFIX]
cd "$(dirname "$0")/../.."
fail=0
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
only="$1"

# runs the script $1 (more QEMU arguments after it); status: the system's (124: stopped after
# OS_TIMEOUT seconds, 600 by default)
run_script() {
  script=$1
  shift
  # stdin closed: QEMU reads its standard input as the serial port
  {
    timeout "${OS_TIMEOUT:-600}" os/qemu.sh --script "$script" --virtual-clock --append fb=640x480 "$@" </dev/null 2>"$tmp/qemu.err"
    echo $? >"$tmp/status"
  } | tr -d '\r' >"$tmp/out"
  return "$(cat "$tmp/status")"
}

# compares $tmp/out (without the kernel's lines) with $2.txt; $1: the test's name, $3: QEMU's status
check() {
  grep -v '^st-os: ' "$tmp/out" >"$tmp/got"
  if [ "${OS_BLESS:-0}" = 1 ]; then
    cp "$tmp/got" "$2.txt"
  fi
  if [ "$3" -ne 0 ] || ! diff -u "$2.txt" "$tmp/got"; then
    echo "FAIL $1 (status $3)"
    cat "$tmp/out" "$tmp/qemu.err"
    fail=1
  else
    echo "ok   $1"
  fi
}

for st in tests/os/*.st; do
  name=$(basename "$st" .st)
  case "$name" in "$only"*) ;; *) continue ;; esac
  run_script "$st"
  check "$name" "tests/os/$name" $?
done

# waits until $1 holds a line matching $2 (2 minutes at most)
waitline() {
  i=0
  while ! sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' "$1" | tr -d '\r' | grep -q "$2"; do
    i=$((i + 1))
    [ $i -gt 1200 ] && return 1
    sleep 0.1
  done
}

for st in tests/os/input/*.st; do
  name=input/$(basename "$st" .st)
  case "$name" in "$only"*) ;; *) continue ;; esac
  rm -f "$tmp/mon.in" "$tmp/mon.out"
  mkfifo "$tmp/mon.in" "$tmp/mon.out"
  # the monitor on two pipes, both kept open here (read and write: no wait for QEMU)
  exec 4<>"$tmp/mon.in" 5<>"$tmp/mon.out"
  OS_TIMEOUT=120 run_script "$st" -- -monitor "pipe:$tmp/mon" &
  qemu=$!
  if waitline "$tmp/out" '^ready'; then
    while read -r line; do
      printf '%s\n' "$line" >&4
      sleep 0.2
    done <"${st%.st}.monitor"
  fi
  # the script stops once it has seen every event
  wait $qemu
  status=$?
  exec 4>&- 5>&-
  check "$name" "${st%.st}" $status
done

case disk/ in "$only"*)
  truncate -s 32M "$tmp/disk.raw"
  for st in tests/os/disk/[0-9]*.st; do
    name=disk/$(basename "$st" .st)
    args=$(sed -n '1s/^"os: \(.*\)"$/\1/p' "$st")
    # shellcheck disable=SC2086
    run_script "$st" --disk "$tmp/disk.raw" $args
    check "$name" "${st%.st}" $?
  done
  # no image module: the kernel takes the image of the disk (else it would load the sources for
  # minutes and time out)
  os/mkimage/target/release/st-os-mkimage "$tmp/boot.img" --disk "$tmp/boot.raw" 64 >/dev/null
  run_script tests/os/disk/boot.st --no-image --disk "$tmp/boot.raw"
  status=$?
  grep -q '^st-os: image from the disk' "$tmp/out" || status=1
  check disk/boot tests/os/disk/boot $status
  ;;
esac

if [ -z "$only" ] || [ "$only" = suites ]; then
  grep -v '^#' tests/os/suites.txt | while read -r suite; do
    [ -n "$suite" ] || continue
    {
      echo 'Eval [ TestRunner noteExisting ]'
      cat "tests/sunit/$suite.st"
      echo
      echo 'Eval [ TestRunner cliRun: nil junit: nil features: {} ]'
    } >"$tmp/suite.st"
    run_script "$tmp/suite.st"
    status=$?
    if [ $status -ne 0 ]; then
      echo "FAIL suite $suite (status $status)"
      cat "$tmp/out" "$tmp/qemu.err"
      echo fail >"$tmp/failed"
    else
      echo "ok   suite $suite: $(grep -E '^[0-9]+ tests' "$tmp/out")"
    fi
  done
  [ -f "$tmp/failed" ] && fail=1
fi

if [ -z "$only" ] || [ "$only" = repl ]; then
  # wait for the prompt, type a line, wait for its answer, then Ctrl-D
  mkfifo "$tmp/in"
  os/qemu.sh <"$tmp/in" >"$tmp/repl" 2>"$tmp/qemu.err" &
  qemu=$!
  exec 3>"$tmp/in"
  waitfor() { waitline "$tmp/repl" "$1"; }
  if waitfor 'st:/> ' && printf '(3 + 4) * 6\r' >&3 && waitfor '=> 42'; then
    printf '\004' >&3
    exec 3>&-
    wait $qemu
    echo "ok   repl"
  else
    exec 3>&-
    kill $qemu 2>/dev/null
    echo "FAIL repl"
    sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' "$tmp/repl"
    cat "$tmp/qemu.err"
    fail=1
  fi
fi
exit $fail
