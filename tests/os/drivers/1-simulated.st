"Drivers in Smalltalk (epic #81, step 6): the 16550 driver against a 16550 simulated in Smalltalk
 (no hardware touched): set-up, sending, loopback, bytes arriving from the wire with their
 interrupts, a port outside the range."
Eval [
  | dev uart |
  dev := SimulatedUart new.
  uart := Uart16550 ports: dev irq: dev line.
  Transcript showCr: 'present: ', uart isPresent printString.
  uart open: 9600.
  Transcript showCr: 'divisor latch off, 8N1: ', ((dev at: 3) = 3) printString.
  uart send: 'to the wire'.
  Transcript showCr: 'wire: ', dev output.
  dev arrive: 'from the wire'.
  Transcript showCr: 'interrupts raised: ', dev line count printString.
  Transcript showCr: 'received: ', (uart receive: 13 timeoutMs: 100).
  uart loopback: true.
  uart send: 'loop'.
  Transcript showCr: 'loopback: ', (uart receive: 4 timeoutMs: 100), ', wire still: ', dev output.
  Transcript showCr: ([dev at: 8. 'read'] on: HardwareError do: [:e | e messageText]).
  uart close.
  dev arrive: 'x'.
  Transcript showCr: 'after close: interrupts off ', ((dev at: 1) = 0) printString, ', line released ', (dev line count = 0) printString
]
