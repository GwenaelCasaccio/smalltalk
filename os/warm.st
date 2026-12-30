"What os/mkimage runs on the host to fill the native code cache shipped with the bare-metal
 system (#585, st-os-mkimage --native): the usual work of a boot (a script, compilations,
 collections, printing) and the desktop on a simulated frame buffer of 640 x 480 (files of
 /dev made by mkimage). Its regions serve the kernel from their second entry."
Eval [
  | r dev d w |
  r := 0. 1 to: 300000 do: [:i | r := r + (i \\ 7)].
  ((1 to: 20000) collect: [:i | i * 2]) inject: 0 into: [:a :b | a + b].
  (1 to: 3000) asOrderedCollection asSortedCollection: [:a :b | a > b].
  2000 printString. 1/3 + 0.5. 100 factorial printString.
  Object compile: 'zzWarm ^42'.
  Transcript showCr: (Object new zzWarm + r) printString.
  dev := NativeCellDevice on: DisplaySession open settings: UiSettings new.
  dev openTitle: 'Monolithe' columns: 80 rows: 25.
  d := Desktop on: (Screen width: dev columns height: dev rows).
  d device: dev. d mode: #floating. d refresh. dev session sync.
  w := d open: (TextView new text: 'hello'; yourself) title: 'Text'. d refresh. dev session sync.
  1 to: 2 do: [:k | d screen invalidate. d invalidate. d refresh. dev session sync]
]
