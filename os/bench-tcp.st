"TCP in Smalltalk measured (#627, os/bench-net.sh --smalltalk): the same round trips and bulk
 transfers as os/bench-net.st, through the stack of 88-netip.st and 88-nettcp.st (its own address
 by DHCP, the card taken from the kernel's stack) instead of the kernel's smoltcp; 1 MiB each way
 per pass instead of 4. Each line also gives the VM instructions it took, in millions."
Eval [
  | stack runner s t ms block got i0 mi size |
  mi := [((Fs capSys: 74 a: '' b: '' cap: Capability system) - i0) // 100000 / 10.0].
  stack := IpStack mac: '00:00:00:00:00:00'.
  runner := IpStackLink takeCardFor: stack.
  (runner sync: [:st | st startDhcp]) waitBoundTimeoutMs: 10000.
  s := runner sync: [:st | st tcpConnect: '10.0.2.2' port: 47320].
  s waitConnected.
  s nodelay: true.
  1 to: 3 do: [:pass |
    t := Delay clock. i0 := Fs capSys: 74 a: '' b: '' cap: Capability system.
    1 to: 200 do: [:i | s sendLine: 'echo ' , i printString. s nextLine].
    Transcript showCr: 'bench round trip, pass ' , pass printString , ': ' , ((Delay clock - t) // 200) printString , ' us, ' , mi value printString , ' M instructions'].
  size := 16 * 65536.
  block := String new: 65536 withAll: $x.
  1 to: 3 do: [:pass |
    t := Delay clock. i0 := Fs capSys: 74 a: '' b: '' cap: Capability system.
    s sendLine: 'sink ' , size printString.
    16 timesRepeat: [s send: block].
    s nextLine.
    ms := (Delay clock - t) // 1000 max: 1.
    Transcript showCr: 'bench send 1 MiB, pass ' , pass printString , ': ' , ms printString , ' ms, ' , (1024 * 1000 // ms) printString , ' KiB/s, ' , mi value printString , ' M instructions'.
    t := Delay clock. i0 := Fs capSys: 74 a: '' b: '' cap: Capability system.
    s sendLine: 'source ' , size printString.
    got := 0.
    [got < size] whileTrue: [got := got + s receive size].
    ms := (Delay clock - t) // 1000 max: 1.
    Transcript showCr: 'bench receive 1 MiB, pass ' , pass printString , ': ' , ms printString , ' ms, ' , (1024 * 1000 // ms) printString , ' KiB/s, ' , mi value printString , ' M instructions'].
  Transcript showCr: 'bench tcp: ' , (#(#timeout #fastRetransmit #partialAck #dupAck #outOfOrder #duplicate) collect: [:k | k -> (s counter: k)]) printString.
  s sendLine: 'end'.
  s close.
  (Delay forMilliseconds: 300) wait
]
