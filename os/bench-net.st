"The network path measured (#624, os/bench-net.sh): from the script to the host's server and
 back through Socket, the TCP/IP stack (Smalltalk's by default, the kernel's smoltcp with
 net=rust or rustdrv=e1000) and the card's driver (Smalltalk's, or the kernel's with
 rustdrv=e1000). Round trips of a short line, then 4 MiB sent and 4 MiB received, three times
 each (the first pass warms the code). Each line also gives the VM instructions it took (the
 script's and the driver's, in millions): unlike times, they hardly depend on the host's load."
Eval [
  | s t ms lines block n got i0 mi |
  mi := [((Fs capSys: 74 a: '' b: '' cap: Capability system) - i0) // 100000 / 10.0].
  s := Socket connectTo: '10.0.2.2' port: 47320.
  s waitConnected.
  1 to: 3 do: [:pass |
    t := Delay clock. i0 := Fs capSys: 74 a: '' b: '' cap: Capability system.
    1 to: 200 do: [:i | s sendLine: 'echo ' , i printString. s nextLine].
    Transcript showCr: 'bench round trip, pass ' , pass printString , ': ' , ((Delay clock - t) // 200) printString , ' us, ' , mi value printString , ' M instructions'].
  block := String new: 65536 withAll: $x.
  1 to: 3 do: [:pass |
    t := Delay clock. i0 := Fs capSys: 74 a: '' b: '' cap: Capability system.
    s sendLine: 'sink ' , (64 * 65536) printString.
    64 timesRepeat: [s send: block].
    s nextLine.
    ms := (Delay clock - t) // 1000 max: 1.
    Transcript showCr: 'bench send 4 MiB, pass ' , pass printString , ': ' , ms printString , ' ms, ' , (4 * 1024 * 1000 // ms) printString , ' KiB/s, ' , mi value printString , ' M instructions'.
    t := Delay clock. i0 := Fs capSys: 74 a: '' b: '' cap: Capability system.
    s sendLine: 'source ' , (64 * 65536) printString.
    got := 0.
    [got < (64 * 65536)] whileTrue: [got := got + s receive size].
    ms := (Delay clock - t) // 1000 max: 1.
    Transcript showCr: 'bench receive 4 MiB, pass ' , pass printString , ': ' , ms printString , ' ms, ' , (4 * 1024 * 1000 // ms) printString , ' KiB/s, ' , mi value printString , ' M instructions'].
  E1000Driver current ifNotNil: [:d |
    Transcript showCr: 'bench driver: ' , d polls printString , ' passes, ' , (d busyMicroseconds // 1000) printString , ' ms in them, '
      , d received printString , ' frames received, ' , d sent printString , ' sent, ' , d dropped printString , ' dropped'].
  s sendLine: 'end'.
  s close
]
