"The network path measured (#624, os/bench-net.sh): from the script to the host's server and
 back through the card's driver (Smalltalk's, or the kernel's with rustdrv=e1000) and the
 kernel's stack. Round trips of a short line, then 4 MiB sent and 4 MiB received, three times
 each (the first pass warms the code)."
Eval [
  | s t ms lines block n got |
  s := Socket connectTo: '10.0.2.2' port: 47320.
  s waitConnected.
  1 to: 3 do: [:pass |
    t := Delay clock.
    1 to: 200 do: [:i | s sendLine: 'echo ' , i printString. s nextLine].
    Transcript showCr: 'bench round trip, pass ' , pass printString , ': ' , ((Delay clock - t) // 200) printString , ' us'].
  block := String new: 65536 withAll: $x.
  1 to: 3 do: [:pass |
    t := Delay clock.
    s sendLine: 'sink ' , (64 * 65536) printString.
    64 timesRepeat: [s send: block].
    s nextLine.
    ms := (Delay clock - t) // 1000 max: 1.
    Transcript showCr: 'bench send 4 MiB, pass ' , pass printString , ': ' , ms printString , ' ms, ' , (4 * 1024 * 1000 // ms) printString , ' KiB/s'.
    t := Delay clock.
    s sendLine: 'source ' , (64 * 65536) printString.
    got := 0.
    [got < (64 * 65536)] whileTrue: [got := got + s receive size].
    ms := (Delay clock - t) // 1000 max: 1.
    Transcript showCr: 'bench receive 4 MiB, pass ' , pass printString , ': ' , ms printString , ' ms, ' , (4 * 1024 * 1000 // ms) printString , ' KiB/s'].
  E1000Driver current ifNotNil: [:d |
    Transcript showCr: 'bench driver: ' , d polls printString , ' passes, ' , (d busyMicroseconds // 1000) printString , ' ms in them, '
      , d received printString , ' frames received, ' , d sent printString , ' sent, ' , d dropped printString , ' dropped'].
  s sendLine: 'end'.
  s close
]
