"Network: a server of the machine, reached from the host through QEMU's port forwarding (host
 port 47312 to port 7); the host sends a line, the server answers it reversed."
Eval [
  | srv c line |
  srv := ServerSocket listenOn: 7.
  Transcript showCr: 'ready'.
  c := srv accept.
  line := c nextLine.
  Transcript showCr: 'received ', line.
  c sendLine: line reverse.
  c close.
  srv close
]
