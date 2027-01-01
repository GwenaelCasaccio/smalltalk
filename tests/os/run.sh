#!/bin/sh
# Headless tests of the bare-metal system (epic #81) in QEMU, serial console on stdio:
# - each tests/os/NAME.st runs as a script (virtual clock, 640 x 480 frame buffer); its output,
#   without the kernel's own lines ("st-os: ..."), must equal tests/os/NAME.txt (OS_BLESS=1
#   writes it);
# - each tests/os/input/NAME.st too, the lines of NAME.monitor sent to the QEMU monitor (keys,
#   mouse) once the script prints "ready"; twice: the PS/2 driver in Smalltalk, then the kernel's
#   (rustdrv=ps2), with the same expected output (the kernel's latency report printed);
# - the scripts of tests/os/disk/N-*.st run in order on one blank disk (AHCI), so each boot finds
#   what the previous ones left (a first line "os: ARGS" gives more os/qemu.sh arguments: a
#   simulated power cut); then tests/os/disk/boot.st boots from a disk holding the image only;
# - the native code cache (tests/os/cache/, #585): on one blank disk without the shipped cache,
#   regions compiled at a boot are kept in the kernel's area of the disk and served at the next;
#   files named like a cache and a full file system do not reach it; a damaged area is refused
#   (regions compiled again); a shipped cache for another processor level is ignored, a damaged
#   shipped region refused, and every output stays the expected one;
# - network (tests/os/net/, an e1000 card): client.st connects to a server of the host through
#   QEMU's user network, tls-client.st does the same over TLS in the image (epic #587), server.st
#   is reached from the host by port forwarding, wire-a.st and
#   wire-b.st are two machines on one wire (QEMU socket network, static addresses); the stack in
#   Smalltalk (ip-*, udp-user, tcp-*: #625-#627) against QEMU's user network, servers of the host
#   and the kernel's smoltcp on one wire;
# - drivers written in Smalltalk (tests/os/drivers/, os/st/hardware.st): against a simulated 16550,
#   then the PCI walk and the 16550 driver on COM2 (a pipe: the host sends a line, reads the
#   answer), what a driver without the capability cannot touch, and device memory and DMA
#   buffers on QEMU's edu device (skipped without it), the hand-over of PS/2 to Smalltalk (#617) with
#   and without rustdrv=ps2 and the PS/2 driver against a simulated controller, the CMOS clock (#619)
#   from a fixed date, with and without rustdrv=rtc; level-triggered and shared lines (#620) on edu,
#   through the 8259s and through the I/O APIC;
# - tools (tests/os/run.sh tools): the ISO booted by BIOS and by UEFI (OVMF), the REPL answering
#   through GRUB; the kernel stopped by gdb at kernel_main through QEMU's gdb server; each part
#   skipped (and said so) when its tools are missing: grub-mkrescue and xorriso, mtools and OVMF,
#   gdb;
# - each SUnit suite named in tests/os/suites.txt runs and must pass (with a network card: local
#   sockets stay in the machine, listeners also listen on the card);
# - several processors (tests/os/run.sh smp): tests/os/smp/NAME.st and the programs of tests/stl
#   named below run on 4 processors and 3 GiB without the virtual clock (child VMs on the thread
#   pool, run by the other processors), compared with their expected output; the kernel's report
#   must show threads run on two other processors at least, and for preempt.st per-thread values
#   dropped when their threads ended; then the first disk script and the network client on 4
#   processors, whose disk and card interrupts must have been taken by another processor;
# - a fatal error drawn on the screen (stop-on-error, a QEMU screen dump through the monitor);
# - the REPL answers a line typed on the serial port.
# OS_APPEND="WORDS" gives every script more kernel words: "jit-threshold=1" (each region of VM code
# compiled at its first entry: the JIT against the expected outputs, its oracle), "nojit".
# Build first with os/build.sh. Usage: tests/os/run.sh [NAME-PREFIX]
cd "$(dirname "$0")/../.."
fail=0
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
only="$1"
seen=

# runs the script $1 (more QEMU arguments after it); status: the system's (124: stopped after
# OS_TIMEOUT seconds, 600 by default)
run_script() {
  script=$1
  shift
  # stdin closed: QEMU reads its standard input as the serial port
  {
    timeout "${OS_TIMEOUT:-600}" os/qemu.sh --script "$script" --virtual-clock --append "fb=640x480 ${OS_APPEND:-}" "$@" </dev/null 2>"$tmp/qemu.err"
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
  while ! sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' "$1" 2>/dev/null | tr -d '\r' | grep -q "$2"; do
    i=$((i + 1))
    [ $i -gt 1200 ] && return 1
    sleep 0.1
  done
}

# each input script with the PS/2 driver in Smalltalk (#618), then with the kernel's (rustdrv=ps2)
for st in tests/os/input/*.st tests/os/input/*.st; do
  name=input/$(basename "$st" .st)
  case "$name" in "$only"*) ;; *) continue ;; esac
  case " $seen " in *" $st "*) words="rustdrv=ps2"; name="$name-rust" ;; *) words=""; seen="$seen $st" ;; esac
  rm -f "$tmp/mon.in" "$tmp/mon.out"
  mkfifo "$tmp/mon.in" "$tmp/mon.out"
  # the monitor on two pipes, both kept open here (read and write: no wait for QEMU)
  exec 4<>"$tmp/mon.in" 5<>"$tmp/mon.out"
  OS_TIMEOUT=120 OS_APPEND="${OS_APPEND:-} $words" run_script "$st" -- -monitor "pipe:$tmp/mon" &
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
  grep -E '^st-os: (interrupt latency|PS/2 .* bytes to Smalltalk)' "$tmp/out"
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
  os/mkimage/target/release/st-os-mkimage "$tmp/boot.img" --disk "$tmp/boot.raw" 128 >/dev/null
  run_script tests/os/disk/boot.st --no-image --disk "$tmp/boot.raw"
  status=$?
  grep -q '^st-os: image from the disk' "$tmp/out" || status=1
  check disk/boot tests/os/disk/boot $status
  # a second disk on a second AHCI controller, driven from Smalltalk (#629); the sector it
  # leaves is read from the disk file
  truncate -s 32M "$tmp/disk.raw"
  rm -f "$tmp/second.raw"
  truncate -s 16M "$tmp/second.raw"
  run_script tests/os/disk/ahci.st --disk "$tmp/disk.raw" -- -device ahci,id=ahci2 \
    -drive "if=none,id=second,format=raw,file=$tmp/second.raw" -device ide-hd,drive=second,bus=ahci2.0
  status=$?
  [ "$(dd if="$tmp/second.raw" bs=512 skip=7 count=1 2>/dev/null | head -c 21)" = "written by AhciDriver" ] ||
    { echo "disk/ahci: sector 7 not in the disk file"; status=1; }
  check disk/ahci tests/os/disk/ahci $status
  ;;
esac

# the kernel's lines of the last run must match $2 (grep -E), else the test $1 fails
kernel_says() {
  if ! grep -qE "$2" "$tmp/out"; then
    echo "FAIL $1: the kernel did not say /$2/"
    grep '^st-os: ' "$tmp/out"
    fail=1
  fi
}

case cache/ in "$only"*)
  truncate -s 64M "$tmp/cache.raw"
  run_script tests/os/cache/1-compile.st --disk "$tmp/cache.raw" --no-native
  check cache/1-compile tests/os/cache/1-compile $?
  kernel_says cache/1-compile '^st-os: kernel area at the end of the disk \(16 MiB\)'
  kernel_says cache/1-compile '^st-os: native code to keep: [1-9][0-9]* regions .*: written to the kernel area'
  run_script tests/os/cache/2-files.st --disk "$tmp/cache.raw" --no-native
  check cache/2-files tests/os/cache/2-files $?
  kernel_says cache/2-files '^st-os: saved native code: [1-9][0-9]* regions'
  kept=$(sed -n 's/^st-os: native code to keep: \([0-9]*\) regions.*/\1/p' "$tmp/out")
  run_script tests/os/cache/3-again.st --disk "$tmp/cache.raw" --no-native
  check cache/3-again tests/os/cache/3-again $?
  # the area survived the full file system: the cache written at the end of the last boot
  kernel_says cache/3-again "^st-os: saved native code: ${kept:-x} regions"
  kernel_says cache/3-again '^st-os: JIT: [0-9]* regions \([1-9][0-9]* from the cache\)'
  # a byte of the area's data changed (64 MiB disk: the area starts at block 12288, its data at
  # 12289): refused, the regions compiled again, the same output
  printf '\377' | dd of="$tmp/cache.raw" bs=1 seek=$((12289 * 4096 + 300)) conv=notrunc 2>/dev/null
  run_script tests/os/cache/3-again.st --disk "$tmp/cache.raw" --no-native
  check cache/damaged tests/os/cache/3-again $?
  kernel_says cache/damaged '^st-os: native code on the disk ignored: data checksum'
  kernel_says cache/damaged '^st-os: native code to keep: [1-9][0-9]* regions'
  # a shipped cache made for another processor level: ignored whole
  os/mkimage/target/release/st-os-mkimage --native os/out/st-os.img "$tmp/v1.native" x86-64 >/dev/null
  run_script tests/os/cache/1-compile.st --native "$tmp/v1.native"
  check cache/other-level tests/os/cache/1-compile $?
  kernel_says cache/other-level '^st-os: shipped native code ignored: made for another program or processor'
  # the shipped cache with its last region damaged: that region refused, the others served
  cp os/out/st-os.native "$tmp/bad.native"
  size=$(wc -c <"$tmp/bad.native")
  printf '\377' | dd of="$tmp/bad.native" bs=1 seek=$((size - 1)) conv=notrunc 2>/dev/null
  run_script tests/os/cache/1-compile.st --native "$tmp/bad.native"
  check cache/damaged-shipped tests/os/cache/1-compile $?
  kernel_says cache/damaged-shipped '^st-os: JIT: [0-9]* regions \([1-9][0-9]* from the cache\)'
  ;;
esac

# The host's servers (below) bind ports of Linux's ephemeral range (32768-60999), which the host
# also gives to outgoing connections (QEMU's user network, the host's clients of the forwarded
# ports): a connection of an earlier check may still hold one (FIN_WAIT, CLOSE_WAIT: 60 s at most),
# and SO_REUSEADDR lets a bind through TIME_WAIT only. hostbind.bind waits for the port (90 s at
# most); wait_listening waits until the server listens, before the machine that connects to it
# starts. A server is stopped with stop_server (killed and waited for).
cat >"$tmp/hostbind.py" <<'PY'
import errno, socket, time
def bind(s, port, seconds=90):
    end = time.time() + seconds
    while True:
        try:
            s.bind(("127.0.0.1", port))
            return
        except OSError as e:
            if e.errno != errno.EADDRINUSE or time.time() > end:
                raise
            time.sleep(0.2)
PY
export PYTHONPATH="$tmp"
# $1: the port, $2: tcp (by default) or udp
wait_listening() {
  i=0
  while ! ss -Hln"$(case ${2:-tcp} in udp) echo u ;; *) echo t ;; esac)" "sport = :$1" | grep -q .; do
    i=$((i + 1))
    [ $i -gt 1000 ] && { echo "host server on port $1 not listening"; return 1; }
    sleep 0.1
  done
}
stop_server() {
  for p in "$@"; do
    kill "$p" 2>/dev/null
    wait "$p" 2>/dev/null
  done
}

# a host server answering one line in capitals (port 47311) to $1 connections (1 by default),
# in the background
host_server() {
  python3 - 47311 "${1:-1}" <<'PY' &
import hostbind, socket, sys
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
hostbind.bind(s, int(sys.argv[1]))
s.listen(1)
s.settimeout(120)
for _ in range(int(sys.argv[2])):
    c, _ = s.accept()
    f = c.makefile("rb")
    c.sendall(f.readline().upper())
    c.close()
PY
  server=$!
  wait_listening 47311
}

# a line server of the host on port $1, for one client: 'echo LINE' answered upper-cased, 'sink N'
# by the SHA-256 of the N bytes it reads, 'source N' by N bytes i mod 256, 'end' closes
line_server() {
  python3 - "$1" <<'PY' &
import hashlib, hostbind, socket, sys
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
hostbind.bind(s, int(sys.argv[1]))
s.listen(1)
s.settimeout(150)
c, _ = s.accept()
f = c.makefile("rb")
while True:
    line = f.readline()
    if not line or line.strip() == b"end":
        break
    w = line.split()
    if w[0] == b"echo":
        c.sendall(line.upper())
    elif w[0] == b"sink":
        c.sendall(hashlib.sha256(f.read(int(w[1]))).hexdigest().encode() + b"\n")
    elif w[0] == b"source":
        n = int(w[1])
        c.sendall(bytes(i % 256 for i in range(1, n + 1)))
c.close()
PY
  tcp_server=$!
  wait_listening "$1"
}

# once the machine prints "ready", the host sends a line to its forwarded port $1 and reads the answer
host_line() {
  if waitline "$tmp/out" '^ready'; then
    python3 -c "import socket; s = socket.create_connection(('127.0.0.1', $1), 10); s.sendall(b'abcdef\n'); s.makefile().readline()" ||
      echo "host client failed"
  fi
}

case net/ in "$only"*)
  # the stack in Smalltalk by default (2026-12-31), then the kernel's smoltcp (net=rust)
  host_server
  run_script tests/os/net/client.st --net user
  check net/client tests/os/net/client $?
  stop_server $server
  host_server
  OS_APPEND="${OS_APPEND:-} net=rust" run_script tests/os/net/client.st --net user
  check net/client-rust tests/os/net/client $?
  stop_server $server
  # TLS in the image over the card (epic #587, step 6): a TLS 1.3 server of the host, then a
  # second connection whose wrong pin the machine refuses
  python3 - 47314 tests/tls/server-chain.pem tests/tls/server-key.pem <<'PY' &
import hostbind, socket, ssl, sys
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.minimum_version = ssl.TLSVersion.TLSv1_3
ctx.load_cert_chain(sys.argv[2], sys.argv[3])
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
hostbind.bind(s, int(sys.argv[1]))
s.listen(2)
s.settimeout(300)
for i in range(2):
    c, _ = s.accept()
    try:
        t = ctx.wrap_socket(c, server_side=True)
        f = t.makefile("rb")
        t.sendall(f.readline().upper())
        t.close()
    except (ssl.SSLError, OSError):
        c.close()
PY
  server=$!
  wait_listening 47314
  run_script tests/os/net/tls-client.st --net user
  check net/tls-client tests/os/net/tls-client $?
  stop_server $server
  # the machine serves; the host connects once it prints "ready"
  rm -f "$tmp/out"
  OS_TIMEOUT=120 run_script tests/os/net/server.st --net user,hostfwd=tcp:127.0.0.1:47312-:7 &
  qemu=$!
  if waitline "$tmp/out" '^ready'; then
    python3 -c "import socket; s = socket.create_connection(('127.0.0.1', 47312), 10); s.sendall(b'abcdef\n'); s.makefile().readline()" ||
      echo "host client failed"
  fi
  wait $qemu
  check net/server tests/os/net/server $?
  # two machines on one wire: A (NAME-a.st) listens and serves, B (NAME-b.st) connects once A
  # prints "ready"
  # the stack in Smalltalk (#625) on QEMU's user network
  run_script tests/os/net/ip-user.st --net user
  check net/ip-user tests/os/net/ip-user $?
  # UDP, DHCP and DNS (#626): a UDP echo on 47314 and a name server on 47315, for 60 s
  python3 - <<'PY' &
import hostbind, socket, select, struct, time
echo = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); hostbind.bind(echo, 47314)
dns = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); hostbind.bind(dns, 47315)
def name(n):
    return b"".join(bytes([len(l)]) + l for l in n.encode().split(b".")) + b"\0"
end = time.time() + 60
while time.time() < end:
    r, _, _ = select.select([echo, dns], [], [], 1)
    for s in r:
        data, peer = s.recvfrom(2048)
        if s is echo:
            s.sendto(data, peer)
            continue
        i, q = 12, []
        while data[i]:
            q.append(data[i + 1:i + 1 + data[i]].decode().lower()); i += 1 + data[i]
        question = data[12:i + 5]
        if ".".join(q) == "host.test":
            rr = b"\xc0\x0c" + struct.pack(">HHIH", 5, 1, 60, len(name("real.test"))) + name("real.test")
            for a in (b"\xc0\x00\x02\x01", b"\xc0\x00\x02\x02"):
                rr += name("real.test") + struct.pack(">HHIH", 1, 1, 60, 4) + a
            s.sendto(data[:2] + struct.pack(">HHHHH", 0x8180, 1, 3, 0, 0) + question + rr, peer)
        else:
            s.sendto(data[:2] + struct.pack(">HHHHH", 0x8183, 1, 0, 0, 0) + question, peer)
PY
  udp_server=$!
  wait_listening 47315 udp
  run_script tests/os/net/udp-user.st --net user
  check net/udp-user tests/os/net/udp-user $?
  stop_server $udp_server
  # TCP in Smalltalk (#627): a server of the host on 47316 ('echo', 'sink N' answered by the
  # SHA-256 of what it read, 'source N' answered by N bytes i mod 256), then the machine's listener
  # reached through port forwarding (host port 47317 to port 7) once it prints "ready"
  line_server 47316
  rm -f "$tmp/out"
  OS_TIMEOUT=200 run_script tests/os/net/tcp-user.st --net user,hostfwd=tcp:127.0.0.1:47317-:7 &
  qemu=$!
  host_line 47317
  wait $qemu
  check net/tcp-user tests/os/net/tcp-user $?
  stop_server $tcp_server
  # sockets over TCP in Smalltalk (#628, the default): the same server, a TLS server of the
  # host on 47318 (a certificate made here by openssl; skipped without it), the machine's
  # ServerSocket reached from the machine and from the host (47319 to port 7)
  if command -v openssl >/dev/null; then
    openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=host.test -keyout "$tmp/key.pem" \
      -out "$tmp/cert.pem" 2>/dev/null
    line_server 47316
    python3 - "$tmp/cert.pem" "$tmp/key.pem" <<'PY' &
import hostbind, socket, ssl, sys
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain(sys.argv[1], sys.argv[2])
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
hostbind.bind(s, 47318)
s.listen(1)
s.settimeout(150)
c = ctx.wrap_socket(s.accept()[0], server_side=True)
c.sendall(c.makefile("rb").readline().upper())
c.close()
PY
    tls_server=$!
    wait_listening 47318
    rm -f "$tmp/out"
    OS_TIMEOUT=200 run_script tests/os/net/sockets-user.st --net user,hostfwd=tcp:127.0.0.1:47319-:7 &
    qemu=$!
    host_line 47319
    wait $qemu
    check net/sockets-user tests/os/net/sockets-user $?
    stop_server $tcp_server $tls_server
  else
    echo "skip net/sockets-user (no openssl)"
  fi
  # the pairs, over the stack in Smalltalk by default (2026-12-31); wire and node again with both
  # machines on the kernel's smoltcp (net=rust); ip and tcp test the stack in Smalltalk on B (it
  # takes the card itself) against the kernel's smoltcp on A
  for pair in wire node services ip tcp wire+rust node+rust; do
    words=
    case $pair in *+rust) words=" net=rust"; pair=${pair%+rust} ;; esac
    words_a=$words
    case $pair in ip | tcp) words_a=" net=rust" ;; esac
    rm -f "$tmp/out"
    ( OS_TIMEOUT=120 run_script "tests/os/net/$pair-a.st" --net socket,listen=127.0.0.1:47313 \
        --mac 52:54:00:00:00:01 --append "ip=10.0.0.1/24$words_a" ) &
    qemu=$!
    if waitline "$tmp/out" '^ready'; then
      tmp_a=$tmp
      tmp=$tmp/b
      mkdir -p "$tmp"
      OS_TIMEOUT=120 run_script "tests/os/net/$pair-b.st" --net socket,connect=127.0.0.1:47313 \
        --mac 52:54:00:00:00:02 --append "ip=10.0.0.2/24$words"
      check "net/$pair-b$words" "tests/os/net/$pair-b" $?
      tmp=$tmp_a
    fi
    wait $qemu
    check "net/$pair-a$words" "tests/os/net/$pair-a" $?
  done
  ;;
esac

case drivers/ in "$only"*)
  run_script tests/os/drivers/1-simulated.st -- -serial null
  check drivers/1-simulated tests/os/drivers/1-simulated $?
  # COM2 on a pipe: what the machine sends goes to $tmp/com2, a line goes in once it is ready
  rm -f "$tmp/out" "$tmp/com2" "$tmp/c2.in" "$tmp/c2.out"
  mkfifo "$tmp/c2.in" "$tmp/c2.out"
  cat "$tmp/c2.out" >"$tmp/com2" &
  reader=$!
  OS_TIMEOUT=120 run_script tests/os/drivers/2-pci-uart.st -- -serial "pipe:$tmp/c2" &
  qemu=$!
  if waitline "$tmp/out" '^ready'; then
    printf 'from the host\n' >"$tmp/c2.in"
  fi
  wait $qemu
  status=$?
  kill $reader 2>/dev/null
  if [ "$(cat "$tmp/com2")" != "TO THE HOST" ]; then
    echo "COM2 received: $(cat "$tmp/com2")" >>"$tmp/out"
    status=1
  fi
  check drivers/2-pci-uart tests/os/drivers/2-pci-uart $status
  run_script tests/os/drivers/3-refused.st -- -serial null
  check drivers/3-refused tests/os/drivers/3-refused $?
  # a driver in a light vat, supervised (#621)
  # the network card's driver against a card simulated in Smalltalk (#624)
  run_script tests/os/drivers/12-e1000-simulated.st -- -serial null
  check drivers/12-e1000-simulated tests/os/drivers/12-e1000-simulated $?
  run_script tests/os/drivers/8-supervised.st -- -serial null
  check drivers/8-supervised tests/os/drivers/8-supervised $?
  # the hand-over (#617): PS/2 left to Smalltalk, then kept by the Rust driver (rustdrv=ps2)
  run_script tests/os/drivers/5-handover.st -- -serial null
  check drivers/5-handover tests/os/drivers/5-handover $?
  OS_APPEND="${OS_APPEND:-} rustdrv=ps2" run_script tests/os/drivers/5-handover.st -- -serial null
  check drivers/5-handover-rust tests/os/drivers/5-handover-rust $?
  # the CMOS clock (#619) from a known date following the machine, then kept (rustdrv=rtc)
  run_script tests/os/drivers/6-rtc.st -- -serial null -rtc base=2020-02-03T04:05:06,clock=vm
  check drivers/6-rtc tests/os/drivers/6-rtc $?
  OS_APPEND="${OS_APPEND:-} rustdrv=rtc" run_script tests/os/drivers/6-rtc.st -- -serial null -rtc base=2020-02-03T04:05:06,clock=vm
  check drivers/6-rtc-rust tests/os/drivers/6-rtc-rust $?
  # the display adapter's mode (#623) set from Smalltalk, then kept by the kernel (rustdrv=fb);
  # the screen test with the kernel keeping it
  run_script tests/os/drivers/10-mode.st -- -serial null
  check drivers/10-mode tests/os/drivers/10-mode $?
  OS_APPEND="${OS_APPEND:-} rustdrv=fb" run_script tests/os/drivers/10-mode.st -- -serial null
  check drivers/10-mode-rust tests/os/drivers/10-mode-rust $?
  OS_APPEND="${OS_APPEND:-} rustdrv=fb" run_script tests/os/20-screen.st
  check drivers/20-screen-rust tests/os/20-screen $?
  # QEMU's educational device (its DMA reaches all of the 32-bit space: dma_mask)
  if qemu-system-x86_64 -device help 2>/dev/null | grep -q '"edu"'; then
    run_script tests/os/drivers/4-edu.st -- -serial null -device edu,dma_mask=0xffffffff
    check drivers/4-edu tests/os/drivers/4-edu $?
    # level-triggered lines (#620): edu's interrupts; the same on 4 processors, through the I/O
    # APIC (level from the MADT); then edu on the network card's line, shared with the kernel
    run_script tests/os/drivers/7-level.st -- -serial null -device edu,dma_mask=0xffffffff
    check drivers/7-level tests/os/drivers/7-level $?
    run_script tests/os/drivers/7-level.st -- -serial null -device edu,dma_mask=0xffffffff -smp 4
    check drivers/7-level-ioapic tests/os/drivers/7-level $?
    # (the kernel's card: rustdrv=e1000)
    OS_APPEND="${OS_APPEND:-} rustdrv=e1000" run_script tests/os/drivers/7-shared.st --net user -- -serial null \
      -device edu,dma_mask=0xffffffff
    check drivers/7-shared tests/os/drivers/7-shared $?
    OS_APPEND="${OS_APPEND:-} rustdrv=e1000" run_script tests/os/drivers/7-shared.st --net user -- -serial null \
      -device edu,dma_mask=0xffffffff -smp 4
    check drivers/7-shared-ioapic tests/os/drivers/7-shared $?
    # the PCI device manager (#622): edu behind a PCI bridge, bound and driven by interrupt (the
    # card the kernel's, as one it refuses)
    OS_APPEND="${OS_APPEND:-} rustdrv=e1000" run_script tests/os/drivers/9-pci.st --net user -- -serial null \
      -device pci-bridge,id=br1,chassis_nr=1 -device edu,bus=br1,addr=1,dma_mask=0xffffffff
    check drivers/9-pci tests/os/drivers/9-pci $?
    # the network card driven from Smalltalk (#624), edu on its line, a restart; on 4 processors
    host_server 4
    OS_APPEND="${OS_APPEND:-} net=rust" run_script tests/os/drivers/11-e1000.st --net user -- -serial null -device edu,dma_mask=0xffffffff
    check drivers/11-e1000 tests/os/drivers/11-e1000 $?
    stop_server $server
    host_server 4
    OS_APPEND="${OS_APPEND:-} net=rust" run_script tests/os/drivers/11-e1000.st --net user -- -serial null -device edu,dma_mask=0xffffffff -smp 4
    check drivers/11-e1000-ioapic tests/os/drivers/11-e1000 $?
    stop_server $server
  else
    echo "skip drivers/4-edu: this QEMU has no edu device"
  fi
  ;;
esac

# runs $1 on 4 processors without the virtual clock and checks it like a script ($2: expected
# output without .txt); then, unless $3 is "local", that threads ran on two other processors at
# least ("local": a program of one VM, whose processes share one processor)
smp_run() {
  {
    timeout "${OS_TIMEOUT:-600}" os/qemu.sh --script "$1" --append "fb=640x480 ${OS_APPEND:-}" -- -smp 4 -m 3G </dev/null 2>"$tmp/qemu.err"
    echo $? >"$tmp/status"
  } | tr -d '\r' >"$tmp/out"
  status=$(cat "$tmp/status")
  busy=$(grep '^st-os: processors:' "$tmp/out" | grep -o '[0-9]* runs' | grep -vc '^0 runs')
  if [ "${3:-}" != local ] && [ "$busy" -lt 2 ]; then
    echo "FAIL smp/$(basename "$2"): threads ran on $busy other processors"
    grep '^st-os: processors' "$tmp/out"
    fail=1
  fi
  check "smp/$(basename "$2")" "$2" "$status"
  cp "$tmp/out" "$tmp/$(basename "$2").out"
}

case smp/ in "$only"*)
  for st in tests/os/smp/*.st; do
    smp_run "$st" "${st%.st}"
  done
  # the threads of preempt.st ended with their VMs: their per-thread values were dropped
  dropped=$(sed -n 's/^st-os: per-thread values: [0-9]* kept, \([0-9]*\) dropped.*/\1/p' "$tmp/preempt.out")
  if [ "${dropped:-0}" -gt 0 ]; then
    echo "ok   smp/preempt: $dropped per-thread values dropped"
  else
    echo "FAIL smp/preempt: no per-thread value dropped"
    grep '^st-os: \(per-thread\|processors\)' "$tmp/preempt.out"
    fail=1
  fi
  # the disk and the network card on 4 processors: their interrupts go to another processor
  # through the I/O APIC (the kernel's report: "irqN cpuK: M" with K > 0)
  devices_check() {
    if grep -q '^st-os: device interrupts:.* cpu[1-9][0-9]*: [1-9]' "$tmp/out"; then
      check "$1" "$2" "$3"
    else
      echo "FAIL $1: no device interrupt on another processor"
      cat "$tmp/out"
      fail=1
    fi
  }
  truncate -s 32M "$tmp/smpdisk.raw"
  run_script tests/os/disk/1-write.st --disk "$tmp/smpdisk.raw" -- -smp 4 -m 3G
  devices_check smp/disk tests/os/disk/1-write $?
  # the card's own driver on the device processor (rustdrv=e1000); the Smalltalk driver's line
  # goes to the processor of the VM, which takes its interrupts: only its output is checked
  host_server
  OS_APPEND="rustdrv=e1000 ${OS_APPEND:-}" run_script tests/os/net/client.st --net user -- -smp 4 -m 3G
  devices_check smp/network tests/os/net/client $?
  stop_server $server
  host_server
  run_script tests/os/net/client.st --net user -- -smp 4 -m 3G
  check smp/network-st tests/os/net/client $?
  stop_server $server
  # programs of the host's harness whose output does not depend on where child VMs run (or, with
  # tests/os/smp/NAME.txt, whose output on bare metal is that one: a container's placement)
  for p in 88-parallel 88-vat 99-world 99-vmworld-codesync 99-vmworld-quota 99-vmworld-shared 99-vmworld-nested; do
    if [ -e "tests/os/smp/$p.txt" ]; then
      smp_run "tests/stl/$p.st" "tests/os/smp/$p"
    else
      smp_run "tests/stl/$p.st" "tests/stl/$p"
    fi
  done
  # the processes of one VM preempted on 4 processors (no child VM: no other processor busy)
  smp_run tests/stl/99-vmworld-channels.st tests/stl/99-vmworld-channels local
  ;;
esac

# a fatal error on the screen: a VM error (a message not understood at the top), the machine left
# stopped (stop-on-error), the screen dumped by QEMU's monitor: its top-left pixel is the red paper
case fatal in "$only"*)
  rm -f "$tmp/mon.in" "$tmp/mon.out" "$tmp/screen.ppm"
  mkfifo "$tmp/mon.in" "$tmp/mon.out"
  exec 4<>"$tmp/mon.in" 5<>"$tmp/mon.out"
  printf 'Eval [ Transcript showCr: 1 printString. nil zzNotUnderstood ]\n' >"$tmp/fatal.st"
  { timeout 120 os/qemu.sh --script "$tmp/fatal.st" --append "fb=640x480 stop-on-error" -- -monitor "pipe:$tmp/mon" </dev/null 2>"$tmp/qemu.err"; } | tr -d '\r' >"$tmp/out" &
  qemu=$!
  if waitline "$tmp/out" 'stopped (stop-on-error)'; then
    printf 'screendump %s\n' "$tmp/screen.ppm" >&4
    sleep 1
    printf 'quit\n' >&4
  fi
  wait $qemu
  exec 4>&- 5>&-
  # P6 header "P6\n640 480\n255\n" (15 bytes), then the pixels: row 2, column 2
  pixel=$(od -An -tu1 -j $((15 + (2 * 640 + 2) * 3)) -N3 "$tmp/screen.ppm" 2>/dev/null | tr -s ' ')
  if grep -q '^st-os: VM error: trap 3' "$tmp/out" && [ "$pixel" = " 160 16 16" ]; then
    echo "ok   fatal"
  else
    echo "FAIL fatal (pixel '$pixel')"
    cat "$tmp/out" "$tmp/qemu.err"
    fail=1
  fi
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
    run_script "$tmp/suite.st" --net user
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

# the REPL of os/qemu.sh ARGS: wait for the prompt, type a line, wait for its answer, then Ctrl-D;
# $1: the test's name
repl() {
  name=$1
  shift
  rm -f "$tmp/in" "$tmp/repl"
  mkfifo "$tmp/in"
  os/qemu.sh "$@" <"$tmp/in" >"$tmp/repl" 2>"$tmp/qemu.err" &
  qemu=$!
  exec 3>"$tmp/in"
  if waitline "$tmp/repl" 'st:/> ' && printf '(3 + 4) * 6\r' >&3 && waitline "$tmp/repl" '=> 42'; then
    printf '\004' >&3
    exec 3>&-
    wait $qemu
    echo "ok   $name"
  else
    exec 3>&-
    kill $qemu 2>/dev/null
    echo "FAIL $name"
    sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' "$tmp/repl"
    cat "$tmp/qemu.err"
    fail=1
  fi
}

if [ -z "$only" ] || [ "$only" = tools ]; then
  if command -v grub-mkrescue >/dev/null && command -v xorriso >/dev/null; then
    os/mkiso.sh "$tmp/st-os.iso" >/dev/null 2>"$tmp/mkiso.err" || cat "$tmp/mkiso.err"
    repl iso/bios --iso "$tmp/st-os.iso"
    ovmf=
    for f in /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/OVMF/OVMF_CODE.fd /usr/share/ovmf/OVMF.fd; do
      [ -z "$ovmf" ] && [ -e "$f" ] && ovmf=$f
    done
    if command -v mformat >/dev/null && [ -n "$ovmf" ]; then
      repl iso/uefi --iso "$tmp/st-os.iso" --uefi
    else
      echo "skip iso/uefi (needs mtools and OVMF)"
    fi
  else
    echo "skip iso (needs grub-mkrescue and xorriso)"
  fi
  if command -v gdb >/dev/null; then
    echo "Eval [ Transcript showCr: 'after gdb' ]" >"$tmp/gdb.st"
    OS_TIMEOUT=120 run_script "$tmp/gdb.st" --gdb &
    qemu=$!
    sleep 1
    timeout 60 gdb -batch -nx os/out/st-os -ex 'set architecture i386:x86-64' -ex 'target remote 127.0.0.1:1234' \
      -ex 'hbreak kernel_main' -ex continue -ex 'info symbol $pc' -ex delete -ex detach >"$tmp/gdb.out" 2>&1
    wait $qemu
    status=$?
    if [ $status -eq 0 ] && grep -q '^kernel_main' "$tmp/gdb.out" && grep -q '^after gdb' "$tmp/out"; then
      echo "ok   gdb"
    else
      echo "FAIL gdb (status $status)"
      cat "$tmp/gdb.out" "$tmp/out"
      fail=1
    fi
  else
    echo "skip gdb"
  fi
fi

if [ -z "$only" ] || [ "$only" = repl ]; then
  repl repl
fi
exit $fail
