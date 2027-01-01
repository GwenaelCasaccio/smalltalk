"Two machines on one wire, the stack in Smalltalk against the kernel's (#625): A (10.0.0.1) keeps
 the kernel's stack (smoltcp), which answers ARP and echoes; B (ip-b.st) pings it from an IpStack."
Eval [
  Transcript showCr: 'ready'.
  (Delay forSeconds: 30) wait.
  Transcript showCr: 'done'
]
