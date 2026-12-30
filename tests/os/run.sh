#!/bin/sh
# Headless tests of the bare-metal system (epic #81) in QEMU, serial console on stdio:
# - each tests/os/NAME.st runs as a script (virtual clock); its output, without the kernel's own
#   lines ("st-os: ..."), must equal tests/os/NAME.txt (OS_BLESS=1 writes it);
# - each SUnit suite named in tests/os/suites.txt runs and must pass;
# - the REPL answers a line typed on the serial port.
# Build first with os/build.sh. Usage: tests/os/run.sh [NAME-PREFIX]
cd "$(dirname "$0")/../.."
fail=0
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
only="$1"

run_script() {
  # stdin closed: QEMU reads its standard input as the serial port
  os/qemu.sh --script "$1" --virtual-clock </dev/null 2>"$tmp/qemu.err" | tr -d '\r' >"$tmp/out"
}

for st in tests/os/*.st; do
  name=$(basename "$st" .st)
  case "$name" in "$only"*) ;; *) continue ;; esac
  run_script "$st"
  status=$?
  grep -v '^st-os: ' "$tmp/out" >"$tmp/got"
  if [ "${OS_BLESS:-0}" = 1 ]; then
    cp "$tmp/got" "tests/os/$name.txt"
  fi
  if [ $status -ne 0 ] || ! diff -u "tests/os/$name.txt" "$tmp/got"; then
    echo "FAIL $name (status $status)"
    cat "$tmp/out" "$tmp/qemu.err"
    fail=1
  else
    echo "ok   $name"
  fi
done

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
  waitfor() {
    i=0
    while ! sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' "$tmp/repl" | tr -d '\r' | grep -q "$1"; do
      i=$((i + 1))
      [ $i -gt 1200 ] && return 1
      sleep 0.1
    done
  }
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
