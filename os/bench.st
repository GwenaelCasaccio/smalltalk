"The measuring script of the bare-metal system (docs/journal/os-x86.md, the method JIT and the
 native code cache, #585): times in ms of a loop, collections, printString, a compilation, port
 reads, the desktop's first frame at 640 x 480, a window, two full repaints, the loop again.
 Run: os/qemu.sh --script os/bench.st --append fb=640x480 (with nocache, nojit... for the other
 columns)."
Object subclass: Bench [
  Bench class >> ms: aBlock [ | t | t := Delay millisecondClock. aBlock value. ^Delay millisecondClock - t ]
]
Eval [
  | t r ports dev d w |
  t := Bench ms: [r := 0. 1 to: 300000 do: [:i | r := r + (i \\ 7)]].
  Transcript showCr: 'loop300k ' , t printString.
  t := Bench ms: [((1 to: 20000) collect: [:i | i * 2]) inject: 0 into: [:a :b | a + b]].
  Transcript showCr: 'collect20k ' , t printString.
  t := Bench ms: [2000 printString].
  Transcript showCr: 'printString ' , t printString.
  t := Bench ms: [Object compile: 'zzBench ^42'].
  Transcript showCr: 'compile ' , t printString.
  ports := Hardware system ports: 16r2F8 size: 8.
  ports at: 7.
  t := Bench ms: [1 to: 1000 do: [:i | ports at: 7]].
  Transcript showCr: 'port1000 ' , t printString.
  t := Bench ms: [1 to: 1000 do: [:i | ports at: 7]].
  Transcript showCr: 'port1000b ' , t printString.
  t := Bench ms: [
    dev := NativeCellDevice on: DisplaySession open settings: UiSettings new.
    dev openTitle: 'Monolithe' columns: 80 rows: 25.
    d := Desktop on: (Screen width: dev columns height: dev rows).
    d device: dev. d mode: #floating. d refresh. dev session sync].
  Transcript showCr: 'firstframe ' , t printString.
  t := Bench ms: [w := d open: (TextView new text: 'hello'; yourself) title: 'Text'. d refresh. dev session sync].
  Transcript showCr: 'window ' , t printString.
  t := Bench ms: [d screen invalidate. d invalidate. d refresh. dev session sync].
  Transcript showCr: 'repaint ' , t printString.
  t := Bench ms: [d screen invalidate. d invalidate. d refresh. dev session sync].
  Transcript showCr: 'repaint2 ' , t printString.
  t := Bench ms: [r := 0. 1 to: 300000 do: [:i | r := r + (i \\ 7)]].
  Transcript showCr: 'loop300k-again ' , t printString
]
