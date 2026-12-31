"The display adapter measured (#623): run with os/qemu.sh --script os/bench-display.st -- -device
 edu (KVM, no virtual clock). Microseconds: a mode change through BochsDisplay (programmed, then
 taken by the kernel), a row of 640 pixels written to /dev/fb0 in one call, the whole 640 x 480
 screen in calls of 256 KiB, and one 8-byte register written through a MmioRegion (edu's BAR: the
 frame buffer's own memory is refused to MmioRegion), from which a row by MmioRegion is
 estimated (320 such writes)."
Object subclass: DisplayBench [
  DisplayBench class >> us: aBlock times: n [
    | t |
    aBlock value.
    t := Delay clock.
    1 to: n do: [:i | aBlock value].
    ^(Delay clock - t) // n
  ]
]
Eval [
  | hw b row screen edu one chunk |
  hw := Hardware system.
  b := BochsDisplay on: hw.
  Transcript showCr: 'mode change (800 x 600 and back, each): ' , ((DisplayBench us: [b setWidth: 800 height: 600. b setWidth: 640 height: 480] times: 20) // 2) printString , ' us'.
  row := ByteArray new: 2560 + 2.
  row at: 1 put: $0 value. row at: 2 put: $  value.
  Transcript showCr: 'a row by /dev/fb0: ' , (DisplayBench us: [Fs sys: 96 a: '/dev/fb0' b: row] times: 200) printString , ' us'.
  chunk := ByteArray new: 262144 + 2.
  chunk at: 1 put: $0 value. chunk at: 2 put: $  value.
  screen := DisplayBench us: [1 to: 5 do: [:i | Fs sys: 96 a: '/dev/fb0' b: chunk]] times: 20.
  Transcript showCr: 'the screen by /dev/fb0 (5 calls of 256 KiB): ' , screen printString , ' us'.
  edu := EduDevice findIn: hw.
  one := DisplayBench us: [edu regs quadAt: 16r80 put: 0] times: 1000.
  Transcript showCr: 'an 8-byte register by MmioRegion: ' , one printString , ' us, so a row about ' , (one * 320) printString , ' us'
]
