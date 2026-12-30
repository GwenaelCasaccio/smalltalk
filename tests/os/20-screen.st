"The screen (epic #81, step 3): the frame buffer as the display helper of the native desktop.
 tests/os/run.sh runs the scripts with a 640 x 480 frame buffer (fb=640x480). The checksums are
 compared, never printed: a change of the desktop's look does not change this output."
Eval [
  | s ev f dev d w sameScreen |
  "a session on the frame buffer: its size, pixels copied as they are"
  s := DisplaySession open.
  s openTitle: 'test' width: 100 height: 100.
  [(ev := s nextEvent) first == #size] whileFalse.
  Transcript showCr: 'size ' , (ev copyFrom: 2 to: 4) printString.
  f := Form width: (ev at: 2) height: (ev at: 3).
  f fill: (Rect x: 10 y: 20 width: 200 height: 100) color: (Color r: 200 g: 30 b: 60).
  f fill: (Rect x: 300 y: 200 width: 50 height: 250) color: (Color r: 20 g: 230 b: 60).
  s showAll: f. s sync.
  Transcript showCr: 'image kept by the helper: ' , (s remoteChecksum = (FramebufferDisplay checksumOf: f)) printString.
  Transcript showCr: 'frame buffer: ' , (s shownChecksum = (FramebufferDisplay checksumOf: f)) printString.
  "a damage rectangle and a scroll"
  f fill: (Rect x: 600 y: 470 width: 40 height: 10) color: (Color r: 1 g: 2 b: 3).
  s show: f rect: (Rect x: 600 y: 470 width: 40 height: 10).
  f scroll: (Rect x: 0 y: 0 width: 320 height: 240) dx: 0 dy: -8.
  s scroll: (Rect x: 0 y: 0 width: 320 height: 240) dx: 0 dy: -8.
  s sync.
  Transcript showCr: 'after damage and scroll: ' , (s shownChecksum = (FramebufferDisplay checksumOf: f)) printString.
  s close.

  "the native desktop full screen"
  "the painted cells cover the screen but a margin: the screen under them against them"
  sameScreen := [:dv | | form |
    dv session sync.
    form := dv painter form.
    (FramebufferDisplay checksumOf: (FramebufferDisplay screenRect: form bounds)) = (FramebufferDisplay checksumOf: form)].
  dev := NativeCellDevice on: DisplaySession open settings: UiSettings new.
  dev openTitle: 'Monolithe' columns: 80 rows: 25.
  Transcript showCr: 'desktop cells ' , dev columns printString , ' x ' , dev rows printString.
  d := Desktop on: (Screen width: dev columns height: dev rows).
  d device: dev.
  d mode: #floating.
  d refresh.
  Transcript showCr: 'desktop on the screen: ' , (sameScreen value: dev) printString.
  w := d open: (TextView new text: 'Transcript showCr: (3 + 4) printString'; yourself) title: 'Text'.
  w floatBounds: (Rect x: 10 y: 4 width: 40 height: 12).
  d relayout. d refresh.
  Transcript showCr: 'window on the screen: ' , (sameScreen value: dev) printString.
  d screen invalidate. d invalidate. d refresh.
  Transcript showCr: 'after a full repaint: ' , (sameScreen value: dev) printString.
  dev close
]
