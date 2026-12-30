"Drivers in Smalltalk on the machine (QEMU pc, a second serial port COM2 on a pipe of
 tests/os/run.sh): the PCI bus walked in Smalltalk, then the 16550 driver on COM2: loopback,
 changed while it runs, then a line from the host that wakes it by interrupts (line 3), and its
 answer to the host."
Eval [
  | hw uart got |
  hw := Hardware system.
  hw pci functions do: [:f | Transcript showCr: f printString].
  uart := Uart16550 ports: (hw ports: 16r2F8 size: 8) irq: (hw irq: 3).
  Transcript showCr: 'COM2 present: ', uart isPresent printString.
  uart open: 115200; loopback: true.
  uart send: 'hello from a Smalltalk driver'.
  Transcript showCr: 'loopback: ', (uart receive: 29 timeoutMs: 5000).
  "the driver changed while it runs: the same open port now sends in capitals"
  Uart16550 compile: 'send: aString ^self sendBytes: aString asUppercase'.
  uart send: 'changed while running'.
  Transcript showCr: 'after the change: ', (uart receive: 21 timeoutMs: 5000).
  uart loopback: false.
  Transcript showCr: 'ready'.
  got := uart receive: 14 timeoutMs: 60000.
  Transcript showCr: 'from the host: ', (got reject: [:c | c value = 10]).
  Transcript showCr: 'woken by interrupts: ', (uart interrupts > 0) printString.
  uart send: 'to the host', (String with: (Character value: 10)).
  (Delay forMilliseconds: 50) wait.
  uart close.
  Transcript showCr: 'sent: ', uart sent printString
]
