#!/bin/sh
# Measures the network path (#624) in QEMU with KVM, without the virtual clock: os/bench-net.st
# against a server of the host on QEMU's user network (port 47320): round trips of a short line,
# then bulk transfers both ways. Prints the script's lines and the kernel's network and latency
# reports. The sockets go through the TCP/IP stack in Smalltalk (the default since 2026-12-31);
# --append net=rust measures the kernel's smoltcp, --append rustdrv=e1000 the kernel's Rust driver
# (and smoltcp); --no-native runs without the shipped native code (the first passes then
# interpreted); --smalltalk runs os/bench-tcp.st, the same measures on a TcpConnection of a stack
# it starts itself (#627), without Socket.
# Usage: os/bench-net.sh [--append "WORDS"] [--no-native] [--smalltalk] [-- QEMU ARGS]
cd "$(dirname "$0")/.."
append=
native=
script=os/bench-net.st
while [ $# -gt 0 ]; do
  case "$1" in
    --append) append="$2"; shift 2 ;;
    --no-native) native=--no-native; shift ;;
    --smalltalk) script=os/bench-tcp.st; shift ;;
    --) shift; break ;;
    *) break ;;
  esac
done
python3 - 47320 <<'PY' &
import socket, sys, threading
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", int(sys.argv[1])))
s.listen(4)
s.settimeout(180)
def serve(c):
    f = c.makefile("rb")
    while True:
        line = f.readline()
        if not line:
            break
        w = line.split()
        if w[0] == b"echo":
            c.sendall(line)
        elif w[0] == b"sink":
            n = int(w[1])
            while n > 0:
                b = f.read(min(n, 65536))
                if not b:
                    return
                n -= len(b)
            c.sendall(b"ok\n")
        elif w[0] == b"source":
            n = int(w[1])
            block = b"x" * 65536
            while n > 0:
                c.sendall(block[:min(n, 65536)])
                n -= min(n, 65536)
        elif w[0] == b"end":
            break
    c.close()
try:
    while True:
        c, _ = s.accept()
        threading.Thread(target=serve, args=(c,), daemon=True).start()
except socket.timeout:
    pass
PY
server=$!
sleep 0.4
timeout 200 os/qemu.sh --script $script $native --net user --append "fb=640x480 $append" -- "$@" </dev/null 2>/dev/null |
  tr -d '\r' | grep -E '^(bench|st-os: (network|interrupt latency|halted|JIT))'
kill $server 2>/dev/null
